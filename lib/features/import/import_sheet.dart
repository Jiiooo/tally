import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tally_files/tally_files.dart';

import '../../core/formatters.dart';
import '../../data/csv_import.dart';
import '../../data/ledger_controller.dart';
import '../../sync/errors.dart';
import '../../sync/sync_controller.dart';
import '../../core/language.dart';

/// Isi berkas pilihan pengguna; null bila dibatalkan. Diganti palsu di tes.
typedef OpenFile = Future<Uint8List?> Function();

String get importWaitMessage => tr('Tunggu sinkron selesai dulu, supaya tidak ada transaksi ganda.',
    'Wait for the sync to finish first, to avoid duplicate transactions.');
String get importNeverReadMessage => tr(
    'Tally belum pernah membaca Gmail-mu. Sinkronkan dulu supaya tidak ada transaksi ganda.',
    "Tally hasn't read your Gmail yet. Sync first to avoid duplicate transactions.");
String get importAllPresentMessage => tr('Semua transaksi di berkas ini sudah ada di Tally.',
    'Every transaction in this file is already in Tally.');
String get _signedOutMessage => tr('Akunmu sudah keluar. Tidak ada yang diubah lagi.',
    'You signed out. Nothing else was changed.');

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
  barrierLabel: tr('Tutup', 'Close'),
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
          'busy' => tr('Pemilih berkas masih terbuka. Selesaikan dulu.', 'The file picker is still open. Finish there first.'),
          'no_picker' => tr('HP ini tidak punya aplikasi untuk memilih berkas.', 'This phone has no app for choosing files.'),
          'too_large' => fileTooLargeMessage,
          _ => tr('Berkas gagal dibaca. Coba lagi, atau pindahkan berkasnya ke folder Unduhan.', "Couldn't read the file. Try again, or move it to the Downloads folder."),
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
    final kept = (_plan?.newCategories.isNotEmpty ?? false) ? tr(' Kategori baru tetap ada.', ' New categories are kept.') : '';
    _show(_Step.message, message: tr('Impor dibatalkan. $_undone transaksi dihapus lagi.$kept',
        'Import undone. ${plural(_undone, 'transaction')} removed.$kept'));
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
      _Step.reading => [progress(tr('Membaca berkas…', 'Reading file…')), secondary(tr('Batal', 'Cancel'), close)],
      _Step.waiting => [progress(importWaitMessage), secondary(tr('Batal', 'Cancel'), close)],
      _Step.neverRead => [
        headline(importNeverReadMessage),
        primary(tr('Lanjut tanpa sinkron', 'Continue without sync'), () {
          final resume = _retry!;
          _skipHistory = true;
          _show(_Step.reading);
          resume();
        }),
        secondary(tr('Batal', 'Cancel'), close),
      ],
      _Step.saving => [progress(tr('Menyimpan transaksi…', 'Saving transactions…'))],
      _Step.undoing => [progress(tr('Menghapus yang baru ditambahkan…', 'Removing what was just added…'))],
      _Step.message => [
        headline(_message!),
        if (_retry case final retry?) ...[
          primary(tr('Coba lagi', 'Try again'), retry),
          secondary(tr('Batal', 'Cancel'), close),
        ] else
          primary(tr('Selesai', 'Done'), close),
      ],
      _Step.done => [
        headline(_message ?? tr('${_added.length} transaksi ditambahkan',
            '${plural(_added.length, 'transaction')} added')),
        if (_retry case final retry?) ...[
          primary(tr('Coba lagi', 'Try again'), retry),
          secondary(tr('Selesai', 'Done'), close),
        ] else
          primary(tr('Selesai', 'Done'), close),
        if (_retry != _undo) secondary(tr('Batalkan impor', 'Undo import'), _undo),
      ],
      _Step.preview => [
        headline(
          plan!.rows.isNotEmpty
              ? tr('${plan.rows.length} transaksi akan ditambahkan',
                  '${plural(plan.rows.length, 'transaction')} will be added')
              : plan.unreadable == 0
              ? importAllPresentMessage
              : tr('Tidak ada transaksi yang bisa ditambahkan.', 'No transactions can be added.'),
        ),
        const SizedBox(height: 8),
        if (plan.rows.isNotEmpty) ...[
          Text(
            plan.first == plan.last || Fmt.date(plan.first!) == Fmt.date(plan.last!)
                ? tr('Tanggal ${Fmt.date(plan.first!)}', 'Dated ${Fmt.date(plan.first!)}')
                : tr('Dari ${Fmt.date(plan.first!)} sampai ${Fmt.date(plan.last!)}',
                    'From ${Fmt.date(plan.first!)} to ${Fmt.date(plan.last!)}'),
            style: muted,
          ),
        ],
        // Sudah dikatakan di kalimat utama bila semuanya sudah ada.
        if (plan.present > 0 && (plan.rows.isNotEmpty || plan.unreadable > 0))
          Text(tr('${plan.present} sudah ada di Tally, dilewati', '${plan.present} already in Tally, skipped'), style: muted),
        if (plan.unreadable > 0)
          Text(tr('${plan.unreadable} baris tidak terbaca, dilewati',
              '${plural(plan.unreadable, 'unreadable row')} skipped'), style: attention),
        if (plan.newCategories.isNotEmpty)
          Text(tr('Kategori baru: ${plan.newCategories.join(', ')}',
              'New categories: ${plan.newCategories.join(', ')}'), style: muted),
        if (plan.categoriesFull)
          Text(tr('Kategori sudah penuh, sisanya masuk Lainnya', 'Categories are full, the rest go to Other'), style: attention),
        if (plan.rows.isNotEmpty) ...[
          primary(tr('Tambahkan', 'Add'), _save),
          secondary(tr('Batal', 'Cancel'), close),
        ] else
          primary(tr('Selesai', 'Done'), close),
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
              Semantics(header: true, child: Text(tr('Impor dari CSV', 'Import from CSV'), style: theme.textTheme.labelLarge)),
              const SizedBox(height: 12),
              ...body,
            ],
          ),
        ),
      ),
    );
  }
}
