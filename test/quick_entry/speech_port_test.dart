import 'dart:convert';

import 'package:expense_tracker/features/quick_entry/quick_services.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:speech_to_text/speech_to_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('isIndonesian', () {
    for (final id in ['id_ID', 'id-ID', 'in_ID', 'in-ID', 'ID_id', 'IN-id', 'id', 'in', 'id_SG']) {
      test('$id cocok', () => expect(isIndonesian(id), isTrue));
    }
    for (final id in ['en_IN', 'hi_IN', 'en_ID', 'jv_ID', 'su-ID', 'ind', 'inh_RU', '_ID', '']) {
      test('"$id" tidak cocok', () => expect(isIndonesian(id), isFalse));
    }
  });

  group('DeviceSpeech', () {
    const channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> calls;
    Object? initializeError;

    setUp(() {
      calls = [];
      initializeError = null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'initialize' && initializeError != null) throw initializeError!;
        return switch (call.method) {
          'initialize' || 'listen' || 'has_permission' => true,
          _ => null,
        };
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<void> fromPlatform(String method, String argument) => messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, argument)),
      (_) {},
    );

    DeviceSpeech device([String systemLocale = 'en-US']) =>
        DeviceSpeech(stt: SpeechToText.withMethodChannel(), systemLocale: () => systemLocale);

    Future<Map<Object?, Object?>> listenArguments(String systemLocale) async {
      final speech = device(systemLocale);
      await speech.prepare(onError: (_, _) {}, onStopped: () {});
      await speech.listen(onResult: (_, _) {});
      await speech.cancel();
      return calls.singleWhere((c) => c.method == 'listen').arguments as Map<Object?, Object?>;
    }

    test('siap tanpa memeriksa daftar locale', () async {
      expect(await device().prepare(onError: (_, _) {}, onStopped: () {}), isNull);
      expect(calls.map((c) => c.method), isNot(contains('locales')));
    });

    test('mendengarkan id_ID hanya di perangkat', () async {
      final arguments = await listenArguments('en-US');
      expect((arguments['localeId'], arguments['onDevice']), ('id_ID', true));
    });

    for (final system in ['id-ID', 'in-ID']) {
      test('bahasa sistem $system: tag beda huruf agar intent offline dibuat ulang', () async {
        final arguments = await listenArguments(system);
        expect((arguments['localeId'], arguments['onDevice']), ('id_id', true));
      });
    }

    test('sesi kedua: kesalahan dan status sampai ke layar yang baru', () async {
      final speech = device();
      final errors = <String>[];
      var stopped = 0;
      await speech.prepare(onError: (c, _) => errors.add('lama $c'), onStopped: () {});
      await speech.prepare(onError: (c, _) => errors.add('baru $c'), onStopped: () => stopped++);
      await speech.listen(onResult: (_, _) {});
      await fromPlatform('notifyStatus', 'listening');
      expect(stopped, 0);
      await fromPlatform('notifyStatus', 'notListening');
      await fromPlatform('notifyStatus', 'doneNoResult');
      await fromPlatform(
        'notifyError',
        jsonEncode({'errorMsg': 'error_client', 'permanent': true}),
      );
      expect(errors, ['baru error_client']);
      expect(stopped, 2, reason: 'notListening lalu done');
      await speech.cancel();
    });

    test('initialize melempar: tidak tersedia, bukan menggantung', () async {
      initializeError = PlatformException(code: 'recognizerNotAvailable');
      expect(await device().prepare(onError: (_, _) {}, onStopped: () {}), SpeechIssue.unavailable);
    });
  });
}
