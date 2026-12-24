import 'package:shared_preferences/shared_preferences.dart';

import '../background/isolate_lock.dart';
import 'bills.dart';
import 'models.dart';

/// Pengingat tagihan dari sinkron latar: satu kali per tagihan dan jatuh tempo.
///
/// Catatannya hanya berisi id baris dan tanggal, tanpa nama atau nominal. Kuncinya
/// sama dengan [BudgetWatch], agar penghapusan akun tidak disusul tulisan lama.
class BillWatch {
  const BillWatch(this.userId, {this.lock = IsolateLock.budget});

  final String userId;
  final IsolateLock lock;

  static String remindedKey(String userId) => 'bill_reminders_$userId';

  /// [transactions] sudah lewat `applyTopUps`; [now] jam dinding WIB.
  /// [deliver] dipanggil hanya pukul 08.00 sampai sebelum 21.00 dan hanya bila
  /// ada yang belum diingatkan; false berarti belum tersampaikan, jadi dicoba
  /// lagi pada run berikutnya.
  Future<void> evaluate({
    required List<Bill> bills,
    required List<Txn> transactions,
    required DateTime now,
    required Future<bool> Function(List<BillView> due) deliver,
  }) async {
    if (now.hour < 8 || now.hour >= 21) return;
    final soon = billsToRemind(billViews(bills, transactions, now));
    if (soon.isEmpty) return;

    final release = await lock.acquire(wait: const Duration(seconds: 10));
    if (release == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final today = _date(billDay(now));
      // Yang jatuh temponya sudah lewat dibuang.
      final sent = {
        for (final k in prefs.getStringList(remindedKey(userId)) ?? const <String>[])
          if (k.split('|').last.compareTo(today) >= 0) k,
      };
      String key(BillView v) => '${v.bill.id}|${_date(v.due!)}';
      final fresh = [
        for (final v in soon)
          if (!sent.contains(key(v))) v,
      ];
      if (fresh.isEmpty || !await deliver(fresh)) return;
      await prefs.setStringList(remindedKey(userId), [...sent, ...fresh.map(key)]);
    } finally {
      release();
    }
  }

  /// yyyy-mm-dd: urutan teks sama dengan urutan tanggal.
  static String _date(DateTime d) => d.toIso8601String().substring(0, 10);
}
