import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tally_files/tally_files.dart';

import '../../core/formatters.dart';
import '../../data/csv_import.dart';
import '../../data/ledger_controller.dart';
import '../../sync/errors.dart';
import '../../sync/sync_controller.dart';

/// Isi berkas pilihan pengguna; null bila dibatalkan. Diganti palsu di tes.
typedef OpenFile = Future<Uint8List?> Function();

const importWaitMessage = 'Tunggu sinkron selesai dulu, supaya tidak ada transaksi ganda.';
const importNeverReadMessage =
    'Tally belum pernah membaca Gmail-mu. Sinkronkan dulu supaya tidak ada transaksi ganda.';
const importAllPresentMessage = 'Semua transaksi di berkas ini sudah ada di Tally.';
const _signedOutMessage = 'Akunmu sudah keluar. Tidak ada yang diubah lagi.';

/// Lembar impor: pemilih berkas langsung terbuka. Tanpa geser untuk menutup:
/// seretan melewati [PopScope], padahal selagi menyimpan lembar harus tetap ada.
Future<void> openImport(
  BuildContext context, {
  required LedgerController ledger,
  required SyncController sync,
  OpenFile open = TallyFiles.open,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: false,
  barrierLabel: 'Tutup',
  builder: (_) => _ImportSheet(ledger: ledger, sync: sync, open: open),
);

enum _Step { reading, waiting, neverRead, preview, saving, done, undoing, message }

class _ImportSheet extends StatefulWidget {
  const _ImportSheet({required this.ledger, required this.sync, required this.open});

  final LedgerController ledger;
  final SyncController sync;
  final OpenFile open;

  @override
  State<_ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<_ImportSheet> {
  _Step _step = _Step.reading;
  ParsedCsv? _parsed;
  ImportPlan? _plan;

  /// Baris yang ditambahkan lembar ini; hilang bersama lembarnya.
  List<String> _added = const [];

  /// Kalimat utama di langkah [_Step.message], atau catatan gagal di langkah lain.
  String? _message;

  /// Tombol "Coba lagi": mengulang tepat yang gagal (simpan atau batalkan).
  VoidCallback? _retry;

  /// Sudah terhapus oleh "Batalkan impor", juga bila diulang.
  int _undone = 0;
  VoidCallback? _stopWaiting;

  bool get _busy => _step == _Step.saving || _step == _Step.undoing;

  /// Lembar yang sedang menutup masih `mounted`; yang dicek rutenya.
  bool get _open => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pick());
  }

  @override
  void dispose() {
    _stopWaiting?.call();
    super.dispose();
  }

  void _show(_Step step, {String? message, VoidCallback? retry}) {
    if (!mounted) return;
    setState(() {
      _step = step;
      _message = message;
      _retry = retry;
    });
  }

  /// false bila lembar ditutup atau akun sudah keluar selagi menunggu.
  bool _alive() {
    if (!_open) return false;
    if (!widget.ledger.isDisposed) return true;
    _show(_Step.message, message: _signedOutMessage);
    return false;
  }

  /// Menunggu sinkron yang sedang berjalan. Kembali dari pemilih berkas selalu
  /// memicu sinkron, jadi impor lanjut sendiri begitu selesai.
  Future<void> _syncIdle() async {
    // Sudah keluar akun: pengendali sinkronnya juga sudah dibuang.
    if (widget.ledger.isDisposed || !widget.sync.importMustWait) return;
    _show(_Step.waiting);
    final done = Completer<void>();
    void check() {
      if (!widget.sync.importMustWait && !done.isCompleted) done.complete();
    }

    widget.sync.addListener(check);
    _stopWaiting = () => widget.sync.removeListener(check);
    await done.future;
    _stopWaiting?.call();
    _stopWaiting = null;
  }

  /// Pengguna memilih lanjut walau Gmail belum pernah dibaca.
  bool _skipHistory = false;

  /// false = bertanya dulu; [resume] mengulang langkah yang tertahan.
  Future<bool> _historyRead(VoidCallback resume) async {
    if (_skipHistory || await widget.sync.historyWasRead()) return true;
    _show(_Step.neverRead, retry: resume);
    return false;
  }

  Future<void> _pick() async {
    if (!_alive()) return;
    // Belum pernah sinkron: jangan minta memilih berkas dulu.
    if (!widget.sync.importMustWait && !await _historyRead(_pick)) return;
    if (!_alive()) return;
    final Uint8List? bytes;
    try {
      bytes = await widget.open();
    } on PlatformException catch (e) {
      return _show(
        _Step.message,
        message: switch (e.code) {
          'busy' => 'Pemilih berkas masih terbuka. Selesaikan dulu.',
          'no_picker' => 'HP ini tidak punya aplikasi untuk memilih berkas.',
          'too_large' => fileTooLargeMessage,
          _ => 'Berkas gagal dibaca. Coba lagi, atau pindahkan berkasnya ke folder Unduhan.',
        },
      );
    } catch (e) {
      return _show(_Step.message, message: describeError(e));
    }
    if (!mounted || !_open) return;
    if (bytes == null) return Navigator.of(context).pop();
    _show(_Step.reading);
    try {
      _parsed = parseCsv(bytes, widget.ledger.now());
    } on CsvImportError catch (e) {
      return _show(_Step.message, message: e.message);
    }
    await _preview();
  }

  Future<void> _preview() async {
    await _syncIdle();
    if (!_alive() || !await _historyRead(_preview)) return;
    _show(_Step.reading);
    try {
      _plan = await widget.ledger.previewImport(_parsed!);
    } catch (e) {
      return _show(_Step.message, message: describeError(firstError(e)), retry: _preview);
    }
    if (!_alive()) return;
    _show(_Step.preview);
  }

  bool _saving = false;

  Future<void> _save() async {
    // Ketukan ganda tidak boleh menulis dua kali.
    if (_saving) return;
    _saving = true;
    try {
      await _write();
    } finally {
      _saving = false;
    }
  }

  Future<void> _write() async {
    void Function()? release;
    while (release == null) {
      await _syncIdle();
      if (!_alive() || !await _historyRead(_save)) return;
      _show(_Step.saving);
      release = await widget.sync.holdForImport();
      if (!_alive()) {
        release?.call();
        return;
      }
      // Kunci dipegang sinkron latar, yang tidak terlihat dari sini.
      if (release == null && !widget.sync.importMustWait) {
        return _show(_Step.message, message: importWaitMessage, retry: _save);
      }
    }
    final ({List<String> ids, int total, String? error}) result;
    try {
      result = await widget.ledger.importRows(_parsed!);
    } finally {
      release();
    }
    if (!mounted) return;
    _added = [..._added, ...result.ids];
    if (result.error != null && _added.isEmpty) {
      return _show(_Step.message, message: result.error, retry: _save);
    }
    _show(_Step.done, message: result.error, retry: result.error == null ? null : _save);
  }

  Future<void> _undo() async {
    if (_step != _Step.done) return;
    if (_retry != _undo) _undone = 0;
    _show(_Step.undoing);
    final before = _added.length;
    final result = await widget.ledger.undoImport(_added);
    _added = result.left;
    _undone += before - result.left.length;
    if (result.error != null) return _show(_Step.done, message: result.error, retry: _undo);
    final kept = (_plan?.newCategories.isNotEmpty ?? false) ? ' Kategori baru tetap ada.' : '';
    _show(_Step.message, message: 'Impor dibatalkan. $_undone transaksi dihapus lagi.$kept');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final attention = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.secondary);

    Widget headline(String text) => Semantics(
      liveRegion: true,
      child: Text(text, style: theme.textTheme.titleLarge),
    );
    Widget progress(String text) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(semanticsLabel: text),
        const SizedBox(height: 12),
        Semantics(liveRegion: true, child: Text(text)),
      ],
    );
    Widget primary(String text, VoidCallback onPressed) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: onPressed,
        child: Text(text),
      ),
    );
    Widget secondary(String text, VoidCallback onPressed) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: onPressed,
        child: Text(text),
      ),
    );
    void close() {
      if (_open) Navigator.of(context).pop();
    }

    final plan = _plan;
    final body = switch (_step) {
      _Step.reading => [progress('Membaca berkas…'), secondary('Batal', close)],
      _Step.waiting => [progress(importWaitMessage), secondary('Batal', close)],
      _Step.neverRead => [
        headline(importNeverReadMessage),
        primary('Lanjut tanpa sinkron', () {
          final resume = _retry!;
          _skipHistory = true;
          _show(_Step.reading);
          resume();
        }),
        secondary('Batal', close),
      ],
      _Step.saving => [progress('Menyimpan transaksi…')],
      _Step.undoing => [progress('Menghapus yang baru ditambahkan…')],
      _Step.message => [
        headline(_message!),
        if (_retry case final retry?) ...[
          primary('Coba lagi', retry),
          secondary('Batal', close),
        ] else
          primary('Selesai', close),
      ],
      _Step.done => [
        headline(_message ?? '${_added.length} transaksi ditambahkan'),
        if (_retry case final retry?) ...[
          primary('Coba lagi', retry),
          secondary('Selesai', close),
        ] else
          primary('Selesai', close),
        if (_retry != _undo) secondary('Batalkan impor', _undo),
      ],
      _Step.preview => [
        headline(
          plan!.rows.isNotEmpty
              ? '${plan.rows.length} transaksi akan ditambahkan'
              : plan.unreadable == 0
              ? importAllPresentMessage
              : 'Tidak ada transaksi yang bisa ditambahkan.',
        ),
        const SizedBox(height: 8),
        if (plan.rows.isNotEmpty) ...[
          Text(
            plan.first == plan.last || Fmt.date(plan.first!) == Fmt.date(plan.last!)
                ? 'Tanggal ${Fmt.date(plan.first!)}'
                : 'Dari ${Fmt.date(plan.first!)} sampai ${Fmt.date(plan.last!)}',
            style: muted,
          ),
        ],
        // Sudah dikatakan di kalimat utama bila semuanya sudah ada.
        if (plan.present > 0 && (plan.rows.isNotEmpty || plan.unreadable > 0))
          Text('${plan.present} sudah ada di Tally, dilewati', style: muted),
        if (plan.unreadable > 0)
          Text('${plan.unreadable} baris tidak terbaca, dilewati', style: attention),
        if (plan.newCategories.isNotEmpty)
          Text('Kategori baru: ${plan.newCategories.join(', ')}', style: muted),
        if (plan.categoriesFull)
          Text('Kategori sudah penuh, sisanya masuk Lainnya', style: attention),
        if (plan.rows.isNotEmpty) ...[
          primary('Tambahkan', _save),
          secondary('Batal', close),
        ] else
          primary('Selesai', close),
      ],
    };

    return PopScope(
      canPop: !_busy,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.paddingOf(context).bottom),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(header: true, child: Text('Impor dari CSV', style: theme.textTheme.labelLarge)),
              const SizedBox(height: 12),
              ...body,
            ],
          ),
        ),
      ),
    );
  }
}
