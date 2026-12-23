import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/ledger_controller.dart';
import '../sync/sync_controller.dart';
import '../sync/sync_service.dart';
import 'empty_state.dart';
import 'tally_refresh.dart';

/// Memuat (skeleton), gagal (pesan + coba lagi), atau isi. Data lama tetap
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
          ? const SkeletonList()
          : EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Data belum termuat',
              message: error,
              action: FilledButton.tonal(
                  style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
                  onPressed: ledger.load,
                  child: const Text('Coba lagi')),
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
          title: Text('Belum diperbarui. $error', style: TextStyle(color: cs.onSecondaryContainer)),
          trailing: TextButton(onPressed: ledger.load, child: const Text('Coba lagi')),
        ),
      ),
      Expanded(child: content),
    ]);
  }
}

/// Keadaan kosong yang tahu sinkron pertama: selagi email masih dibaca, [idle]
/// diganti keterangan "sedang bekerja".
class SyncAwareEmpty extends StatelessWidget {
  const SyncAwareEmpty({super.key, required this.idle, this.arriving = 'Transaksimu'});

  final Widget idle;

  /// Yang akan muncul di layar ini setelah sinkron selesai.
  final String arriving;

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
      title: 'Sedang membaca email bank',
      message: 'Tally membaca email ${SyncService.firstWindow.inDays} hari terakhir. '
          '$arriving muncul di sini setelah selesai.',
    );
  }
}

class SkeletonList extends StatefulWidget {
  const SkeletonList({super.key});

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
    return Semantics(
      label: 'Memuat data',
      child: FadeTransition(
        opacity: _c,
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            bar(double.infinity, 184, 28),
            const SizedBox(height: 24),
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
          ],
        ),
      ),
    );
  }
}
