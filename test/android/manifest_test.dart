import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // Tanpa ini build release tidak bisa terhubung ke jaringan.
  test('AndroidManifest.xml utama meminta izin INTERNET', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android.permission.INTERNET'));
  });
}
