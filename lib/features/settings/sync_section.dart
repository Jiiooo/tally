import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/wib.dart';
import '../../sync/sync_controller.dart';
import '../guide/guide.dart';

/// Sinkronisasi Gmail: tombol manual, waktu terakhir, dan hasil run.
class SyncSection extends StatelessWidget {
  const SyncSection({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SyncController>();
    final theme = Theme.of(context);
    final result = c.result;
    final last = c.lastSyncedAt == null ? null : toWib(c.lastSyncedAt!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
            header: true, child: Text('Sinkronisasi', style: theme.textTheme.titleLarge)),
        const SizedBox(height: 8),
        Text(last == null
            ? 'Belum pernah sinkron'
            : 'Sinkron terakhir: ${Fmt.date(last)}, ${TimeOfDay.fromDateTime(last).format(context)}'),
        const SizedBox(height: 12),
        PressableScale(
          child: FilledButton(
            onPressed: c.canSync ? () => c.sync(interactive: true) : null,
            child: Text(c.canSync ? 'Sinkronkan' : 'Menyinkronkan…'),
          ),
        ),
        const SizedBox(height: 4),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => openGuide(context),
          child: const Text('Panduan memulai'),
        ),
        if (c.autoRunning) ...[
          const SizedBox(height: 8),
          const Text('Sedang mengambil email baru…'),
        ],
        if (result != null && !c.busy) ...[
          const SizedBox(height: 12),
          if (result.accountMismatch case final gmail?) ...[
            Text(
              'Gmail yang terhubung ($gmail) berbeda dari akun aplikasi (${c.userEmail}). '
              'Tidak ada yang disinkronkan.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: c.changeGmailAccount,
              child: const Text('Ganti akun Gmail'),
            ),
          ] else if (result.needsAuth)
            Text(
              result.error ?? 'Izin Gmail diperlukan. Ketuk Sinkronkan untuk memberi izin.',
              style: TextStyle(color: theme.colorScheme.error),
            )
          else ...[
            Text('Baru ${result.inserted} · Diabaikan ${result.ignored} · Gagal ${result.failed}'),
            if (result.error case final error?) ...[
              const SizedBox(height: 8),
              Text(error, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ],
      ],
    );
  }
}
