import 'package:flutter/material.dart';

import '../../core/motion.dart';
import '../../core/category_style.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../data/budget.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../../core/language.dart';

/// Menjaga "Rp" dan "±" tetap sebaris dengan angkanya saat teks membungkus.
String keepAmounts(String s) => s.replaceAll('Rp ', 'Rp\u00a0').replaceAll('± ', '±\u00a0');

/// Anggaran di Ringkasan: satu panel, batang tebal terhadap BATAS (bukan porsi
/// dari total seperti batang kategori biasa).
class BudgetPanel extends StatelessWidget {
  const BudgetPanel({super.key, required this.ledger, required this.statuses, required this.days});

  final LedgerController ledger;

  /// Sudah diurutkan; hanya kategori yang masih ada.
  final List<BudgetStatus> statuses;

  /// Sisa hari bulan ini, hari ini ikut.
  final int days;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = budgetTotal(statuses);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (total != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                keepAmounts(
                  tr('Semua anggaran: ${Fmt.rupiah(total.spent / 100)} '
'dari ${Fmt.rupiah(total.limit / 100)}',
'All budgets: ${Fmt.rupiah(total.spent / 100)} '
'of ${Fmt.rupiah(total.limit / 100)}'),
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          for (final s in statuses)
            BudgetRow(
              key: ValueKey(s.categoryId),
              category: ledger.category(s.categoryId)!,
              status: s,
              days: days,
            ),
        ],
      ),
    );
  }
}

class BudgetRow extends StatelessWidget {
  const BudgetRow({super.key, required this.category, required this.status, required this.days});

  final Category category;
  final BudgetStatus status;
  final int days;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final spent = Fmt.rupiah(status.spent / 100);
    final limit = Fmt.rupiah(status.limit / 100);
    final line = budgetLine(status, days);
    final (icon, color, fill) = switch (status.state) {
      BudgetState.normal => (null, cs.onSurfaceVariant, cs.primary),
      BudgetState.nearly => (Icons.warning_amber_rounded, cs.secondary, cs.secondary),
      BudgetState.over => (Icons.error_outline_rounded, cs.error, cs.error),
    };
    // TalkBack membaca "±", "·", dan "/hari" sebagai simbol; ganti dengan kata.
    final spoken = line
        .replaceAll(' · ', ', ')
        .replaceAll('± ', tr('sekitar ', 'about '))
        .replaceAll(tr('/hari', '/day'), tr(' per hari', ' per day'));
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: tr('${category.label}, $spent dari $limit, $spoken',
          '${category.label}, $spent of $limit, $spoken'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CategoryAvatar(category),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(category.label),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: keepAmounts(spent), style: theme.textTheme.amountRow),
                            TextSpan(
                              text: keepAmounts(tr(' dari $limit', ' of $limit')),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _LimitBar(ratio: status.ratio, color: fill),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (icon != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      icon,
                      size: MediaQuery.textScalerOf(context).scale(14),
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    keepAmounts(line),
                    style: theme.textTheme.labelMedium?.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Batang tebal dengan takik di 80% ("hampir habis").
class _LimitBar extends StatelessWidget {
  const _LimitBar({required this.ratio, required this.color});

  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        height: 10,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: cs.surfaceContainer),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: CoverScope.of(context) ? 0 : ratio.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: value,
                child: ColoredBox(color: color),
              ),
            ),
            Align(
              // x = 0,6 pada Alignment = 80% dari lebar.
              alignment: const Alignment(0.6, 0),
              child: SizedBox(width: 2, height: 10, child: ColoredBox(color: cs.outline)),
            ),
          ],
        ),
      ),
    );
  }
}
