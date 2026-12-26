import '../sync/errors.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/ledger_controller.dart';
import '../sync/sync_controller.dart';
import '../sync/sync_service.dart';
import 'empty_state.dart';
import 'motion.dart';
import 'tally_refresh.dart';
import 'language.dart';

/// Memuat (garis, kartu status, skeleton), gagal (pesan + coba lagi), atau isi. Data lama tetap
/// tampil bila muat ulang gagal.
class LedgerBody extends StatelessWidget {
  const LedgerBody({super.key, required this.ledger, required this.builder});

  final LedgerController ledger;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final error = ledger.error;
    if (!ledger.loaded) {
      return error == null
          ? _FirstLoad(onRetry: ledger.load)
          : EmptyState(
              icon: Icons.cloud_off_outlined,
              title: tr('Data belum termuat', "Data didn't load"),
              message: error,
              action: FilledButton.tonal(
                  style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
                  onPressed: ledger.load,
                  child: Text(tr('Coba lagi', 'Try again'))),
            );
    }
    final content = TallyRefresh(
      onRefresh: () async {
        await context.read<SyncController>().sync(interactive: true);
        await ledger.load();
      },
      child: builder(context),
    );
    if (error == null) return content;
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      Material(
        color: cs.secondaryContainer,
        child: ListTile(
          title: Text(tr('Belum diperbarui. ${relocalize(error)}', 'Not up to date. ${relocalize(error)}'), style: TextStyle(color: cs.onSecondaryContainer)),
          trailing: TextButton(onPressed: ledger.load, child: Text(tr('Coba lagi', 'Try again'))),
        ),
      ),
      Expanded(child: content),
    ]);
  }
}

/// Keadaan kosong yang tahu sinkron pertama: selagi email masih dibaca, [idle]
/// diganti keterangan "sedang bekerja".
class SyncAwareEmpty extends StatelessWidget {
  const SyncAwareEmpty({super.key, required this.idle, this.arriving});

  final Widget idle;

  /// Yang akan muncul di layar ini setelah sinkron selesai.
  final String? arriving;

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncController?>();
    if (sync == null) return idle;
    // Sekejap saja: jangan sempat menulis "belum ada" sebelum tahu.
    if (sync.checkingHistory) return const SizedBox.shrink();
    if (!sync.readingFirstTime) return idle;
    return EmptyState(
      icon: Icons.mail_outline_rounded,
      working: true,
      title: tr('Sedang membaca email bank', 'Reading your bank emails'),
      message: tr('Tally membaca email ${SyncService.firstWindow.inDays} hari terakhir. '
'${arriving ?? 'Transaksimu'} muncul di sini setelah selesai.',
'Tally is reading emails from the last ${SyncService.firstWindow.inDays} days. '
'${arriving ?? 'Your transactions'} will appear here when it finishes.'),
    );
  }
}

/// Muat pertama: garis di bawah AppBar, dan kartu di atas skeleton yang makin
/// terus terang selama data belum datang (DESIGN.md §6c). Permintaan lama tidak
/// dibatalkan saat "Coba lagi"; [LedgerController] sendiri yang mengabaikannya.
class _FirstLoad extends StatefulWidget {
  const _FirstLoad({required this.onRetry});

  final VoidCallback onRetry;

  @override
  State<_FirstLoad> createState() => _FirstLoadState();
}

class _FirstLoadState extends State<_FirstLoad> {
  /// 0: skeleton polos, 1: memuat, 2: lambat, 3: tawarkan coba lagi.
  int _stage = 0;
  Timer? _timer;

  static List<String> get _messages => [
    tr('Memuat data…', 'Loading data…'),
    tr('Koneksinya lambat. Masih memuat…', 'Slow connection. Still loading…'),
    tr('Belum berhasil juga. Periksa internetmu.', 'Still not working. Check your internet.'),
  ];

  @override
  void initState() {
    super.initState();
    // Waktu dihitung sejak terlihat, bukan selagi tertutup splash.
    if (!afterReveal(context, _start)) _start();
  }

  void _start() {
    if (mounted) _after(const Duration(milliseconds: 800), 1);
  }

  void _after(Duration wait, int stage) {
    _timer?.cancel();
    _timer = Timer(wait, () {
      setState(() => _stage = stage);
      // Lambat pada detik ke-5, menyerah pada detik ke-15.
      if (stage == 1) _after(const Duration(milliseconds: 4200), 2);
      if (stage == 2) _after(const Duration(seconds: 10), 3);
    });
  }

  void _retry() {
    widget.onRetry();
    setState(() => _stage = 1);
    _after(const Duration(seconds: 5), 2);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        const LinearProgressIndicator(minHeight: 2),
        Expanded(child: SkeletonList(status: _stage == 0 ? null : _card(context))),
      ]);

  Widget _card(BuildContext context) {
    final theme = Theme.of(context);
    final message = _messages[_stage - 1];
    return Container(
      key: const Key('first-load-card'),
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: SkeletonList.cardHeight),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainer, borderRadius: BorderRadius.circular(28)),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const ExcludeSemantics(child: WorkingTally()),
        const SizedBox(height: 16),
        Semantics(
          container: true,
          liveRegion: true,
          label: message,
          child: ExcludeSemantics(
            child: AnimatedSwitcher(
              duration: SkeletonList.fade,
              child: Text(message,
                  key: ValueKey(message),
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center),
            ),
          ),
        ),
        if (_stage == 3) ...[
          const SizedBox(height: 16),
          FilledButton.tonal(
              style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
              onPressed: _retry,
              child: Text(tr('Coba lagi', 'Try again'))),
        ],
      ]),
    );
  }
}

class SkeletonList extends StatefulWidget {
  const SkeletonList({super.key, this.status});

  /// Menggantikan blok besar paling atas; tidak ikut berdenyut.
  final Widget? status;

  static const cardHeight = 184.0;
  static const fade = Duration(milliseconds: 250);

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
    lowerBound: 0.45,
    animationBehavior: AnimationBehavior.preserve,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainer;
    Widget bar(double width, double height, [double radius = 8]) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
        );
    final status = widget.status;
    final rows = FadeTransition(
      opacity: _c,
      child: Column(children: [
        for (var i = 0; i < 6; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(children: [
              bar(44, 44, 14),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                bar(140, 14),
                const SizedBox(height: 8),
                bar(96, 10),
              ]),
              const Spacer(),
              bar(72, 14),
            ]),
          ),
      ]),
    );
    final list = ListView(
      // Kartu dengan huruf besar di layar pendek harus tetap bisa digulir ke tombolnya.
      physics: status == null ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
      padding: const EdgeInsets.all(16) +
          EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      children: [
        AnimatedSwitcher(
          duration: SkeletonList.fade,
          child: status ??
              FadeTransition(
                  opacity: _c, child: bar(double.infinity, SkeletonList.cardHeight, 28)),
        ),
        const SizedBox(height: 24),
        rows,
      ],
    );
    // Sesudah ada kartu, teksnya yang dibacakan.
    return Semantics(label: status == null ? tr('Memuat data', 'Loading data') : null, child: list);
  }
}
