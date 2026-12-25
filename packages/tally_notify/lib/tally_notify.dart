import 'package:flutter/services.dart';

/// Kanal ke `TallyNotifyPlugin`. Terdaftar otomatis, juga di isolate latar.
class TallyNotify {
  static const channel = MethodChannel('tally/notify');

  /// false bila tidak tampil (izin atau saluran dimatikan).
  static Future<bool> show({
    required int id,
    required String channelId,
    required String channelName,
    required String title,
    required String body,
    required List<String> lines,
    required String publicTitle,
    required String target,
  }) => _flag('show', {
    'id': id,
    'channelId': channelId,
    'channelName': channelName,
    'title': title,
    'body': body,
    'lines': lines,
    'publicTitle': publicTitle,
    'target': target,
  });

  static Future<bool> enabled() => _flag('enabled');

  /// Android 13+ memunculkan dialog; versi lama langsung menjawab keadaan sekarang.
  static Future<bool> requestPermission() => _flag('requestPermission');

  static Future<void> cancelAll() => channel.invokeMethod<void>('cancelAll');

  static Future<bool> openAppSettings() => _flag('openAppSettings');

  /// Halaman auto-start pabrikan; bila tidak ada, info aplikasi. false bila
  /// tidak ada yang terbuka.
  static Future<bool> openAutoStart() => _flag('openAutoStart');

  /// `build` (versionCode) dan `name` (versionName) aplikasi yang terpasang.
  static Future<Map<String, Object?>?> appVersion() =>
      channel.invokeMapMethod<String, Object?>('appVersion');

  /// Membuka halaman situs Tally di peramban; alamat lain ditolak di Kotlin.
  static Future<bool> openWeb(String url) => _flag('openWeb', {'url': url});

  /// Target notifikasi yang membuka aplikasi; null sesudah dibaca sekali.
  static Future<String?> launchTarget() => channel.invokeMethod<String>('launchTarget');

  /// Ketukan notifikasi saat aplikasi sudah hidup.
  static void onTap(void Function(String target)? handler) {
    channel.setMethodCallHandler(
      handler == null
          ? null
          : (call) async {
              if (call.method == 'open') handler(call.arguments as String);
            },
    );
  }

  static Future<bool> _flag(String method, [Object? arguments]) async =>
      await channel.invokeMethod<bool>(method, arguments) ?? false;
}
