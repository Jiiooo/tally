import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../background/background_controller.dart';
import '../../background/background_state.dart';
import '../../core/formatters.dart';
import '../../core/wib.dart';
import '../../sync/sync_controller.dart';

/// Kalimat pertama peringatan, dipakai juga di Pengaturan.
String lastSuccessText(BuildContext context, DateTime? ok) {
  if (ok == null) return 'Belum pernah berhasil sejak dinyalakan.';
  final at = toWib(ok);
  return 'Terakhir berhasil ${Fmt.date(at)}, ${TimeOfDay.fromDateTime(at).format(context)}.';
}

/// Sinkron otomatis macet lebih dari sehari. Tidak pernah tampil bersama
/// `BackgroundOffer`: tawaran hanya untuk yang mati, ini hanya untuk yang menyala.
class SyncWarning extends StatelessWidget {
  const SyncWarning({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<BackgroundController?>();
    if (c == null || !c.showWarning) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final killed = c.stuck == SyncStuck.killed;
    final first = lastSuccessText(context, c.lastOk);
    final sync = killed ? null : context.watch<SyncController>();
    final summary = c.lastRun?.summary ?? '';
    final body = killed
        ? '$first HP ini kemungkinan menghentikan Tally di latar belakang. '
              'Izinkan Tally berjalan otomatis (auto-start).'
        : '$first ${summary.endsWith('.') ? summary : '$summary.'}';
    final primary = FilledButton(
      onPressed: killed
          ? c.openAutoStart
          : sync!.canSync
          ? () => sync.sync(interactive: true)
          : null,
      child: Text(killed ? 'Buka pengaturan' : 'Sinkronkan sekarang', textAlign: TextAlign.center),
    );
    final later = TextButton(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: c.snoozeWarning,
      child: const Text('Nanti saja'),
    );
    // Huruf besar: dua tombol sebaris membuat labelnya pecah per suku kata.
    final stacked = MediaQuery.textScalerOf(context).scale(12) > 15;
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
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: theme.colorScheme.secondary),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    killed ? 'Sinkron otomatis berhenti' : 'Sinkron otomatis gagal terus',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(body),
          const SizedBox(height: 12),
          if (stacked) ...[
            primary,
            later,
          ] else
            Row(
              children: [
                Expanded(child: primary),
                const SizedBox(width: 8),
                later,
              ],
            ),
        ],
      ),
    );
  }
}
