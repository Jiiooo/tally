import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../background/app_presence.dart';
import '../../core/category_style.dart';
import '../../core/motion.dart';
import '../../data/budget.dart';
import '../../data/budget_watch.dart';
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
  late final _watch = BudgetWatch(widget.userId);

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
    // Anggaran yang tidak terbaca tidak boleh menggeser titik awal.
    if (!_ledger.loaded || !_ledger.budgetsAvailable) return;
    final transactions = _ledger.transactions;
    final budgets = _ledger.budgets;
    final now = _ledger.now();
    _queue = _queue
        .then(
          (_) => _watch.evaluate(
            transactions: transactions,
            budgets: budgets,
            known: (id) => _ledger.category(id) != null,
            now: now,
            deliver: _announce,
          ),
        )
        .catchError((Object e) {
          // Angkanya tetap terlihat di Ringkasan; cukup lewati pemberitahuannya.
          debugPrint('pemberitahuan anggaran gagal: ${e.runtimeType}');
        });
  }

  Future<bool> _announce(List<BudgetAlert> alerts) async {
    // Tersembunyi: snackbar tidak terlihat. Jangan dicatat sebagai sudah diberitahukan;
    // sync saat kembali, atau run latar, yang memberi tahu.
    if (!mounted || !AppPresence.isVisible(WidgetsBinding.instance.lifecycleState)) return false;
    // Di balik splash juga tidak terlihat: nilai ulang begitu terbuka.
    if (afterReveal(context, () => mounted ? _check() : null)) return false;
    final message = budgetAlertMessage(alerts, (id) => categoryName(_ledger.category(id)));
    // Sesudah frame: aksi pemicunya (mis. ganti kategori) lebih dulu menutup dan
    // menampilkan snackbar-nya sendiri, yang ini mengantre di belakangnya.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      })
      ..ensureVisualUpdate();
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
