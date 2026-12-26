import '../../sync/errors.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/wib.dart';
import '../../sync/sync_controller.dart';
import '../guide/guide.dart';
import '../../core/language.dart';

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
            header: true, child: Text(tr('Sinkronisasi', 'Sync'), style: theme.textTheme.titleLarge)),
        const SizedBox(height: 8),
        Text(last == null
            ? tr('Belum pernah sinkron', 'Never synced')
            : tr('Sinkron terakhir: ${Fmt.date(last)}, ${TimeOfDay.fromDateTime(last).format(context)}',
              'Last sync: ${Fmt.date(last)}, ${TimeOfDay.fromDateTime(last).format(context)}')),
        const SizedBox(height: 12),
        PressableScale(
          child: FilledButton(
            onPressed: c.canSync ? () => c.sync(interactive: true) : null,
            child: Text(c.canSync ? tr('Sinkronkan', 'Sync') : tr('Menyinkronkan…', 'Syncing…')),
          ),
        ),
        const SizedBox(height: 4),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => openGuide(context),
          child: Text(tr('Panduan memulai', 'Getting started')),
        ),
        if (c.autoRunning) ...[
          const SizedBox(height: 8),
          Text(tr('Sedang mengambil email baru…', 'Fetching new emails…')),
        ],
        if (result != null && !c.busy) ...[
          const SizedBox(height: 12),
          if (result.accountMismatch case final gmail?) ...[
            Text(
              tr('Gmail yang terhubung ($gmail) berbeda dari akun aplikasi (${c.userEmail}). '
'Tidak ada yang disinkronkan.',
'The connected Gmail ($gmail) differs from your app account (${c.userEmail}). '
'Nothing was synced.'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: c.changeGmailAccount,
              child: Text(tr('Ganti akun Gmail', 'Change Gmail account')),
            ),
          ] else if (result.needsAuth)
            Text(
              relocalize(result.error ?? tr('Izin Gmail diperlukan. Ketuk Sinkronkan untuk memberi izin.', 'Gmail access is needed. Tap Sync to allow it.')),
              style: TextStyle(color: theme.colorScheme.error),
            )
          else ...[
            Text(tr('Baru ${result.inserted} · Diabaikan ${result.ignored} · Gagal ${result.failed}',
              'New ${result.inserted} · Ignored ${result.ignored} · Failed ${result.failed}')),
            if (result.error case final error?) ...[
              const SizedBox(height: 8),
              Text(relocalize(error), style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ],
      ],
    );
  }
}
