import 'package:flutter/material.dart';

import '../../core/motion.dart';
import '../../data/ledger_controller.dart';
import '../budget/budget_section.dart' show keepAmounts;
import 'trend_bars.dart';
import 'trend_text.dart';
import 'trends_screen.dart';
import '../../core/language.dart';

/// Bagian "Tren" di Ringkasan: batang kecil dan satu kalimat, seluruhnya tombol.
class TrendCard extends StatelessWidget {
  const TrendCard({super.key, required this.ledger});

  final LedgerController ledger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final trends = ledger.trends(6);
    final sentence = trendSentence(trends);
    void open() => openTrends(context, ledger);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: PressableScale(
        child: Semantics(
          button: true,
          excludeSemantics: true,
          onTap: open,
          label: tr('Tren. $sentence', 'Trends. $sentence'),
          child: Material(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text(tr('Tren', 'Trends'), style: theme.textTheme.titleLarge)),
                    Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
                  ]),
                  const SizedBox(height: 12),
                  TrendBars(
                    months: trends.months,
                    values: [for (final m in trends.months) m.total],
                    color: cs.primary,
                    height: 48,
                  ),
                  const SizedBox(height: 12),
                  Text(keepAmounts(sentence)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
