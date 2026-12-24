import 'package:tally_notify/tally_notify.dart';

import 'notices.dart';

/// Notifikasi dan halaman pengaturan HP. Diganti palsu di tes.
abstract class Notifier {
  /// false bila tidak tersampaikan (izin ditolak atau salurannya dimatikan).
  Future<bool> show(Notice notice);

  /// false bila notifikasi Tally dimatikan di HP.
  Future<bool> enabled();

  /// Android 13+: minta izin. Versi lama tidak bertanya apa pun.
  Future<bool> requestPermission();

  Future<void> cancelAll();

  /// Halaman "Info aplikasi" (notifikasi dan baterai ada di sana).
  Future<bool> openAppSettings();

  /// Halaman auto-start pabrikan, atau info aplikasi.
  Future<bool> openAutoStart();

  /// Target dari notifikasi yang membuka aplikasi, sekali saja.
  Future<NoticeTarget?> launchTarget();

  /// Ketukan saat aplikasi sudah hidup.
  void onTap(void Function(NoticeTarget target)? handler);
}

class PlatformNotifier implements Notifier {
  const PlatformNotifier();

  @override
  Future<bool> show(Notice notice) => TallyNotify.show(
    // Satu nomor per notifikasi, agar yang belum dibaca tidak tertimpa.
    id: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
    channelId: notice.channel.id,
    channelName: notice.channel.label,
    title: notice.title,
    body: notice.body,
    lines: notice.lines,
    publicTitle: notice.publicTitle,
    target: notice.target.name,
  );

  @override
  Future<bool> enabled() => TallyNotify.enabled();

  @override
  Future<bool> requestPermission() => TallyNotify.requestPermission();

  @override
  Future<void> cancelAll() => TallyNotify.cancelAll();

  @override
  Future<bool> openAppSettings() => TallyNotify.openAppSettings();

  @override
  Future<bool> openAutoStart() => TallyNotify.openAutoStart();

  @override
  Future<NoticeTarget?> launchTarget() async => _target(await TallyNotify.launchTarget());

  @override
  void onTap(void Function(NoticeTarget target)? handler) => TallyNotify.onTap(
    handler == null
        ? null
        : (name) {
            final target = _target(name);
            if (target != null) handler(target);
          },
  );

  static NoticeTarget? _target(String? name) => NoticeTarget.values.asNameMap()[name];
}
