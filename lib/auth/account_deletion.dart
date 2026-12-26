/// Hapus akun. HP hanya dibersihkan bila server diketahui sudah menghapusnya.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException, PostgrestException;

import '../background/background_state.dart';
import '../background/background_task.dart';
import '../background/isolate_lock.dart';
import '../features/guide/guide.dart' show guideDoneKey;
import '../data/bill_watch.dart';
import '../data/budget_watch.dart';
import '../sync/errors.dart';
import '../core/language.dart';

String get accountDeletedMessage =>
    tr('Akun dan data Anda sudah dihapus.', 'Your account and data have been deleted.');
String get accountGoneMessage => tr('Akun ini sudah dihapus. Data di HP ini dibersihkan.',
    'This account was already deleted. Data on this phone has been cleared.');
String get deleteBusyMessage => tr('Sinkron masih berjalan. Coba lagi sebentar.',
    'A sync is still running. Try again in a moment.');
String get deleteUnknownMessage => tr(
    'Penghapusan belum bisa dipastikan. Data di HP ini tidak diubah. '
    'Periksa internet, lalu coba lagi.',
    "Couldn't confirm the deletion. Data on this phone is unchanged. "
    'Check your internet, then try again.');

/// true = akun masih ada, false = sudah tidak ada, null = tidak bisa dipastikan.
/// Hanya jawaban "user_not_found" yang dianggap sudah terhapus.
Future<bool?> accountExists(
  Future<void> Function() getUser, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  try {
    await getUser().timeout(timeout);
    return true;
  } on AuthException catch (e) {
    return e.code == 'user_not_found' ? false : null;
  } catch (e) {
    debugPrint('akun tidak bisa diperiksa: ${e.runtimeType}');
    return null;
  }
}

/// null bila akun terhapus dan [cleanUp] sudah dijalankan; selain itu pesan, dan
/// tidak ada yang dibuang dari HP. Selagi [remove] berjalan, sinkron latar
/// dihentikan dan [lock] dipegang; bila gagal, jadwalnya dipasang lagi.
Future<String?> runAccountDeletion({
  required String userId,
  required Future<void> Function() remove,
  required Future<bool?> Function() exists,
  required Future<void> Function() cleanUp,
  WorkScheduler scheduler = const WorkmanagerScheduler(),
  BackgroundState state = const BackgroundState(),
  IsolateLock lock = IsolateLock.sync,
  Duration lockWait = const Duration(seconds: 30),
  Duration timeout = const Duration(seconds: 30),
}) async {
  var deleted = false;
  Future<void> attempt(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('hapus akun: ${e.runtimeType}');
    }
  }

  await attempt(scheduler.cancel);
  void Function()? release;
  try {
    release = await lock.acquire(wait: lockWait);
    if (release == null) return deleteBusyMessage;
    try {
      await remove().timeout(timeout);
    } catch (e) {
      // Waktu habis atau sambungan putus: server bisa saja sudah menghapus.
      switch (await exists()) {
        case true:
          // Hanya penolakan server yang pasti. Selain itu permintaannya bisa masih
          // berjalan dan berhasil sesudah pemeriksaan ini.
          return e is PostgrestException
              ? tr('Akun belum terhapus. ${describeError(e)}', 'Account not deleted. ${describeError(e)}')
              : deleteUnknownMessage;
        case null:
          return deleteUnknownMessage;
        case false:
          break;
      }
    }
    deleted = true;
    await cleanUp();
    return null;
  } finally {
    if (!deleted) {
      await attempt(() async {
        if (await state.isOn(userId)) await scheduler.schedule();
      });
    }
    release?.call();
  }
}

/// Semua catatan milik akun itu di HP. Pilihan tema milik HP, tidak disentuh.
Future<void> forgetAccountPreferences(
  String userId, {
  BackgroundState state = const BackgroundState(),
  IsolateLock budgetLock = IsolateLock.budget,
}) async {
  // Menunggu penilaian anggaran yang sedang menulis, agar tidak muncul lagi.
  final release = await budgetLock.acquire(wait: const Duration(seconds: 10));
  try {
    await state.forget(userId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(BudgetWatch.alertsKey(userId));
    await prefs.remove(BudgetWatch.baselineKey(userId));
    await prefs.remove(BillWatch.remindedKey(userId));
    await prefs.remove(guideDoneKey(userId));
  } finally {
    release?.call();
  }
}
