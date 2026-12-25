import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:expense_tracker/core/update/update_client.dart';
import 'package:expense_tracker/core/update/update_controller.dart';
import 'package:expense_tracker/core/update/update_info.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _page = 'https://jiiooo.github.io/tally-site/unduh.html';

Map<String, Object?> _json([Map<String, Object?> change = const {}]) => {
  'build': 21,
  'versi': '1.10.0',
  'catatan': ['Panduan baru', 'Perbaikan kecil'],
  'halaman': _page,
  ...change,
};

List<int> _bytes(Object? json) => utf8.encode(jsonEncode(json));

UpdateInfo? _parse([Map<String, Object?> change = const {}]) => parseUpdate(_bytes(_json(change)));

void main() {
  group('isi version.json', () {
    test('yang benar', () {
      final info = _parse()!;
      expect((info.build, info.version, info.page), (21, '1.10.0', _page));
      expect(info.notes, ['Panduan baru', 'Perbaikan kecil']);
    });

    for (final (name, change) in <(String, Map<String, Object?>)>[
      ('build teks', {'build': '21'}),
      ('build pecahan', {'build': 21.5}),
      ('build 21.0', {'build': 21.0}),
      ('build nol', {'build': 0}),
      ('build negatif', {'build': -3}),
      ('build terlalu besar', {'build': 1000000}),
      ('versi satu angka', {'versi': '2'}),
      ('versi empat bagian', {'versi': '1.2.3.4'}),
      ('versi berhuruf', {'versi': '1.2.0-rc'}),
      ('versi dengan baris baru', {'versi': '1.2.0\n'}),
      ('versi raksasa', {'versi': '${'9' * 40}.0'}),
      ('versi angka', {'versi': 1.2}),
      ('catatan teks', {'catatan': 'x'}),
      ('catatan berisi angka', {'catatan': ['a', 1]}),
      ('catatan tidak ada', {'catatan': null}),
    ]) {
      test('ditolak: $name', () => expect(_parse(change), isNull));
    }

    test('ditolak: bukan objek, bukan JSON, bukan UTF-8, bersarang dalam', () {
      for (final bytes in [
        _bytes([1]),
        _bytes('x'),
        _bytes(null),
        utf8.encode('<html>'),
        [0xff, 0xfe, 0x00],
        utf8.encode('[' * 8000),
        <int>[],
      ]) {
        expect(parseUpdate(bytes), isNull);
      }
    });

    test('batas 16 KB', () {
      final base = _bytes(_json());
      List<int> padded(int size) => [...base, ...List.filled(size - base.length, 0x20)];
      expect(parseUpdate(padded(maxUpdateBytes)), isNotNull);
      expect(parseUpdate(padded(maxUpdateBytes + 1)), isNull);
    });

    test('catatan: 3 teratas, 120 karakter, tanpa karakter kendali', () {
      final notes = _parse({
        'catatan': ['\u0000\n  ', 'a\u202eb\u0007c\u2066d\r\n', '😀' * 200, 'tiga', 'empat'],
      })!.notes;
      expect(notes, ['abcd', '😀' * 120, 'tiga']);
    });

    test('halaman buruk hanya menghilangkan tombol', () {
      for (final page in [null, 7, 'https://jahat.example/']) {
        final info = _parse({'halaman': page})!;
        expect(info.page, isNull);
        expect(info.build, 21);
      }
    });
  });

  test('hanya halaman di situs Tally', () {
    for (final ok in [_page, updateSite, privacyUrl, '${updateSite}a/b?c=1#d']) {
      expect(isSitePage(ok), isTrue, reason: ok);
    }
    for (final bad in [
      'https://jiiooo.github.io.evil.example/tally-site/',
      'https://jiiooo.github.io@evil.example/tally-site/',
      'https://user@jiiooo.github.io/tally-site/',
      'https://jiiooo.github.io:8443/tally-site/',
      'https://jiiooo.github.io:443/tally-site/',
      'http://jiiooo.github.io/tally-site/',
      'HTTPS://jiiooo.github.io/tally-site/',
      'https://JIIOOO.github.io/tally-site/',
      'https://jiiooo.github.io/lain/',
      'https://jiiooo.github.io/tally-site',
      'https://jiiooo.github.io/tally-site-palsu/',
      'https://jiiooo.github.io/tally-site/../lain/',
      'https://jiiooo.github.io/tally-site/%2e%2e/lain/',
      'https://jiiooo.github.io/tally-site/\\..\\lain',
      'https://jiiooo.github.io/tally-site/a b',
      'https://jiiooo.github.io/tally-site/\n',
      'https://jiiooo.github.io/tally-site/é',
      ' https://jiiooo.github.io/tally-site/',
      'intent://jiiooo.github.io/tally-site/',
      'javascript:alert(1)',
      '',
    ]) {
      expect(isSitePage(bad), isFalse, reason: bad);
    }
  });

  test('24 jam dan 7 hari', () {
    final now = DateTime(2026, 12, 15, 12);
    expect(checkDue(null, now), isTrue);
    expect(checkDue(now.subtract(const Duration(hours: 23, minutes: 59)), now), isFalse);
    expect(checkDue(now.subtract(const Duration(hours: 24)), now), isTrue);
    expect(checkDue(now.add(const Duration(minutes: 1)), now), isTrue);

    final until = now.add(snoozeUpdateFor);
    bool snoozed(int build, DateTime at) =>
        updateSnoozed(build, snoozedBuild: 21, until: until, now: at);
    expect(snoozed(21, now), isTrue);
    expect(snoozed(22, now), isFalse);
    expect(snoozed(21, until), isFalse);
    // Jam HP dimundurkan: tidak tersembunyi lebih dari 7 hari.
    expect(snoozed(21, now.subtract(const Duration(days: 30))), isFalse);
  });

  group('klien', () {
    test('satu GET tanpa header pengenal dan tanpa pengalihan', () async {
      late http.BaseRequest seen;
      final client = UpdateClient(
        connect: () => MockClient.streaming((request, _) async {
          seen = request;
          return http.StreamedResponse(Stream.value([1, 2]), 200);
        }),
      );
      expect(await client.fetch(), [1, 2]);
      expect((seen.method, seen.url.toString()), ('GET', versionUrl));
      expect(seen.headers, isEmpty);
      expect(seen.followRedirects, isFalse);
    });

    for (final (name, response) in <(String, http.StreamedResponse Function())>[
      ('dialihkan', () => http.StreamedResponse(const Stream.empty(), 302)),
      ('404', () => http.StreamedResponse(const Stream.empty(), 404)),
      (
        'lebih dari 16 KB',
        () => http.StreamedResponse(
          Stream.fromIterable([List.filled(maxUpdateBytes, 1), [1]]),
          200,
        ),
      ),
    ]) {
      test('gagal: $name', () async {
        final client = UpdateClient(
          connect: () => MockClient.streaming((_, _) async => response()),
        );
        await expectLater(client.fetch(), throwsA(isA<http.ClientException>()));
      });
    }

    test('gagal: lewat batas waktu', () async {
      final client = UpdateClient(
        timeout: const Duration(milliseconds: 20),
        connect: () => MockClient((_) => Completer<http.Response>().future),
      );
      await expectLater(client.fetch(), throwsA(isA<TimeoutException>()));
    });

    test('bawaannya: 10 detik, tanpa User-Agent', () {
      expect(UpdateClient().timeout, const Duration(seconds: 10));
      final source = File('lib/core/update/update_client.dart').readAsStringSync();
      expect(source, contains('HttpClient()..userAgent = null'));
    });
  });

  group('controller', () {
    var now = DateTime(2026, 12, 15, 12);
    var requests = 0;
    Object? failure;
    var body = _bytes(_json());
    AppVersion? mine = (build: 20, name: '1.9.1');
    final opened = <String>[];

    UpdateController make() => UpdateController(
      fetch: () async {
        requests++;
        if (failure != null) throw failure!;
        return body;
      },
      version: () async => mine,
      openWeb: (url) async {
        opened.add(url);
        return true;
      },
      now: () => now,
    );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      now = DateTime(2026, 12, 15, 12);
      requests = 0;
      failure = null;
      body = _bytes(_json());
      mine = (build: 20, name: '1.9.1');
      opened.clear();
    });

    test('load tidak memakai jaringan', () async {
      await make().load();
      expect(requests, 0);
    });

    test('sekali per 24 jam, dan jawabannya bertahan setelah dibuka ulang', () async {
      final first = make();
      await first.check();
      await first.check();
      expect((requests, first.notice?.build), (1, 21));

      final second = make();
      await second.check();
      expect((requests, second.notice?.build), (1, 21));

      now = now.add(checkEvery);
      await second.check();
      expect(requests, 2);
    });

    test('gagal: diam, tidak diulang hari itu, jawaban lama tetap', () async {
      final c = make();
      await c.check();
      now = now.add(checkEvery);
      failure = const SocketException('putus');
      await c.check();
      await c.check();
      expect((requests, c.notice?.build), (2, 21));
    });

    test('isi buruk tidak disimpan', () async {
      body = utf8.encode('<html>');
      final c = make();
      await c.check();
      expect(c.notice, isNull);
      expect((await SharedPreferences.getInstance()).getString(updateBodyKey), isNull);
    });

    test('tidak ada kartu: build sama atau lebih lama, atau versi tidak diketahui', () async {
      for (final version in [(build: 21, name: '1.10.0'), (build: 30, name: '2.0.0'), null]) {
        SharedPreferences.setMockInitialValues({});
        mine = version;
        final c = make();
        await c.check();
        expect(c.notice, isNull, reason: '$version');
      }
    });

    test('Nanti saja: 7 hari, atau sampai ada yang lebih baru', () async {
      final c = make();
      await c.check();
      await c.snooze();
      expect(c.notice, isNull);
      expect(c.newer?.build, 21);
      expect((await (make()..load()).checkNow()), UpdateAnswer.available);

      final again = make();
      await again.load();
      expect(again.notice, isNull);
      now = now.add(snoozeUpdateFor);
      expect(again.notice?.build, 21);

      now = now.subtract(const Duration(days: 1));
      body = _bytes(_json({'build': 22}));
      await again.checkNow();
      expect(again.notice?.build, 22);
    });

    test('diperiksa manual mengabaikan 24 jam dan menjawab', () async {
      final c = make();
      await c.check();
      expect(await c.checkNow(), UpdateAnswer.available);
      mine = (build: 21, name: '1.10.0');
      expect(await make().checkNow(), UpdateAnswer.upToDate);
      failure = TimeoutException('lama');
      expect(await c.checkNow(), UpdateAnswer.failed);
      expect(requests, 4);
    });

    test('hanya membuka halaman situs', () async {
      final c = make();
      expect(await c.open('https://jahat.example/'), isFalse);
      expect(await c.open(privacyUrl), isTrue);
      expect(opened, [privacyUrl]);
    });
  });
}
