import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../background/background_controller.dart';

/// Tawaran sekali, setelah sinkron manual pertama berhasil. Hilang begitu dijawab.
class BackgroundOffer extends StatelessWidget {
  const BackgroundOffer({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<BackgroundController?>();
    if (c == null || !c.offer) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('Sinkron otomatis?', style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tally bisa mengambil email bank kira-kira tiap jam walau ditutup, dan mengabari '
            'transaksi baru. Bisa diubah di Pengaturan.',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(onPressed: c.acceptOffer, child: const Text('Nyalakan')),
              ),
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: c.dismissOffer,
                child: const Text('Nanti saja'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
