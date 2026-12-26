import 'package:flutter/material.dart';

import '../../core/category_style.dart';
import '../../core/empty_state.dart';
import '../../core/formatters.dart';
import '../../core/state_views.dart';
import '../../core/theme.dart';
import '../../data/ledger_controller.dart';
import '../../data/trends.dart';
import '../budget/budget_section.dart' show keepAmounts;
import 'trend_bars.dart';
import 'trend_text.dart';
import '../../core/language.dart';

/// [ledger] diteruskan: rute baru tidak melihat provider milik layar utama.
Future<void> openTrends(BuildContext context, LedgerController ledger) => Navigator.of(context)
    .push<void>(MaterialPageRoute(builder: (_) => TrendsScreen(ledger: ledger)));

class TrendsScreen extends StatefulWidget {
  const TrendsScreen({super.key, required this.ledger});

  final LedgerController ledger;

  @override
  State<TrendsScreen> createState() => _TrendsScreenState();
}

class _TrendsScreenState extends State<TrendsScreen> {
  LedgerController get ledger => widget.ledger;
  final _scroll = ScrollController();
  int _count = 6;

  /// Bulan yang dipilih di grafik; null = bulan berjalan.
  DateTime? _month;

  /// Kategori di grafik besar; null = semua pengeluaran.
  ({String? id})? _category;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _show(({String? id}) category) {
    setState(() => _category = category);
    if (_scroll.hasClients) {
      _scroll.animateTo(0,
          duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Tren', 'Trends'))),
        body: ListenableBuilder(
          listenable: ledger,
          builder: (context, _) => LedgerBody(ledger: ledger, builder: _content),
        ),
      );

  Widget _content(BuildContext context) {
    final trends = ledger.trends(_count);
    if (!trends.enough) {
      return CustomScrollView(
        physics: AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.bar_chart_rounded,
              title: tr('Belum cukup data', 'Not enough data yet'),
              message: tr('Tren muncul setelah ada catatan di dua bulan.', 'Trends appear once there are records in two months.'),
            ),
          ),
        ],
      );
    }
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    final months = trends.months;
    final filter = _category;
    final category = filter == null ? null : ledger.category(filter.id);
    final name = filter == null ? tr('Semua pengeluaran', 'All spending') : categoryName(category);
    final values = [for (final m in months) m.amountOf(filter)];
    final average = trends.average(filter);
    var selected = months.indexWhere((m) => m.month == _month);
    if (selected < 0) selected = months.length - 1;
    final picked = months[selected];
    final note = monthNote(picked, trends.day);
    final color = filter == null ? cs.primary : categoryColor(category, theme.brightness);
    final description = [
      tr('Grafik $name per bulan.', '$name per month chart.'),
      for (final m in months)
        '${m.month.monthLabel} ${Fmt.rupiah(m.amountOf(filter))}'
            '${monthNote(m, trends.day) == null ? '' : ', ${monthNote(m, trends.day)}'}.',
      if (average != null) tr('Rata-rata bulan penuh ${Fmt.rupiah(average)}.',
          'Full-month average ${Fmt.rupiah(average)}.'),
    ].join(' ');

    return ListView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        SegmentedButton<int>(
          style: SegmentedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            selectedBackgroundColor: cs.primaryContainer,
            selectedForegroundColor: cs.onPrimaryContainer,
          ),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 6, label: Text(tr('6 bulan', '6 months'))),
            ButtonSegment(value: 12, label: Text(tr('12 bulan', '12 months'))),
          ],
          selected: {_count},
          onSelectionChanged: (v) => setState(() => _count = v.first),
        ),
        const SizedBox(height: 16),
        Semantics(header: true, child: Text(name, style: theme.textTheme.titleLarge)),
        const SizedBox(height: 4),
        Semantics(
          liveRegion: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(keepAmounts(Fmt.rupiah(values[selected])),
                style: theme.textTheme.headlineMedium),
            Text('${picked.month.monthLabel}${note == null ? '' : ' · $note'}', style: muted),
          ]),
        ),
        const SizedBox(height: 16),
        Semantics(
          label: description,
          child: ExcludeSemantics(
            child: Column(children: [
              TrendBars(
                months: months,
                values: values,
                color: color,
                height: 160,
                average: average,
                selected: selected,
                onSelect: (i) => setState(() => _month = months[i].month),
              ),
              const SizedBox(height: 6),
              Row(children: [
                for (final m in months)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Text(monthName(m.month).substring(0, 3),
                            style: theme.textTheme.labelMedium
                                ?.copyWith(color: cs.onSurfaceVariant)),
                      ),
                    ),
                  ),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          [
            if (average != null)
              tr('Garis putus-putus: rata-rata bulan penuh, ${Fmt.rupiahShort(average)}.',
                    'Dashed line: full-month average, ${Fmt.rupiahShort(average)}.'),
            tr('Batang bergaris tepi: bulan ini, masih berjalan.', 'Outlined bar: this month, still going.'),
            if (months.any((m) => m.partial))
              tr('Batang berarsir: data sebagian, tidak ikut rata-rata.', 'Hatched bar: partial data, left out of the average.'),
          ].join(' '),
          style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Text(keepAmounts(trendSentence(trends, filter)), style: theme.textTheme.titleMedium),
        if (filter != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => setState(() => _category = null),
              child: Text(tr('Tampilkan semua pengeluaran', 'Show all spending')),
            ),
          ),
        const SizedBox(height: 24),
        Semantics(header: true, child: Text(tr('Per kategori', 'By category'), style: theme.textTheme.titleLarge)),
        const SizedBox(height: 8),
        for (final id in trends.categoryIds)
          _CategoryTrend(
            key: ValueKey('trend-$id'),
            ledger: ledger,
            trends: trends,
            id: id,
            selected: filter != null && filter.id == id,
            onTap: () => _show((id: id)),
          ),
      ],
    );
  }
}

class _CategoryTrend extends StatelessWidget {
  const _CategoryTrend({
    super.key,
    required this.ledger,
    required this.trends,
    required this.id,
    required this.selected,
    required this.onTap,
  });

  final LedgerController ledger;
  final Trends trends;
  final String? id;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final category = ledger.category(id);
    final amount = trends.running?.amountOf((id: id)) ?? 0;
    final compared = trends.compare((id: id));
    final sentence = compared == null
        ? tr('belum ada bulan penuh untuk dibandingkan', 'no full month to compare yet')
        : comparisonText(compared, trends.day);
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      onTap: onTap,
      label: tr('${categoryName(category)}, bulan ini ${Fmt.rupiah(amount)}, $sentence',
          '${categoryName(category)}, this month ${Fmt.rupiah(amount)}, $sentence'),
      child: Material(
        color: selected ? cs.surfaceContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CategoryAvatar(category),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      Text(categoryName(category), style: theme.textTheme.titleMedium),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(Fmt.rupiah(amount), style: theme.textTheme.amountRow),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TrendBars(
                    months: trends.months,
                    values: [for (final m in trends.months) m.amountOf((id: id))],
                    color: categoryColor(category, theme.brightness),
                    height: 32,
                  ),
                  const SizedBox(height: 6),
                  Text(sentence,
                      style:
                          theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
