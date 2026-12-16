import 'package:flutter/material.dart';

import '../data/ledger_controller.dart';
import 'empty_state.dart';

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
    final content = RefreshIndicator(onRefresh: ledger.load, child: builder(context));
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

class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainer;
    Widget bar(double width, double height) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
        );
    return Semantics(
      label: 'Memuat data',
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          bar(double.infinity, 120),
          const SizedBox(height: 24),
          for (var i = 0; i < 6; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(children: [
                bar(40, 40),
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
    );
  }
}
