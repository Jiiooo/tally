import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../background/background_controller.dart';
import '../../background/background_state.dart';
import '../../core/formatters.dart';
import '../../core/wib.dart';
import '../dashboard/sync_warning.dart';

/// Sinkron latar: sakelar, hasil run terakhir, notifikasi, dan catatan baterai.
class BackgroundSection extends StatelessWidget {
  const BackgroundSection({super.key, required this.controller});

  final BackgroundController controller;

  String _lastRun(BuildContext context) {
    final run = controller.lastRun;
    if (run == null) return 'Terakhir jalan di latar belakang: belum pernah';
    final at = toWib(run.at);
    return 'Terakhir jalan di latar belakang: ${Fmt.date(at)}, '
        '${TimeOfDay.fromDateTime(at).format(context)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final attention = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.secondary);
    final run = c.lastRun;
    final fullWidth = OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text('Sinkron otomatis', style: theme.textTheme.titleLarge)),
        const SizedBox(height: 8),
        const Text('Tally mengambil email bank kira-kira tiap jam, juga saat aplikasi ditutup.'),
        const SizedBox(height: 8),
        Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Sinkron di latar belakang'),
                value: c.enabled,
                onChanged: c.loaded ? c.setEnabled : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Notifikasi'),
                subtitle: Text('Transaksi baru, anggaran, dan tagihan.', style: muted),
                value: c.enabled && c.notifications,
                onChanged: c.enabled ? c.setNotifications : null,
              ),
            ],
          ),
        ),
        if (c.enabled && c.blocked) ...[
          Text(
            'HP ini belum mengizinkan notifikasi Tally. Sinkron tetap jalan. Untuk menerima '
            'notifikasi, buka pengaturan aplikasi lalu izinkan Notifikasi.',
            style: attention,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: fullWidth,
            onPressed: c.openAppSettings,
            child: const Text('Izinkan notifikasi'),
          ),
        ],
        const SizedBox(height: 12),
        Text(_lastRun(context), style: muted),
        if (run != null) Text(run.summary, style: run.status == RunStatus.ok ? muted : attention),
        if (c.stuck != null) Text(lastSuccessText(context, c.lastOk), style: attention),
        if (c.enabled) ...[
          const SizedBox(height: 16),
          Text(
            'Sebagian HP (misalnya TECNO, Infinix, Xiaomi, Oppo, vivo) mematikan aplikasi di '
            'latar belakang. Kalau sinkron jarang jalan, izinkan Tally berjalan otomatis '
            '(auto-start) dan di pengaturan baterai. Nama menunya beda di tiap HP; bila halaman '
            'auto-start tidak ditemukan, info aplikasi yang terbuka.',
            style: muted,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: fullWidth,
            onPressed: c.openAutoStart,
            child: const Text('Buka pengaturan auto-start'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: fullWidth,
            onPressed: c.openAppSettings,
            child: const Text('Buka info aplikasi'),
          ),
          if (kDebugMode)
            TextButton(onPressed: c.runNow, child: const Text('Jalankan sekarang (debug)')),
        ],
      ],
    );
  }
}
