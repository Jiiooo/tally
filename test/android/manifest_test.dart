import 'dart:io';

import 'package:expense_tracker/core/update/update_info.dart';
import 'package:expense_tracker/data/csv_import.dart';
import 'package:expense_tracker/features/quick_entry/quick_services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Tanpa ini build release tidak bisa terhubung ke jaringan.
  test('AndroidManifest.xml utama meminta izin INTERNET', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android.permission.INTERNET'));
  });

  test('izin kamera dan mikrofon dideklarasikan, perangkat tanpa keduanya tetap bisa memasang', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final p in ['CAMERA', 'RECORD_AUDIO']) {
      expect(manifest, contains('android.permission.$p'));
    }
    expect(manifest, contains('android.hardware.camera" android:required="false"'));
    expect(manifest, contains('android.hardware.microphone" android:required="false"'));
    expect(manifest, contains('android.speech.RecognitionService'));
  });

  test('data app tidak ikut backup atau transfer perangkat', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
    for (final name in ['backup_rules', 'data_extraction_rules']) {
      final xml = File('android/app/src/main/res/xml/$name.xml').readAsStringSync();
      for (final domain in ['sharedpref', 'database', 'file']) {
        expect(xml, contains('<exclude domain="$domain" path="."/>'), reason: name);
      }
      expect(xml, isNot(contains('<include')), reason: name);
    }
  });

  test('MainActivity: splash sistem dibuang seketika, sebelum super.onCreate', () {
    final activity = File('android/app/src/main/kotlin/com/jiiooo/expense_tracker/MainActivity.kt')
        .readAsStringSync();
    final remove = activity.indexOf('splashScreen.setOnExitAnimationListener { it.remove() }');
    expect(remove, greaterThan(activity.indexOf('Build.VERSION.SDK_INT >= Build.VERSION_CODES.S')));
    expect(activity.indexOf('super.onCreate(savedInstanceState)'), greaterThan(remove));
  });

  test('MainActivity: kanal pengaturan suara, halaman suara dulu baru Pengaturan umum', () {
    final activity = File('android/app/src/main/kotlin/com/jiiooo/expense_tracker/MainActivity.kt')
        .readAsStringSync();
    expect(activity, contains('"${voiceSettingsChannel.name}"'));
    final voice = activity.indexOf('open(Settings.ACTION_VOICE_INPUT_SETTINGS) -> "voice_input"');
    final general = activity.indexOf('open(Settings.ACTION_SETTINGS) -> "settings"');
    expect(voice, isNonNegative);
    expect(general, greaterThan(voice));
    expect(activity, contains('else -> "none"'));
    // Di task sendiri, agar ikon Tally tidak membuka halaman pengaturan.
    expect(activity, contains('Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK'));
    expect(activity, contains('catch (_: ActivityNotFoundException)'));
  });

  test(
    'sinkron latar: tanpa layanan latar depan, alarm persis, atau minta pengecualian baterai',
    () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      for (final p in ['FOREGROUND_SERVICE', 'FOREGROUND_SERVICE_SHORT_SERVICE']) {
        expect(manifest, contains('android.permission.$p" tools:node="remove"'));
      }
      expect(manifest, isNot(contains('REQUEST_IGNORE_BATTERY_OPTIMIZATIONS')));
      expect(manifest, isNot(contains('SCHEDULE_EXACT_ALARM')));
      final plugin = File('packages/tally_notify/android/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect('uses-permission'.allMatches(plugin), hasLength(1));
      expect(plugin, contains('android.permission.POST_NOTIFICATIONS'));
    },
  );

  test('notifikasi: layar kunci tanpa isi, tidak diteruskan, ketukan tidak bisa diubah', () {
    final kotlin = File(
      'packages/tally_notify/android/src/main/kotlin/com/jiiooo/tally_notify/TallyNotifyPlugin.kt',
    ).readAsStringSync();
    expect(kotlin, contains('setVisibility(Notification.VISIBILITY_PRIVATE)'));
    expect(kotlin, contains('setPublicVersion(public)'));
    expect(kotlin, contains('val public = builder(channelId, publicTitle, tap).build()'));
    expect(kotlin, contains('setLocalOnly(true)'));
    expect(kotlin, contains('PendingIntent.FLAG_IMMUTABLE'));
    expect(kotlin, contains('setComponent(launcher.component)'));
    expect(kotlin, isNot(contains('Log.')));
  });

  test('halaman auto-start: tanpa izin atau queries baru, jatuh ke info aplikasi', () {
    const root = 'packages/tally_notify/android/src/main';
    final kotlin = File('$root/kotlin/com/jiiooo/tally_notify/TallyNotifyPlugin.kt')
        .readAsStringSync();
    expect(kotlin, contains('"openAutoStart" -> result.success(openAutoStart())'));
    expect(kotlin, contains('com.transsion.phonemaster'));
    expect(kotlin, contains('com.cyin.himgr.autostart.AutoStartActivity'));
    expect(kotlin, contains('openAppSettings()'));
    expect(kotlin, contains('catch (_: SecurityException)'));
    // Izin yang dideklarasikan sumber kita sendiri tidak bertambah; 10 izin aplikasi
    // jadi berasal dari ini ditambah gabungan plugin.
    List<String> permissions(String path) => [
      for (final m in RegExp(r'uses-permission android:name="([^"]+)"(?![^>]*tools:node="remove")')
          .allMatches(File(path).readAsStringSync()))
        m[1]!.split('.').last,
    ];
    expect(permissions('android/app/src/main/AndroidManifest.xml'),
        ['INTERNET', 'CAMERA', 'RECORD_AUDIO']);
    expect(permissions('$root/AndroidManifest.xml'), ['POST_NOTIFICATIONS']);
    expect(File('$root/AndroidManifest.xml').readAsStringSync(), isNot(contains('<queries')));
  });

  test('versi baru: hanya halaman situs, ditegakkan lagi di Kotlin, tanpa izin', () {
    final kotlin = File(
      'packages/tally_notify/android/src/main/kotlin/com/jiiooo/tally_notify/TallyNotifyPlugin.kt',
    ).readAsStringSync();
    expect(kotlin, contains('private const val SITE = "$updateSite"'));
    expect(kotlin, contains('"openWeb" -> result.success(openWeb(call.argument<String>("url")))'));
    expect(kotlin, contains('"appVersion" -> result.success(appVersion())'));
    expect(kotlin, contains('!url.startsWith(SITE) || url.contains("..")'));
    expect(kotlin, contains("it == '%' || it == '\\\\'"));
    expect(kotlin, contains('uri.scheme != "https" || uri.encodedAuthority != "jiiooo.github.io"'));
    expect(kotlin, contains('uri.encodedPath?.startsWith("/tally-site/") != true'));
    expect(kotlin, contains('Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE)'));
    expect(kotlin, contains('info.longVersionCode'));
    // Tidak pernah mengunduh atau memasang.
    expect(kotlin, isNot(contains('DownloadManager')));
    expect(kotlin, isNot(contains('PackageInstaller')));
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, isNot(contains('REQUEST_INSTALL_PACKAGES')));
  });

  test('simpan CSV: tanpa izin, di luar thread utama, tanpa salinan di cache', () {
    const root = 'packages/tally_files/android/src/main';
    expect(File('$root/AndroidManifest.xml').readAsStringSync(), isNot(contains('permission')));
    final kotlin = File('$root/kotlin/com/jiiooo/tally_files/TallyFilesPlugin.kt')
        .readAsStringSync();
    expect(kotlin, contains('Intent.ACTION_CREATE_DOCUMENT'));
    expect(kotlin, contains('result.error("busy", null, null)'));
    expect(kotlin, contains('onDetachedFromActivityForConfigChanges'));
    expect(kotlin, contains('thread {'));
    for (final forbidden in ['cacheDir', 'createTempFile', 'FileOutputStream', 'Log.']) {
      expect(kotlin, isNot(contains(forbidden)));
    }
  });

  test('buka CSV: hanya alamat content, dibatasi 5 MB, tanpa akses yang disimpan', () {
    final kotlin = File(
      'packages/tally_files/android/src/main/kotlin/com/jiiooo/tally_files/TallyFilesPlugin.kt',
    ).readAsStringSync();
    expect(kotlin, contains('Intent.ACTION_OPEN_DOCUMENT'));
    expect(kotlin, contains('Intent.EXTRA_MIME_TYPES'));
    expect(kotlin, contains('uri.scheme != "content"'));
    expect(kotlin, contains('MAX_OPEN_BYTES = 5 * 1024 * 1024'));
    expect(maxImportBytes, 5 * 1024 * 1024);
    for (final code in ['too_large', 'read_failed', 'busy', 'no_picker']) {
      expect(kotlin, contains('"$code"'));
    }
    expect(kotlin, isNot(contains('takePersistableUriPermission')));
  });

  test('release tidak ditandatangani debug key', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, isNot(contains('getByName("debug")')));
    expect(gradle, contains('key.properties'));
  });
}
