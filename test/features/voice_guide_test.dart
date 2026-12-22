import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/features/quick_entry/quick_services.dart';
import 'package:expense_tracker/features/quick_entry/voice_flow.dart';
import 'package:expense_tracker/features/quick_entry/voice_guide.dart';
import 'package:expense_tracker/quick_entry/quick_text_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'quick_entry_test.dart' show FakeSpeech;

const _title = 'Unduh paket suara Indonesia dulu';
const _open = 'Buka pengaturan suara';
const _link = 'Suara tidak dikenali? Lihat panduan';
const _stillMissing = 'Paketnya belum terpasang. Unduhan mungkin masih berjalan.';
const _privacy = 'Tally meminta HP mengenali suara secara offline dan tidak menyimpan rekamannya.';
const _missing = 'error_language_unavailable';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late List<String> calls;
  late Future<Object?> Function() reply;

  setUp(() {
    calls = [];
    reply = () async => 'voice_input';
    messenger.setMockMethodCallHandler(voiceSettingsChannel, (call) {
      calls.add(call.method);
      return reply();
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(voiceSettingsChannel, null);
    QuickServices.override = null;
  });

  /// Membuka layar suara di atas layar kosong; hasil pop masuk ke daftar.
  Future<List<QuickDraft?>> open(
    WidgetTester tester,
    FakeSpeech speech, {
    ThemeData? theme,
    Size size = const Size(360, 820),
    double textScale = 1,
    Locale phone = const Locale('id', 'ID'),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    tester.platformDispatcher.localeTestValue = phone;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    QuickServices.override = QuickServices(speech: speech);
    final popped = <QuickDraft?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => popped.add(
                await Navigator.of(context)
                    .push(MaterialPageRoute<QuickDraft>(builder: (_) => const VoiceScreen())),
              ),
              child: const Text('buka'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('buka'));
    await settle(tester);
    return popped;
  }

  Future<void> leave(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  Future<void> comeBack(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.text(_open));
    await settle(tester);
  }

  group('nama menu menurut bahasa HP', () {
    for (final language in ['id', 'in']) {
      test('$language: Indonesia', () {
        final names = voiceMenuNames(language);
        expect(names.assistantPage, 'Aplikasi asisten digital');
        expect(names.voiceInput, 'Masukan suara');
        expect(names.recognizer, 'Pengenalan dan Sintesis Ucapan');
        expect(names.addLanguage, 'Tambahkan bahasa');
        expect(names.download, 'Download');
      });
    }
    for (final language in ['en', 'fr', 'ms']) {
      test('$language: Inggris', () {
        final names = voiceMenuNames(language);
        expect(names.assistantPage, 'Digital assistant app');
        expect(names.voiceInput, 'Voice input');
        expect(names.recognizer, 'Speech Recognition and Synthesis');
        expect(names.addLanguage, 'Add a language');
        expect(names.download, 'Download');
      });
    }

    for (final (phone, voiceInput, other) in [
      (const Locale('in', 'ID'), 'Masukan suara', 'Voice input'),
      (const Locale('en', 'US'), 'Voice input', 'Masukan suara'),
      (const Locale('ja', 'JP'), 'Voice input', 'Masukan suara'),
    ]) {
      testWidgets('layar memakai bahasa HP ${phone.languageCode}', (tester) async {
        await open(tester, FakeSpeech(errorCode: _missing), phone: phone);
        expect(find.textContaining('“$voiceInput”'), findsOneWidget);
        expect(find.textContaining(other), findsNothing);
        expect(find.textContaining('“Bahasa Indonesia (Indonesia)”'), findsOneWidget);
      });
    }
  });

  group('kapan panduan tampil', () {
    for (final code in [
      'error_language_unavailable',
      'error_language_not_supported',
      'error_server',
      'error_network',
      'error_network_timeout',
    ]) {
      testWidgets('$code: panduan, kode, coba lagi, isi manual', (tester) async {
        final speech = FakeSpeech(errorCode: code);
        await open(tester, speech);
        expect(find.text(_title), findsOneWidget);
        expect(
          find.textContaining('Sekitar 37 MB, cukup sekali. Pakai Wi\u2060-\u2060Fi.'),
          findsOneWidget,
        );
        expect(find.text(_open), findsOneWidget);
        expect(find.text('Coba lagi'), findsOneWidget);
        expect(find.text('Isi manual'), findsOneWidget);
        expect(find.text('Kode: $code'), findsOneWidget);
        expect(find.text(_privacy), findsOneWidget);
        expect(find.text(_stillMissing), findsNothing);
        expect(find.text(_link), findsNothing);
        expect(speech.cancelled, isTrue, reason: 'sesi plugin ditutup');
        expect(calls, isEmpty, reason: 'pengaturan hanya dibuka lewat tombol');
      });
    }

    testWidgets('prepare melaporkan tanpa paket offline: panduan tanpa kode', (tester) async {
      await open(tester, FakeSpeech(issue: SpeechIssue.noOffline));
      expect(find.text(_title), findsOneWidget);
      expect(find.textContaining('Kode:'), findsNothing);
    });

    for (final (name, speech) in <(String, FakeSpeech Function())>[
      ('izin ditolak', () => FakeSpeech(issue: SpeechIssue.noPermission)),
      ('tidak tersedia', () => FakeSpeech(issue: SpeechIssue.unavailable)),
      ('listen melempar', () => FakeSpeech(listenThrows: true)),
    ]) {
      testWidgets('$name: pesan sendiri, panduan hanya lewat tautan', (tester) async {
        await open(tester, speech());
        expect(find.text(_title), findsNothing);
        await tester.ensureVisible(find.text(_link));
        await tester.tap(find.text(_link));
        await settle(tester);
        expect(find.text(_title), findsOneWidget);
        expect(find.text(_stillMissing), findsNothing);
      });
    }

    testWidgets('tautan dari kesalahan tak jelas membawa kodenya; Coba lagi mendengarkan', (
      tester,
    ) async {
      final speech = FakeSpeech(errorCode: 'error_client');
      await open(tester, speech);
      await tester.tap(find.text(_link));
      await settle(tester);
      expect(find.text('Kode: error_client'), findsOneWidget);
      speech.errorCode = null;
      await tester.tap(find.text('Coba lagi'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Mendengarkan…'), findsOneWidget);
      expect(speech.listens, 2);
    });

    testWidgets('ucapan terbaca tanpa nominal: tanpa tautan panduan', (tester) async {
      await open(tester, FakeSpeech(words: 'beli kopi pakai gopay'));
      expect(find.textContaining('Nominal tidak terdengar'), findsOneWidget);
      expect(find.text(_link), findsNothing);
    });

    testWidgets('Isi manual dari panduan', (tester) async {
      final popped = await open(tester, FakeSpeech(errorCode: _missing));
      await tester.tap(find.text('Isi manual'));
      await tester.pumpAndSettle();
      expect(popped.single, isNotNull);
      expect(popped.single!.amount, isNull);
    });
  });

  group('tombol pengaturan', () {
    const voicePage =
        'Di halaman “Aplikasi asisten digital”, ketuk roda gigi di kanan “Masukan suara”.';
    const generalPage = 'Di Pengaturan, cari “Masukan suara”, lalu ketuk roda gigi di kanannya.';
    const noPage = 'Buka Pengaturan HP, cari “Masukan suara”, lalu ketuk roda gigi di kanannya.';
    const cannotOpen = 'Pengaturan tidak bisa dibuka dari Tally.';

    for (final (name, answer, step) in <(String, Future<Object?> Function(), String)>[
      ('halaman suara', () async => 'voice_input', voicePage),
      ('Pengaturan umum', () async => 'settings', generalPage),
      ('tidak ada yang terbuka', () async => 'none', noPage),
      ('kanal melempar', () async => throw PlatformException(code: 'x'), noPage),
      ('kanal tidak ada', () async => throw MissingPluginException(), noPage),
    ]) {
      testWidgets('$name: kanal dipanggil, langkah 1 menyesuaikan', (tester) async {
        reply = answer;
        await open(tester, FakeSpeech(errorCode: _missing));
        expect(find.text(voicePage), findsOneWidget, reason: 'sebelum tombol ditekan');
        await openSettings(tester);
        expect(calls, ['open']);
        expect(find.text(step), findsOneWidget);
        expect(find.text(cannotOpen), step == noPage ? findsOneWidget : findsNothing);
        expect(find.text(_title), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('kembali dari pengaturan', () {
    testWidgets('mendengarkan lagi tepat sekali; paket masih belum ada: catatan', (tester) async {
      final speech = FakeSpeech(errorCode: _missing);
      await open(tester, speech);
      await openSettings(tester);
      await leave(tester);
      await comeBack(tester);
      expect(speech.listens, 2);
      expect(find.text(_title), findsOneWidget);
      expect(find.text(_stillMissing), findsOneWidget);
      expect(find.text('Coba lagi'), findsOneWidget);

      await leave(tester);
      await comeBack(tester);
      expect(speech.listens, 2, reason: 'tidak berulang tanpa tombol');
    });

    testWidgets('paket sudah terpasang: langsung mendengarkan', (tester) async {
      final speech = FakeSpeech(errorCode: _missing);
      await open(tester, speech);
      await openSettings(tester);
      await leave(tester);
      speech.errorCode = null;
      await comeBack(tester);
      expect(speech.listens, 2);
      expect(find.text('Mendengarkan…'), findsOneWidget);
    });

    testWidgets('setelah gagal karena sebab lain, catatan paket hilang', (tester) async {
      final speech = FakeSpeech(errorCode: _missing);
      await open(tester, speech);
      await openSettings(tester);
      await leave(tester);
      speech.errorCode = 'error_no_match';
      await comeBack(tester);
      await tester.tap(find.text(_link));
      await settle(tester);
      expect(find.text(_stillMissing), findsNothing);
    });

    testWidgets('kembali tanpa menekan tombol: mikrofon tidak menyala', (tester) async {
      final speech = FakeSpeech(errorCode: _missing);
      await open(tester, speech);
      await leave(tester);
      await comeBack(tester);
      expect(speech.listens, 1);
    });

    testWidgets('hanya inactive (bayangan notifikasi): mikrofon tidak menyala', (tester) async {
      final speech = FakeSpeech(errorCode: _missing);
      await open(tester, speech);
      await openSettings(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(speech.listens, 1);

      // Aktif lagi tanpa tertutup membatalkan: kembali yang lain tidak menyalakan.
      await leave(tester);
      await comeBack(tester);
      expect(speech.listens, 1);
    });

    testWidgets('balasan kanal datang setelah Tally tertutup: tetap mendengarkan lagi', (
      tester,
    ) async {
      final answer = Completer<Object?>();
      reply = () => answer.future;
      final speech = FakeSpeech(errorCode: _missing);
      await open(tester, speech);
      await openSettings(tester);
      await leave(tester);
      answer.complete('voice_input');
      await comeBack(tester);
      expect(speech.listens, 2);
    });

    testWidgets('tidak ada halaman yang terbuka: mikrofon tidak menyala', (tester) async {
      reply = () async => 'none';
      final speech = FakeSpeech(errorCode: _missing);
      await open(tester, speech);
      await openSettings(tester);
      await leave(tester);
      await comeBack(tester);
      expect(speech.listens, 1);
    });

    testWidgets('Coba lagi manual membatalkan penyalaan otomatis', (tester) async {
      final speech = FakeSpeech(errorCode: _missing);
      await open(tester, speech);
      await openSettings(tester);
      await tester.tap(find.text('Coba lagi'));
      await settle(tester);
      expect(speech.listens, 2);
      await leave(tester);
      await comeBack(tester);
      expect(speech.listens, 2);
    });

    testWidgets('layar ditutup sebelum kembali: tidak ada yang menyala', (tester) async {
      final speech = FakeSpeech(errorCode: _missing);
      await open(tester, speech);
      await openSettings(tester);
      await leave(tester);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await comeBack(tester);
      await tester.pumpAndSettle();
      expect(speech.listens, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('tata letak', () {
    for (final (name, theme) in [('gelap', AppTheme.dark()), ('terang', AppTheme.light())]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('360x820 $name teks ${scale}x: tidak meluap, bisa digulir, target 48dp', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          final speech = FakeSpeech(errorCode: _missing);
          await open(tester, speech, theme: theme, textScale: scale);
          await openSettings(tester);
          await leave(tester);
          await comeBack(tester);
          expect(tester.takeException(), isNull);
          for (final button in [_open, 'Coba lagi', 'Isi manual']) {
            expect(find.text(button).hitTestable(), findsOneWidget, reason: button);
          }
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await tester.ensureVisible(find.text(_privacy));
          await tester.pumpAndSettle();
          expect(find.text(_privacy).hitTestable(), findsOneWidget);
          semantics.dispose();
        });

        testWidgets('360x820 $name teks ${scale}x: pesan biasa dengan tautan tidak meluap', (
          tester,
        ) async {
          await open(
            tester,
            FakeSpeech(errorCode: 'error_audio_error'),
            theme: theme,
            textScale: scale,
          );
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(find.text(_link));
          expect(find.text(_link).hitTestable(), findsOneWidget);
          expect(tester.getSize(find.byType(TextButton).last).height, greaterThanOrEqualTo(48));
        });
      }
    }

    testWidgets('layar pendek 360x640 teks 1.3x: pesan biasa masih bisa digulir', (tester) async {
      await open(
        tester,
        FakeSpeech(errorCode: 'error_audio_error'),
        size: const Size(360, 640),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
      for (final label in [_link, 'Isi manual']) {
        await tester.ensureVisible(find.text(label));
        await settle(tester);
        expect(find.text(label).hitTestable(), findsOneWidget, reason: label);
      }
    });

    testWidgets('TalkBack: judul, langkah berurutan, lalu tombol; gambar dilewati', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, FakeSpeech(errorCode: _missing), size: const Size(360, 2000));
      final labels = <String>[
        for (final node in tester.semantics.simulatedAccessibilityTraversal())
          if (node.label.isNotEmpty) node.label,
      ];
      int at(String text) => labels.indexWhere((label) => label.contains(text));
      final order = [
        at(_title),
        at('Langkah 1.'),
        at('Langkah 2.'),
        at('Langkah 3.'),
        at('Langkah 4.'),
        at(_open),
        at('Coba lagi'),
        at('Isi manual'),
      ];
      expect(order, everyElement(isNonNegative), reason: '$labels');
      expect(order, orderedEquals([...order]..sort()), reason: '$labels');
      expect(at('Pengenalan dan Sintesis Ucapan'), -1, reason: 'gambar tidak dibacakan');
      expect(at('37 MB, cukup'), isNonNegative);
      expect(labels, isNot(contains('37 MB')));
      expect(
        tester.getSemantics(find.text(_open)).getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
      semantics.dispose();
    });
  });
}

/// Cukup untuk transisi rute, detak gambar, dan gulir; denyut mikrofon tidak pernah
/// selesai, jadi `pumpAndSettle` tidak bisa dipakai.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pump(const Duration(milliseconds: 800));
}
