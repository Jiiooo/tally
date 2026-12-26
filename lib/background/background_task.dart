import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

import '../auth/session_guard.dart';
import '../auth/session_store.dart';
import '../core/env.dart';
import '../data/ledger_repository.dart';
import '../data/transaction_repository.dart';
import '../gmail/gmail_client.dart';
import 'background_run.dart';
import 'notifier.dart';

/// Nama unik WorkManager, sekaligus nama tugasnya.
const backgroundTask = 'tally.sync';

/// Pintu masuk isolate latar; R8 dan tree shaking tidak boleh membuangnya.
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      DartPluginRegistrant.ensureInitialized();
      if (!Env.isConfigured) return true;
      await initializeDateFormatting('id_ID');
      await initializeDateFormatting('en');
      // Batas keras, jauh di bawah 10 menit WorkManager.
      return await _runOnce(force: kDebugMode && input?['force'] == true)
          .timeout(const Duration(minutes: 6));
    } catch (e) {
      debugPrint('sync latar gagal: ${e.runtimeType}');
      return false;
    }
  });
}

Future<bool> _runOnce({required bool force}) async {
  final store = SessionStore(supabaseSessionKey(Env.supabaseUrl));
  final guard = SessionGuard(store);
  try {
    return await BackgroundRun(
      store: store,
      refresher: guard,
      supabaseUrl: Env.supabaseUrl,
      anonKey: Env.supabaseAnonKey,
      connect: GmailClient.connectInBackground,
      notifier: const PlatformNotifier(),
      // Tanpa GoTrueClient: tidak ada auto-refresh, tidak ada yang bisa keluar
      // akun atau menghapus sesi. Hanya access token yang dipakai.
      open: (session) {
        final db = SupabaseClient(
          Env.supabaseUrl,
          Env.supabaseAnonKey,
          accessToken: () async => session.accessToken,
        );
        return (
          sync: TransactionRepository(db, session.user.id),
          ledger: SupabaseLedgerRepository(db, session.user.id),
          close: db.dispose,
        );
      },
    ).run(force: force);
  } finally {
    guard.close();
  }
}

/// Jadwal pekerjaan latar. Diganti palsu di tes.
abstract class WorkScheduler {
  /// Aman dipanggil berulang: jadwal yang sudah ada diperbarui, tidak diulang.
  Future<void> schedule();
  Future<void> cancel();

  /// Hanya debug.
  Future<void> runNow();
}

class WorkmanagerScheduler implements WorkScheduler {
  const WorkmanagerScheduler();

  static final _constraints = Constraints(
    networkType: NetworkType.connected,
    requiresBatteryNotLow: true,
  );

  @override
  Future<void> schedule() async {
    // Menyimpan ulang alamat callback: berubah setelah aplikasi diperbarui.
    await Workmanager().initialize(backgroundDispatcher);
    await Workmanager().registerPeriodicTask(
      backgroundTask,
      backgroundTask,
      frequency: const Duration(hours: 1),
      // Saat baru dinyalakan aplikasi masih tampil; beri waktu untuk ditutup.
      initialDelay: const Duration(minutes: 1),
      constraints: _constraints,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 10),
    );
  }

  @override
  Future<void> cancel() => Workmanager().cancelByUniqueName(backgroundTask);

  @override
  Future<void> runNow() async {
    if (!kDebugMode) return;
    await Workmanager().initialize(backgroundDispatcher);
    await Workmanager().registerOneOffTask(
      '$backgroundTask.debug',
      backgroundTask,
      inputData: {'force': true},
      existingWorkPolicy: ExistingWorkPolicy.replace,
    );
  }
}
