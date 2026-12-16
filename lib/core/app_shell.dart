import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/ledger_controller.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/review/review_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/transactions/transactions_screen.dart';
import '../sync/sync_controller.dart';

/// Shell navigasi bawah: Ringkasan, Transaksi, Perlu dicek, Pengaturan.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  int _dataVersion = 0;
  late final SyncController _sync;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Sync otomatis saat aplikasi dibuka dan setiap kembali ke depan.
    final sync = _sync = context.read<SyncController>();
    final ledger = context.read<LedgerController>();
    sync.addListener(_onSync);
    ledger.load();
    _lifecycle = AppLifecycleListener(onResume: sync.sync, onHide: ledger.flushDeletes);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await sync.load();
      await sync.sync();
    });
  }

  void _onSync() {
    if (_sync.dataVersion == _dataVersion) return;
    _dataVersion = _sync.dataVersion;
    context.read<LedgerController>().load();
  }

  @override
  void dispose() {
    _sync.removeListener(_onSync);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pending = context.select<LedgerController, int>((l) => l.failures.length);
    return Scaffold(
      body: IndexedStack(index: _index, children: [
        DashboardScreen(onSeeAll: () => setState(() => _index = 1)),
        const TransactionsScreen(),
        const ReviewScreen(),
        const SettingsScreen(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          const NavigationDestination(
              icon: Icon(Icons.space_dashboard_outlined),
              selectedIcon: Icon(Icons.space_dashboard),
              label: 'Ringkasan'),
          const NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long),
              label: 'Transaksi'),
          NavigationDestination(
              icon: Badge.count(
                  count: pending,
                  isLabelVisible: pending > 0,
                  child: const Icon(Icons.fact_check_outlined)),
              selectedIcon: Badge.count(
                  count: pending,
                  isLabelVisible: pending > 0,
                  child: const Icon(Icons.fact_check)),
              label: 'Perlu dicek'),
          const NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Pengaturan'),
        ],
      ),
    );
  }
}
