import 'dart:io';

import 'package:expense_tracker/background/background_task.dart';
import 'package:expense_tracker/background/isolate_lock.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

class _FakeWork extends WorkmanagerPlatform {
  final periodic = <Map<String, Object?>>[];
  final cancelled = <String>[];

  @override
  Future<void> initialize(Function callbackDispatcher, {bool isInDebugMode = false}) async {}

  @override
  Future<void> registerPeriodicTask(
    String uniqueName,
    String taskName, {
    Duration? frequency,
    Duration? flexInterval,
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingPeriodicWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
    ForegroundServiceConfig? foregroundServiceConfig,
  }) async => periodic.add({
    'name': uniqueName,
    'frequency': frequency,
    'network': constraints?.networkType,
    'battery': constraints?.requiresBatteryNotLow,
    'policy': existingWorkPolicy,
    'backoff': (backoffPolicy, backoffPolicyDelay),
    'input': inputData,
  });

  @override
  Future<void> cancelByUniqueName(String uniqueName) async => cancelled.add(uniqueName);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('jadwal: tiap jam, butuh jaringan, unik, diperbarui, dengan back-off', () async {
    Workmanager(); // memasang implementasi bawaan lebih dulu
    final work = _FakeWork();
    WorkmanagerPlatform.instance = work;
    const scheduler = WorkmanagerScheduler();
    await scheduler.schedule();
    expect(work.periodic.single, {
      'name': backgroundTask,
      'frequency': const Duration(hours: 1),
      'network': NetworkType.connected,
      'battery': true,
      'policy': ExistingPeriodicWorkPolicy.update,
      'backoff': (BackoffPolicy.exponential, const Duration(minutes: 10)),
      'input': null,
    });
    await scheduler.cancel();
    expect(work.cancelled, [backgroundTask]);
  });

  test('sinkron aplikasi memakai kunci yang sama dengan run latar', () {
    const user = User(
      id: 'u1',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      email: 'saya@example.com',
      createdAt: '2026-01-01T00:00:00Z',
    );
    final db = SupabaseClient('https://uji.example.com', 'anon-uji', accessToken: () async => null);
    addTearDown(db.dispose);
    expect(SyncController.forUser(db, user).lock, same(IsolateLock.sync));
  });

  // Pemasangan di main() dan saat keluar tidak bisa dijalankan tanpa proyek Supabase;
  // bila salah satu hilang, token sekali pakai bisa mencabut sesi.
  test('pemasangan: guard sesi, penanda tampil, dan urutan keluar', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('AppPresence().start();'));
    expect(main, contains('httpClient: SessionGuard(session)'));
    expect(main, contains('localStorage: GuardedSessionStorage(session)'));
    final auth = File('lib/auth/auth_provider.dart').readAsStringSync();
    expect(auth, contains('AuthChangeEvent.signedOut) stopBackgroundWork()'));
    final stop = auth.indexOf('step(stopBackgroundWork)');
    final lock = auth.indexOf('IsolateLock.session.acquire');
    final signOut = auth.indexOf('step(_supabase.auth.signOut)');
    final remove = auth.indexOf('.remove)');
    expect(stop, greaterThan(0));
    expect([lock > stop, signOut > lock, remove > signOut], everyElement(isTrue));
  });
}
