import 'dart:async';

import 'package:expense_tracker/auth/account_deletion.dart';
import 'package:expense_tracker/background/background_state.dart';
import 'package:expense_tracker/background/isolate_lock.dart';
import 'package:expense_tracker/core/theme_controller.dart';
import 'package:expense_tracker/data/budget_watch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/fake_background.dart';

void main() {
  const state = BackgroundState();
  late FakeScheduler scheduler;
  late IsolateLock lock;
  var locks = 0;
  var cleaned = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    scheduler = FakeScheduler();
    lock = IsolateLock('uji.hapus.${locks++}', retry: const Duration(milliseconds: 5));
    cleaned = 0;
    await state.bind('u1');
    await state.setEnabled(true);
  });

  Future<String?> delete({
    Future<void> Function()? remove,
    bool? exists,
    Duration timeout = const Duration(seconds: 1),
  }) => runAccountDeletion(
    userId: 'u1',
    remove: remove ?? () async {},
    exists: () async => exists,
    cleanUp: () async => cleaned++,
    scheduler: scheduler,
    lock: lock,
    lockWait: const Duration(milliseconds: 20),
    timeout: timeout,
  );

  test('sukses: sinkron latar berhenti, kunci dipegang selama RPC, lalu dibersihkan', () async {
    final message = await delete(
      remove: () async {
        expect(scheduler.calls, ['cancel']);
        expect(await lock.isHeld(), isTrue);
      },
    );
    expect((message, cleaned, scheduler.calls.join()), (null, 1, 'cancel'));
    expect(await lock.isHeld(), isFalse);
  });

  test('server menolak: tidak ada yang dibuang, jadwal dipasang lagi', () async {
    final message = await delete(
      remove: () async => throw const PostgrestException(message: 'ditolak'),
      exists: true,
    );
    expect(message, startsWith('Akun belum terhapus.'));
    expect((cleaned, scheduler.calls.join(' ')), (0, 'cancel schedule'));
    expect(await state.isOn('u1'), isTrue);
    expect(await lock.isHeld(), isFalse);
  });

  test('offline: tidak bisa dipastikan, tidak mengaku berhasil', () async {
    final message = await delete(remove: () async => throw TimeoutException('x'));
    expect((message, cleaned), (deleteUnknownMessage, 0));
    expect(scheduler.calls, ['cancel', 'schedule']);
  });

  test('waktu habis selagi akun masih ada: belum pasti, bukan "belum terhapus"', () async {
    final message = await delete(
      remove: () => Completer<void>().future,
      exists: true,
      timeout: const Duration(milliseconds: 20),
    );
    expect((message, cleaned), (deleteUnknownMessage, 0));
  });

  test('waktu habis tetapi akun ternyata sudah tidak ada: berhasil', () async {
    final message = await delete(
      remove: () => Completer<void>().future,
      exists: false,
      timeout: const Duration(milliseconds: 20),
    );
    expect((message, cleaned), (null, 1));
  });

  test('sinkron masih jalan: RPC tidak dipanggil', () async {
    final release = await lock.acquire();
    addTearDown(release!);
    var called = false;
    final message = await delete(remove: () async => called = true);
    expect((message, called, cleaned), (deleteBusyMessage, false, 0));
    expect(scheduler.calls, ['cancel', 'schedule']);
  });

  test('sinkron latar mati: tidak ikut dinyalakan saat gagal', () async {
    await state.setEnabled(false);
    await delete(remove: () async => throw StateError('x'), exists: true);
    expect(scheduler.calls, ['cancel']);
  });

  test('akun dianggap hilang hanya bila server menyebut user_not_found', () async {
    Future<bool?> ask(Object? error) => accountExists(() async {
      if (error != null) throw error;
    });
    expect(await ask(null), isTrue);
    expect(await ask(AuthApiException('x', statusCode: '403', code: 'user_not_found')), isFalse);
    expect(await ask(AuthApiException('x', statusCode: '403', code: 'session_not_found')), isNull);
    expect(await ask(AuthRetryableFetchException()), isNull);
    expect(await ask(TimeoutException('x')), isNull);
  });

  test('semua catatan akun dibuang; tema HP dan akun lain tetap', () async {
    await state.offerDone('u1');
    await state.offerDone('u2');
    final theme = await ThemeController.load();
    await theme.setMode(ThemeMode.light);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(BudgetWatch.alertsKey('u1'), ['a']);
    await prefs.setString(BudgetWatch.baselineKey('u1'), '{}');

    await forgetAccountPreferences('u1', state: state);

    await prefs.reload();
    final left = prefs.getKeys();
    expect(left.where((k) => k.contains('u1') || k == 'bg_owner' || k == 'bg_enabled'), isEmpty);
    expect(left, contains('bg_offer_done_u2'));
    expect((await ThemeController.load()).mode, ThemeMode.light);
  });
}
