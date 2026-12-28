import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../background/background_controller.dart';
import '../../core/empty_state.dart';
import '../../data/ledger_controller.dart';
import '../../sync/errors.dart';
import '../../sync/sync_controller.dart';
import '../../sync/sync_service.dart';
import 'guide.dart';
import 'guide_mockups.dart';
import '../../core/language.dart';

/// Panduan memulai: empat halaman pendek, satu gagasan tiap halaman.
/// Kembali mundur satu halaman; "Lewati" selalu ada.
class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key});

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  static const _pages = 4;
  int _page = 0;

  late final SyncController _sync;

  /// Sambungan diminta dari halaman ini dan hasilnya belum ada.
  bool _waiting = false;
  bool _actionDone = false;
  SyncResult? _outcome;

  /// Sudah pernah sinkron atau sudah punya transaksi, dibaca sebelum permintaan
  /// pertama dari panduan ini. "Coba lagi" tidak membacanya ulang: sinkron
  /// pertama yang kosong tetap butuh petunjuknya.
  bool? _hadData;

  @override
  void initState() {
    super.initState();
    _sync = context.read<SyncController>()..addListener(_settle);
  }

  @override
  void dispose() {
    _sync.removeListener(_settle);
    super.dispose();
  }

  /// Permintaan selagi sinkron otomatis berjalan hanya diantrekan, jadi
  /// hasilnya dibaca saat controller selesai, bukan saat permintaannya kembali.
  Future<void> _ask(Future<void> Function() action) async {
    _hadData ??= _sync.syncedBefore ||
        (context.read<LedgerController?>()?.transactions.isNotEmpty ?? false);
    setState(() {
      _waiting = true;
      _actionDone = false;
      _outcome = null;
    });
    await action();
    _actionDone = true;
    _settle();
  }

  void _settle() {
    if (!mounted || !_waiting || !_actionDone || _sync.busy) return;
    setState(() {
      _waiting = false;
      _outcome = _sync.result;
    });
  }

  bool _closed = false;

  /// Sekali saja: pop kedua akan menutup cangkang aplikasi di bawahnya.
  void _close() {
    if (_closed) return;
    _closed = true;
    markGuideDone(_sync.accountId);
    Navigator.of(context).pop();
  }

  Future<void> _finish(BackgroundController? background) async {
    // Sudah dijawab di halaman ini: kartu di Ringkasan tidak bertanya lagi.
    if (background != null && !background.enabled) await background.dismissOffer();
    if (mounted) _close();
  }

  void _back(bool didPop, Object? result) {
    if (didPop) return;
    if (_page == 0) {
      _close();
    } else {
      setState(() => _page--);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sync = context.watch<SyncController>();
    final background = context.watch<BackgroundController?>();
    // Bahasa HP, bukan bahasa aplikasi: layar Google mengikuti HP.
    final labels = googleLabels(View.of(context).platformDispatcher.locale.languageCode);
    final body = theme.textTheme.bodyMedium!.copyWith(fontSize: 16, height: 1.5);

    final (String title, List<Widget> content) = switch (_page) {
      0 => (
          tr('Tally membaca email dari bank', 'Tally reads emails from your bank'),
          [
            Text(tr('Bankmu harus mengirim email ke Gmail yang kamu pakai masuk: ${sync.userEmail}',
            'Your bank must send emails to the Gmail you signed in with: ${sync.userEmail}'),
                style: body),
            const SizedBox(height: 12),
            Text(tr("Bank yang didukung: Livin' Mandiri, wondr BNI, BRImo, myBCA, blu, Jago, dan SeaBank.",
            "Supported banks: Livin' Mandiri, wondr BNI, BRImo, myBCA, blu, Jago, and SeaBank."),
                style: body),
            const SizedBox(height: 12),
            Text(tr('Di aplikasi bankmu, nyalakan notifikasi lewat email.', 'In your bank app, turn on email notifications.'), style: body),
            const SizedBox(height: 12),
            Text(tr('Di myBCA: Pengaturan > Notifikasi > Email.',
                'In myBCA: Settings > Notifications > Email.'), style: body),
            const SizedBox(height: 24),
            const BankEmailMockup(),
          ],
        ),
      1 => (
          tr('Google akan memberi peringatan', 'Google will show a warning'),
          [
            Text(
                tr('Tally aplikasi kecil milik pribadi yang belum diperiksa Google, jadi Google '
                'bertanya dulu.', "Tally is a small personal app that Google hasn't reviewed, so Google asks first."),
                style: body),
            const SizedBox(height: 24),
            WarningMockup(labels: labels),
            const SizedBox(height: 16),
            Text(tr('Ketuk “${labels.advanced}”, lalu “${labels.goToApp}”.',
            'Tap “${labels.advanced}”, then “${labels.goToApp}”.'), style: body),
            const SizedBox(height: 16),
            Text(tr('Lanjutkan hanya kalau kamu percaya pada orang yang memberimu Tally.', 'Only continue if you trust the person who gave you Tally.'),
                style: theme.textTheme.titleMedium),
          ],
        ),
      2 => (
          tr('Izinkan baca Gmail', 'Allow reading Gmail'),
          [
            if (_waiting || _outcome != null)
              _Status(
                  waiting: _waiting,
                  outcome: _outcome,
                  email: sync.userEmail,
                  hadData: _hadData ?? false)
            else ...[
              Text(tr('Tally hanya membaca. Tidak bisa mengirim atau menghapus email.', "Tally only reads. It can't send or delete email."), style: body),
              const SizedBox(height: 24),
              PermissionMockup(labels: labels),
              const SizedBox(height: 16),
              Text(
                  tr('Kalau ada kotak centang, centang dulu. Lalu ketuk “${labels.proceed}”.',
            'If there is a checkbox, tick it first. Then tap “${labels.proceed}”.'),
                  style: body),
            ],
          ],
        ),
      _ => (
          tr('Biar tercatat sendiri', 'Let it record itself'),
          [
            Text(
                tr('Tally bisa mengambil email bank kira-kira tiap jam walau ditutup, dan mengabari '
                'transaksi baru.', 'Tally can fetch bank emails about once an hour, even when closed, and tell you about new transactions.'),
                style: body),
            const SizedBox(height: 16),
            if (background != null) ..._automatic(background, body),
          ],
        ),
    };

    final wide = FilledButton.styleFrom(minimumSize: const Size.fromHeight(56));
    Widget primary(String label, VoidCallback? onPressed) => FilledButton(
        style: wide,
        onPressed: onPressed,
        child: Text(label, textAlign: TextAlign.center));
    void next() => setState(() => _page++);

    final outcome = _outcome;
    void connect() => _ask(() => _sync.sync(interactive: true));
    final connected = outcome != null &&
        !outcome.needsAuth &&
        outcome.accountMismatch == null &&
        outcome.error == null;
    final actions = switch (_page) {
      2 when _waiting => [primary(tr('Membaca email bank…', 'Reading bank emails…'), null)],
      2 when connected => [
          primary(tr('Lanjut', 'Next'), next),
          if (outcome.inserted == 0 && !(_hadData ?? false)) _Secondary(tr('Coba lagi', 'Try again'), connect),
        ],
      2 when outcome?.accountMismatch != null => [
          primary(tr('Ganti akun Gmail', 'Change Gmail account'), () => _ask(_sync.changeGmailAccount)),
        ],
      2 => [primary(outcome == null ? tr('Hubungkan Gmail', 'Connect Gmail') : tr('Coba lagi', 'Try again'), connect)],
      3 => [primary(tr('Selesai', 'Done'), () => _finish(background))],
      _ => [primary(tr('Lanjut', 'Next'), next)],
    };

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _back,
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 12, 0),
              child: Row(children: [
                Expanded(child: _Dots(page: _page, count: _pages)),
                const SizedBox(width: 16),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _close,
                  child: Text(tr('Lewati', 'Skip')),
                ),
              ]),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                // Bawaannya di tengah: judul akan melompat antar halaman.
                layoutBuilder: (current, previous) =>
                    Stack(fit: StackFit.expand, children: [...previous, ?current]),
                child: SingleChildScrollView(
                  key: ValueKey(_page),
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(title,
                          style: theme.textTheme.headlineMedium?.copyWith(fontSize: 30)),
                    ),
                    const SizedBox(height: 16),
                    ...content,
                  ]),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: cs.outlineVariant))),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: actions,
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  List<Widget> _automatic(BackgroundController c, TextStyle body) => [
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Sinkron otomatis dan notifikasi', 'Automatic sync and notifications')),
            value: c.enabled,
            onChanged: !c.loaded
                ? null
                : (on) => on ? c.acceptOffer() : c.setEnabled(false),
          ),
        ),
        if (c.enabled) ...[
          if (c.blocked) ...[
            const SizedBox(height: 8),
            Text(tr('Notifikasi belum diizinkan HP ini. Sinkron tetap jalan.', "This phone hasn't allowed notifications. Sync still runs."), style: body),
          ],
          const SizedBox(height: 16),
          Text(tr('Sebagian HP mematikan aplikasi yang ditutup. Izinkan auto-start agar tetap jalan.', 'Some phones close apps in the background. Allow auto-start so it keeps running.'),
              style: body),
          const SizedBox(height: 12),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: c.openAutoStart,
            child: Text(tr('Buka pengaturan auto-start', 'Open auto-start settings'), textAlign: TextAlign.center),
          ),
        ],
      ];
}

class _Secondary extends StatelessWidget {
  const _Secondary(this.label, this.onPressed);
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: onPressed,
        child: Text(label),
      );
}

/// Halaman ke berapa dari berapa.
class _Dots extends StatelessWidget {
  const _Dots({required this.page, required this.count});
  final int page;
  final int count;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: tr('Halaman ${page + 1} dari $count', 'Page ${page + 1} of $count'),
      child: Row(children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            margin: const EdgeInsets.only(right: 6),
            width: i == page ? 28 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i == page ? cs.primary : cs.outlineVariant,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ]),
    );
  }
}

/// Selagi membaca, lalu hasilnya dengan kata biasa.
class _Status extends StatelessWidget {
  const _Status(
      {required this.waiting,
      required this.outcome,
      required this.email,
      required this.hadData});
  final bool hadData;
  final bool waiting;
  final SyncResult? outcome;
  final String email;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium!.copyWith(fontSize: 16, height: 1.5);
    final result = outcome;
    final (String headline, String? detail) = switch (result) {
      _ when waiting || result == null => (
          tr('Membaca email bank…', 'Reading bank emails…'),
          tr('Bisa beberapa menit. Biarkan halaman ini terbuka.', 'This can take a few minutes. Keep this page open.'),
        ),
      SyncResult(accountMismatch: final gmail?) => (
          tr('Gmail-nya berbeda', 'Different Gmail'),
          tr('Yang tersambung $gmail, padahal kamu masuk sebagai $email.',
          'Connected: $gmail, but you signed in as $email.'),
        ),
      SyncResult(needsAuth: true) => (relocalize(result.error ?? gmailCancelledMessage), null),
      SyncResult(error: final error?) => (relocalize(error), null),
      SyncResult(inserted: 0, :final failed) when hadData => (
          tr('Gmail sudah tersambung', 'Gmail is connected'),
          failed > 0 ? tr('$failed email masuk ke "Perlu dicek".', '${plural(failed, 'email')} added to "To review".') : tr('Tidak ada email bank baru.', 'No new bank emails.'),
        ),
      SyncResult(inserted: 0) => (
          tr('Belum ada email bank yang cocok', 'No matching bank emails yet'),
          tr('Cek notifikasi email di aplikasi bankmu, dan pastikan email bank masuk ke $email.'
'${result.failed > 0 ? ' ${result.failed} email masuk ke "Perlu dicek".' : ''}',
'Check email notifications in your bank app, and make sure bank emails reach $email.'
'${result.failed > 0 ? ' ${plural(result.failed, 'email')} added to "To review".' : ''}'),
        ),
      _ => (tr('${result.inserted} transaksi ditemukan',
          '${plural(result.inserted, 'transaction')} found'), null),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (waiting) ...[
        const Center(child: ExcludeSemantics(child: WorkingTally())),
        const SizedBox(height: 16),
      ],
      Semantics(
        liveRegion: true,
        child: Text(headline, style: theme.textTheme.titleLarge),
      ),
      if (detail != null) ...[const SizedBox(height: 8), Text(detail, style: body)],
    ]);
  }
}
