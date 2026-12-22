import 'package:flutter/material.dart';

import '../../core/category_style.dart';
import '../../core/empty_state.dart';
import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/state_views.dart';
import '../../core/theme.dart';
import '../../data/budget.dart';
import '../../data/dashboard_stats.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import 'budget_section.dart';
import 'budget_sheet.dart';

/// [ledger] diteruskan: rute baru tidak melihat provider milik layar utama.
Future<void> openBudgets(BuildContext context, LedgerController ledger) =>
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => BudgetScreen(ledger: ledger)));

/// Semua kategori dengan anggarannya; ketuk untuk mengatur, mengubah, atau menghapus.
class BudgetScreen extends StatelessWidget {
  const BudgetScreen({super.key, required this.ledger});

  final LedgerController ledger;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Anggaran')),
    body: ListenableBuilder(listenable: ledger, builder: (context, _) => _body(context)),
  );

  Widget _body(BuildContext context) {
    Widget retry(String title, String message) => EmptyState(
      icon: Icons.cloud_off_outlined,
      title: title,
      message: message,
      action: FilledButton.tonal(
        style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
        onPressed: ledger.load,
        child: const Text('Coba lagi'),
      ),
    );
    if (!ledger.loaded) {
      final error = ledger.error;
      return error == null ? const SkeletonList() : retry('Data belum termuat', error);
    }
    if (!ledger.budgetsAvailable) {
      return retry(
        'Anggaran belum bisa dimuat',
        'Catatanmu yang lain tetap aman. Periksa internet, lalu coba lagi.',
      );
    }
    if (ledger.categories.isEmpty) {
      return const EmptyState(
        icon: Icons.savings_outlined,
        title: 'Belum ada kategori',
        message: 'Anggaran diatur per kategori. Kategori akun ini belum termuat.',
      );
    }

    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final now = ledger.now();
    // Angka petunjuk dari sumber yang sama dengan Ringkasan.
    final current = spentCents(MonthStats.of(ledger.transactions, now, today: now).categories);
    final previous = spentCents(
      MonthStats.of(ledger.transactions, DateTime(now.year, now.month - 1)).categories,
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(0, 4, 0, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        if (ledger.budgets.isEmpty)
          Entrance(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.savings_outlined, size: 32, color: theme.colorScheme.primary),
                  const SizedBox(height: 12),
                  Semantics(
                    header: true,
                    child: Text('Belum ada anggaran', style: theme.textTheme.titleLarge),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Pasang batas bulanan, lalu Tally menunjukkan sisa dan jatah per hari '
                    'sebelum uangnya habis.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            'Berlaku tiap bulan. Ketuk kategori untuk mengaturnya.',
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ),
        for (final c in ledger.categories)
          _CategoryLimit(
            key: ValueKey('budget-${c.id}'),
            category: c,
            limit: ledger.budgets[c.id],
            current: (current[c.id] ?? 0) / 100,
            previous: (previous[c.id] ?? 0) / 100,
            onTap: () => showBudgetSheet(
              context,
              ledger,
              c,
              current: (current[c.id] ?? 0) / 100,
              previous: (previous[c.id] ?? 0) / 100,
            ),
          ),
      ],
    );
  }
}

class _CategoryLimit extends StatelessWidget {
  const _CategoryLimit({
    super.key,
    required this.category,
    required this.limit,
    required this.current,
    required this.previous,
    required this.onTap,
  });

  final Category category;
  final double? limit;
  final double current, previous;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final amount = limit == null ? 'Belum diatur' : '${Fmt.rupiah(limit!)} per bulan';
    final now = Fmt.rupiah(current);
    final before = Fmt.rupiah(previous);
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      label:
          '${category.name}, ${limit == null ? 'anggaran belum diatur' : 'anggaran $amount'}, '
          'bulan ini $now, bulan lalu $before',
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              CategoryAvatar(category),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(category.name, style: theme.textTheme.titleMedium),
                    Text(
                      keepAmounts(amount),
                      style: limit == null
                          ? theme.textTheme.bodyMedium?.copyWith(color: muted)
                          : theme.textTheme.amountRow,
                    ),
                    Text(
                      keepAmounts('Bulan ini $now · bulan lalu $before'),
                      style: theme.textTheme.labelMedium?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
