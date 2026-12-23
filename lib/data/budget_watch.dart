import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../background/isolate_lock.dart';
import 'budget.dart';
import 'dashboard_stats.dart';
import 'models.dart';

/// "Ambang anggaran yang baru dilewati", dipakai aplikasi dan sinkron latar.
///
/// Titik awalnya (pemakaian yang terakhir dinilai) disimpan di HP, bukan di
/// memori: bila aplikasi mati sesudah sinkron menyimpan transaksi tetapi sebelum
/// dimuat ulang, ambangnya tetap diberitahukan pada penilaian berikutnya. Catatan
/// "sudah diberitahukan" sama untuk keduanya, jadi tidak pernah dua kali.
class BudgetWatch {
  const BudgetWatch(this.userId, {this.lock = IsolateLock.budget});

  final String userId;
  final IsolateLock lock;

  static String alertsKey(String userId) => 'budget_alerts_$userId';
  static String baselineKey(String userId) => 'budget_baseline_$userId';

  /// [transactions] sudah lewat `applyTopUps`; [now] jam dinding WIB.
  /// [deliver] dipanggil hanya bila ada ambang baru; false berarti belum
  /// tersampaikan, sehingga titik awal tidak digeser.
  Future<void> evaluate({
    required List<Txn> transactions,
    required Map<String, double> budgets,
    required bool Function(String categoryId) known,
    required DateTime now,
    required Future<bool> Function(List<BudgetAlert> alerts) deliver,
  }) async {
    final month = DateTime(now.year, now.month);
    final categories = MonthStats.of(transactions, month, today: now).categories;
    final spent = spentCents(categories);

    final release = await lock.acquire(wait: const Duration(seconds: 10));
    if (release == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final baseline = _read(prefs.getString(baselineKey(userId)));
      final monthKey = budgetMonthKey(month);
      if (baseline != null) {
        final shown = {...?prefs.getStringList(alertsKey(userId))};
        final crossed = newlyCrossed(
          // Bulan baru mulai dari nol.
          before: baseline.month == monthKey ? baseline.spent : const {},
          after: [
            for (final s in budgetStatuses(budgets, categories))
              if (known(s.categoryId)) s,
          ],
          month: month,
          shown: shown,
        );
        if (crossed.alerts.isNotEmpty) {
          if (!await deliver(crossed.alerts)) return;
          // Catatan bulan lalu dibuang.
          await prefs.setStringList(alertsKey(userId), [
            ...shown.where((k) => k.startsWith('$monthKey|')),
            ...crossed.keys,
          ]);
        }
      }
      await prefs.setString(baselineKey(userId), jsonEncode({'month': monthKey, 'spent': spent}));
    } finally {
      release();
    }
  }

  static ({String month, Map<String, int> spent})? _read(String? json) {
    if (json == null) return null;
    try {
      final map = jsonDecode(json) as Map<String, dynamic>;
      return (
        month: map['month'] as String,
        spent: (map['spent'] as Map<String, dynamic>).map((k, v) => MapEntry(k, v as int)),
      );
    } catch (_) {
      return null;
    }
  }
}
