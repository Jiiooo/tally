import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/category_style.dart';
import '../../data/budget.dart';
import '../../data/dashboard_stats.dart';
import '../../data/ledger_controller.dart';

/// Snackbar singkat saat simpan, catat cepat, ganti kategori, atau sinkron
/// mendorong sebuah kategori melewati 80% atau 100% anggarannya. Sekali per
/// kategori, ambang, dan bulan; dicatat di perangkat per akun.
class BudgetAlerts extends StatefulWidget {
  const BudgetAlerts({super.key, required this.userId, required this.child});

  final String userId;
  final Widget child;

  @override
  State<BudgetAlerts> createState() => _BudgetAlertsState();
}

class _BudgetAlertsState extends State<BudgetAlerts> {
  late final LedgerController _ledger;

  /// Pemakaian per kategori (sen) pada data sebelumnya; null sebelum muat pertama.
  Map<String, int>? _before;
  DateTime? _month;

  /// Berurutan, agar dua perubahan cepat tidak saling menimpa catatan.
  Future<void> _queue = Future.value();

  @override
  void initState() {
    super.initState();
    _ledger = context.read<LedgerController>()..addListener(_check);
    _check();
  }

  @override
  void dispose() {
    _ledger.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (!_ledger.loaded) return;
    final now = _ledger.now();
    final month = DateTime(now.year, now.month);
    final categories = MonthStats.of(_ledger.transactions, month, today: now).categories;
    // Bulan berganti saat aplikasi terbuka: bulan baru mulai dari nol.
    final before = _before == null || _month == month ? _before : const <String, int>{};
    _before = spentCents(categories);
    _month = month;
    if (before == null || _ledger.budgets.isEmpty) return;
    final statuses = [
      for (final s in budgetStatuses(_ledger.budgets, categories))
        if (_ledger.category(s.categoryId) != null) s,
    ];
    _queue = _queue.then((_) => _announce(before, statuses, month)).catchError((Object e) {
      // Angkanya tetap terlihat di Ringkasan; cukup lewati pemberitahuannya.
      debugPrint('pemberitahuan anggaran gagal: ${e.runtimeType}');
    });
  }

  Future<void> _announce(
    Map<String, int> before,
    List<BudgetStatus> statuses,
    DateTime month,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'budget_alerts_${widget.userId}';
    final shown = {...?prefs.getStringList(key)};
    final crossed = newlyCrossed(before: before, after: statuses, month: month, shown: shown);
    if (crossed.alerts.isEmpty || !mounted) return;
    final message = budgetAlertMessage(crossed.alerts, (id) => categoryName(_ledger.category(id)));
    // Sesudah frame: aksi pemicunya (mis. ganti kategori) lebih dulu menutup dan
    // menampilkan snackbar-nya sendiri, yang ini mengantre di belakangnya.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      })
      ..ensureVisualUpdate();
    // Catatan bulan lalu dibuang.
    final prefix = '${budgetMonthKey(month)}|';
    await prefs.setStringList(key, [...shown.where((k) => k.startsWith(prefix)), ...crossed.keys]);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
