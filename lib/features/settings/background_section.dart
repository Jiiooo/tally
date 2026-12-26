import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../background/background_controller.dart';
import '../../background/background_state.dart';
import '../../core/formatters.dart';
import '../../core/wib.dart';
import '../dashboard/sync_warning.dart';
import '../../core/language.dart';

/// Sinkron latar: sakelar, hasil run terakhir, notifikasi, dan catatan baterai.
class BackgroundSection extends StatelessWidget {
  const BackgroundSection({super.key, required this.controller});

  final BackgroundController controller;

  String _lastRun(BuildContext context) {
    final run = controller.lastRun;
    if (run == null) return tr('Terakhir jalan di latar belakang: belum pernah', 'Last background run: never');
    final at = toWib(run.at);
    return tr('Terakhir jalan di latar belakang: ${Fmt.date(at)}, '
        '${TimeOfDay.fromDateTime(at).format(context)}',
      'Last background run: ${Fmt.date(at)}, '
        '${TimeOfDay.fromDateTime(at).format(context)}');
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
        Semantics(header: true, child: Text(tr('Sinkron otomatis', 'Automatic sync'), style: theme.textTheme.titleLarge)),
        const SizedBox(height: 8),
        Text(tr('Tally mengambil email bank kira-kira tiap jam, juga saat aplikasi ditutup.', 'Tally fetches bank emails about once an hour, even when the app is closed.')),
        const SizedBox(height: 8),
        Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Sinkron di latar belakang', 'Sync in the background')),
                value: c.enabled,
                onChanged: c.loaded ? c.setEnabled : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Notifikasi', 'Notifications')),
                subtitle: Text(tr('Transaksi baru, anggaran, dan tagihan.', 'New transactions, budgets, and bills.'), style: muted),
                value: c.enabled && c.notifications,
                onChanged: c.enabled ? c.setNotifications : null,
              ),
            ],
          ),
        ),
        if (c.enabled && c.blocked) ...[
          Text(
            tr('HP ini belum mengizinkan notifikasi Tally. Sinkron tetap jalan. Untuk menerima '
            'notifikasi, buka pengaturan aplikasi lalu izinkan Notifikasi.', "This phone hasn't allowed Tally's notifications. Sync still runs. To get notifications, open the app settings and allow Notifications."),
            style: attention,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: fullWidth,
            onPressed: c.openAppSettings,
            child: Text(tr('Izinkan notifikasi', 'Allow notifications')),
          ),
        ],
        const SizedBox(height: 12),
        Text(_lastRun(context), style: muted),
        if (run != null) Text(run.summary, style: run.status == RunStatus.ok ? muted : attention),
        if (c.stuck != null) Text(lastSuccessText(context, c.lastOk), style: attention),
        if (c.enabled) ...[
          const SizedBox(height: 16),
          Text(
            tr('Sebagian HP (misalnya TECNO, Infinix, Xiaomi, Oppo, vivo) mematikan aplikasi di '
            'latar belakang. Kalau sinkron jarang jalan, izinkan Tally berjalan otomatis '
            '(auto-start) dan di pengaturan baterai. Nama menunya beda di tiap HP; bila halaman '
            'auto-start tidak ditemukan, info aplikasi yang terbuka.', 'Some phones (such as TECNO, Infinix, Xiaomi, Oppo, vivo) close apps in the background. If sync rarely runs, allow Tally to auto-start and check the battery settings. Menu names differ between phones; if the auto-start page isn\'t found, the app info page opens.'),
            style: muted,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: fullWidth,
            onPressed: c.openAutoStart,
            child: Text(tr('Buka pengaturan auto-start', 'Open auto-start settings')),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: fullWidth,
            onPressed: c.openAppSettings,
            child: Text(tr('Buka info aplikasi', 'Open app info')),
          ),
          if (kDebugMode)
            TextButton(onPressed: c.runNow, child: Text(tr('Jalankan sekarang (debug)', 'Run now (debug)'))),
        ],
      ],
    );
  }
}
