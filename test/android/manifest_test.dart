import 'dart:io';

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

  test('release tidak ditandatangani debug key', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, isNot(contains('getByName("debug")')));
    expect(gradle, contains('key.properties'));
  });
}
