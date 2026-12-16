import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/category_style.dart';
import '../../core/empty_state.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/state_views.dart';
import '../../data/dashboard_stats.dart';
import '../../data/ledger_controller.dart';
import '../../sync/sync_controller.dart';
import '../manual/manual_form_sheet.dart';
import '../transactions/transaction_tile.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, this.onSeeAll});

  final VoidCallback? onSeeAll;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  /// null = bulan berjalan.
  DateTime? _month;

  @override
  Widget build(BuildContext context) {
    final ledger = context.watch<LedgerController>();
    final sync = context.watch<SyncController>();
    final now = ledger.now();
    final current = DateTime(now.year, now.month);
    final month = _month ?? current;
    var oldest = current;
    for (final t in ledger.transactions) {
      final m = DateTime(t.occurredAt.year, t.occurredAt.month);
      if (m.isBefore(oldest)) oldest = m;
    }
    void shift(int by) => setState(() => _month = DateTime(month.year, month.month + by));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ringkasan'),
        actions: [
          IconButton(
            tooltip: 'Sinkronkan Gmail',
            onPressed: sync.canSync ? () => sync.sync(interactive: true) : null,
            icon: const Icon(Icons.sync),
          ),
        ],
        bottom: sync.busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-dashboard',
        tooltip: 'Tambah manual',
        onPressed: () => showManualForm(context, ledger),
        child: const Icon(Icons.add),
      ),
      body: LedgerBody(
        ledger: ledger,
        builder: (context) {
          final stats = MonthStats.of(ledger.transactions, month);
          final items =
              ledger.transactions.where((t) => sameMonth(t.occurredAt, month)).toList();
          final theme = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 88),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(children: [
                  IconButton(
                    tooltip: 'Bulan sebelumnya',
                    onPressed: month.isAfter(oldest) ? () => shift(-1) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(month.monthLabel,
                        textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                  ),
                  IconButton(
                    tooltip: 'Bulan berikutnya',
                    onPressed: month.isBefore(current) ? () => shift(1) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ]),
              ),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 48),
                  child: EmptyState(
                    icon: Icons.space_dashboard_outlined,
                    title: 'Belum ada transaksi',
                    message:
                        'Sinkronkan Gmail atau catat sendiri. Ringkasan bulan ini muncul di sini.',
                  ),
                )
              else ...[
                _SummaryCard(ledger: ledger, stats: stats),
                const _Heading('Pengeluaran harian'),
                _DailyChart(stats: stats, now: now),
                if (stats.categories.isNotEmpty) ...[
                  const _Heading('Kategori teratas'),
                  for (final c in stats.categories.take(4))
                    _CategoryRow(ledger: ledger, id: c.id, amount: c.amount, total: stats.total),
                ],
                const _Heading('Transaksi terbaru'),
                for (final t in items.take(5))
                  TransactionTile(ledger: ledger, txn: t, showDate: true),
                if (widget.onSeeAll != null)
                  Align(
                    child: TextButton(
                        onPressed: widget.onSeeAll, child: const Text('Lihat semua transaksi')),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Semantics(
            header: true, child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
      );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.ledger, required this.stats});

  final LedgerController ledger;
  final MonthStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final previous = DateTime(stats.month.year, stats.month.month - 1).monthLabel.split(' ').first;
    final change = stats.changePercent;
    final (icon, color, text) = switch (change) {
      null => (Icons.remove, cs.onSurfaceVariant, 'Belum ada pembanding dari $previous'),
      0 => (Icons.remove, cs.onSurfaceVariant, 'Sama dengan $previous'),
      > 0 => (Icons.arrow_upward, cs.secondary, '$change% lebih tinggi dari $previous'),
      _ => (Icons.arrow_downward, cs.primary, '${-change}% lebih rendah dari $previous'),
    };
    final still = MediaQuery.disableAnimationsOf(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Total pengeluaran',
              style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 4),
          Semantics(
            label: Fmt.rupiah(stats.total),
            excludeSemantics: true,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: stats.total),
              duration: still ? Duration.zero : const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  Fmt.rupiah(value == stats.total ? value : value.roundToDouble()),
                  style: theme.textTheme.displayMedium,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: color))),
          ]),
          if (stats.categories.isNotEmpty) ...[
            const SizedBox(height: 16),
            // Proporsi kategori; label dan angkanya ada di "Kategori teratas".
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 8,
                  child: Row(spacing: 2, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final c in stats.categories)
                      Expanded(
                        flex: (c.amount / stats.categories.first.amount * 1000).round() + 1,
                        child: ColoredBox(
                            color: categoryColor(ledger.category(c.id), theme.brightness)),
                      ),
                  ]),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow(
      {required this.ledger, required this.id, required this.amount, required this.total});

  final LedgerController ledger;
  final String? id;
  final double amount;
  final double total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final category = ledger.category(id);
    final share = total <= 0 ? 0.0 : (amount / total).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        CategoryAvatar(category),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(categoryName(category))),
              const SizedBox(width: 8),
              Text(Fmt.rupiah(amount), style: theme.textTheme.amountRow),
            ]),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: share,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
              color: categoryColor(category, theme.brightness),
              backgroundColor: theme.colorScheme.surfaceContainer,
              semanticsLabel: '${categoryName(category)}, ${(share * 100).round()} persen',
            ),
          ]),
        ),
      ]),
    );
  }
}

class _DailyChart extends StatelessWidget {
  const _DailyChart({required this.stats, required this.now});

  final MonthStats stats;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final label = theme.textTheme.labelMedium!.copyWith(color: cs.onSurfaceVariant);
    var peak = 0;
    for (var i = 1; i < stats.daily.length; i++) {
      if (stats.daily[i] > stats.daily[peak]) peak = i;
    }
    final max = stats.daily[peak];
    final today = sameMonth(stats.month, now) ? now.day : null;
    final summary = max <= 0
        ? 'Belum ada pengeluaran bulan ini.'
        : 'Tertinggi ${Fmt.rupiah(max)} pada tanggal ${peak + 1}.';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(summary, style: label),
        const SizedBox(height: 12),
        ExcludeSemantics(
          child: SizedBox(
            height: 144,
            child: BarChart(
              BarChartData(
                minY: 0,
                maxY: max <= 0 ? 1 : max,
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: max <= 0 ? 1 : max / 2,
                  getDrawingHorizontalLine: (_) =>
                      FlLine(color: cs.outlineVariant, strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  leftTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  topTitles: const AxisTitles(),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: MediaQuery.textScalerOf(context).scale(24),
                      getTitlesWidget: (x, meta) => SideTitleWidget(
                        meta: meta,
                        child: Text(const {1, 8, 15, 22, 29}.contains(x.toInt()) ? '${x.toInt()}' : '',
                            style: label),
                      ),
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipColor: (_) => cs.inverseSurface,
                    getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                        'Tanggal ${group.x}\n${Fmt.rupiah(rod.toY)}',
                        label.copyWith(color: cs.onInverseSurface)),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < stats.daily.length; i++)
                    BarChartGroupData(x: i + 1, barRods: [
                      BarChartRodData(
                        toY: stats.daily[i],
                        width: 6,
                        borderRadius: BorderRadius.circular(3),
                        color: i + 1 == today ? cs.secondary : cs.primary,
                      ),
                    ]),
                ],
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
