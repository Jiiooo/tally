@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Skrip dijalankan sungguhan, selalu ke folder sementara (tidak pernah ~/keys atau android/).
void main() {
  late Directory tmp;
  late String keystore;
  late String props;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('kunci_uji');
    keystore = '${tmp.path}/keys/uji.jks';
    props = '${tmp.path}/key.properties';
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<(int, String)> jalankan(String sandi, [String? ulang, void Function()? saatDiminta]) async {
    final p = await Process.start(
      'bash',
      ['tool/buat_kunci_rilis.sh'],
      environment: {'TALLY_KEYSTORE': keystore, 'TALLY_KEY_PROPERTIES': props},
    );
    final stdout = p.stdout.transform(utf8.decoder).join();
    final stderr = StringBuffer();
    final diminta = Completer<void>();
    final selesai = p.stderr.transform(utf8.decoder).listen((teks) {
      stderr.write(teks);
      if (!diminta.isCompleted) diminta.complete();
    }).asFuture<void>();
    // Prompt muncul setelah pemeriksaan "sudah ada".
    await diminta.future;
    saatDiminta?.call();
    p.stdin.write('$sandi\n${ulang ?? sandi}\n');
    p.stdin.close().ignore();
    final kode = await p.exitCode;
    await selesai;
    return (kode, '${await stdout}$stderr');
  }

  test('password tidak sama atau terlalu pendek: tidak ada berkas dibuat', () async {
    for (final (a, b) in [('sandi-panjang', 'sandi-lain-1'), ('pendek', 'pendek')]) {
      final (kode, _) = await jalankan(a, b);
      expect(kode, isNot(0));
      expect(File(keystore).existsSync(), isFalse);
      expect(File(props).existsSync(), isFalse);
    }
  });

  test('membuat kunci, meng-escape password, dan menolak menimpa', () async {
    const sandi = r' uji #1 \dua =tiga: ';
    final (kode, keluaran) = await jalankan(sandi);
    expect(kode, 0, reason: keluaran);
    expect(keluaran, contains('SHA1:'));
    expect(keluaran, contains('SHA256:'));
    expect(keluaran, isNot(contains(sandi)));
    final isi = File(props).readAsStringSync();
    // Spasi di awal dan backslash harus di-escape untuk java.util.Properties.
    expect(isi, contains(r'storePassword=\ uji #1 \\dua =tiga: ' '\n'));
    expect(isi, contains(r'keyPassword=\ uji #1 \\dua =tiga: ' '\n'));
    expect(isi, contains('storeFile=$keystore\n'));
    expect(File(keystore).statSync().modeString(), 'rw-------');

    final sebelum = File(keystore).readAsBytesSync();
    final (kedua, pesan) = await jalankan(sandi);
    expect(kedua, isNot(0));
    expect(pesan, contains('tidak akan ditimpa'));
    expect(File(keystore).readAsBytesSync(), sebelum);
  });

  test('berkas yang muncul saat menunggu password tidak ditimpa atau dihapus', () async {
    for (final path in [keystore, props]) {
      final milikLain = File(path);
      final (kode, _) = await jalankan('sandi-panjang', null, () {
        milikLain.createSync(recursive: true);
        milikLain.writeAsStringSync('milik proses lain');
      });
      expect(kode, isNot(0));
      expect(milikLain.readAsStringSync(), 'milik proses lain');
      final sisa = tmp.listSync(recursive: true).whereType<File>().map((f) => f.path);
      expect(sisa, [path], reason: 'tidak ada berkas setengah jadi');
      milikLain.deleteSync();
    }
  });
}
