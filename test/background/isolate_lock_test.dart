import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:expense_tracker/background/app_presence.dart';
import 'package:expense_tracker/background/isolate_lock.dart';
import 'package:flutter_test/flutter_test.dart';

/// Isolate lain mengambil kunci, melapor, lalu menunggu perintah lepas.
Future<void> _holder((String, SendPort) args) async {
  final (name, out) = args;
  final release = await IsolateLock(name).acquire();
  final command = ReceivePort();
  out.send((release != null, command.sendPort));
  await command.first;
  release?.call();
  out.send('lepas');
}

void main() {
  const quick = Duration(milliseconds: 200);

  test('satu pemegang: yang kedua ditolak sampai dilepas', () async {
    const lock = IsolateLock('uji.eksklusif', probe: quick);
    final first = await lock.acquire();
    expect(first, isNotNull);
    expect(await lock.isHeld(), isTrue);
    expect(await lock.acquire(), isNull);
    first!();
    expect(await lock.isHeld(), isFalse);
    final second = await lock.acquire();
    expect(second, isNotNull);
    second!();
  });

  test('menunggu sampai pemegang selesai', () async {
    const lock = IsolateLock('uji.tunggu', probe: quick, retry: Duration(milliseconds: 10));
    final first = await lock.acquire();
    var got = false;
    final waiting = lock.acquire(wait: const Duration(seconds: 5)).then((release) {
      got = release != null;
      return release;
    });
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(got, isFalse);
    first!();
    (await waiting)!();
    expect(got, isTrue);
  });

  test('pemegang yang mati tanpa melepas diambil alih', () async {
    // Port tertutup = isolate yang sudah hilang: nama masih ada, tidak menjawab.
    final dead = ReceivePort();
    IsolateNameServer.registerPortWithName(dead.sendPort, 'uji.mati');
    dead.close();
    const lock = IsolateLock('uji.mati', probe: quick);
    final release = await lock.acquire();
    expect(release, isNotNull);
    release!();
  });

  test('dipegang isolate lain benar-benar berlaku', () async {
    final inbox = ReceivePort();
    final messages = StreamIterator<Object?>(inbox);
    await Isolate.spawn(_holder, ('uji.isolate', inbox.sendPort));
    await messages.moveNext();
    final (held, command) = messages.current! as (bool, SendPort);
    expect(held, isTrue);
    const lock = IsolateLock('uji.isolate', probe: Duration(seconds: 2));
    expect(await lock.acquire(), isNull);
    command.send(null);
    await messages.moveNext();
    final release = await lock.acquire();
    expect(release, isNotNull);
    release!();
    inbox.close();
  });

  testWidgets('kehadiran aplikasi: dipegang saat tampil, dilepas saat ke belakang', (tester) async {
    const lock = IsolateLock('uji.tampil');
    final presence = AppPresence(lock: lock);
    Future<bool> held() async {
      await presence.settled;
      return IsolateNameServer.lookupPortByName('uji.tampil') != null;
    }

    presence.start();
    expect(await held(), isTrue);
    for (final (state, visible) in [
      (AppLifecycleState.inactive, true),
      (AppLifecycleState.hidden, false),
      (AppLifecycleState.paused, false),
      (AppLifecycleState.hidden, false),
      (AppLifecycleState.inactive, true),
      (AppLifecycleState.resumed, true),
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      expect(await held(), visible, reason: '$state');
    }
    presence.stop();
    expect(await held(), isFalse);
  });
}
