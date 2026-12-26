import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../background/background_controller.dart';
import '../../core/bank_style.dart';
import '../../core/category_style.dart';
import '../../core/empty_state.dart';
import '../../core/formatters.dart';
import '../../core/hide_on_scroll.dart';
import '../../core/motion.dart';
import '../../core/splash/splash_target.dart';
import '../../core/state_views.dart';
import '../../core/tally_logo.dart';
import '../../core/theme.dart';
import '../../data/bills.dart';
import '../../data/budget.dart';
import '../../data/dashboard_stats.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../../parsers/bank_parser.dart';
import '../../sync/sync_controller.dart';
import '../bills/bill_section.dart';
import '../bills/bills_screen.dart';
import '../budget/budget_screen.dart';
import '../budget/budget_section.dart';
import '../categories/category_cleanup_screen.dart';
import '../guide/guide.dart';
import '../quick_entry/quick_add_menu.dart';
import '../quick_entry/quick_text_field.dart';
import '../transactions/transaction_tile.dart';
import '../trends/trend_card.dart';
import 'card_stack.dart';
import 'daily_bars.dart';
import 'update_card.dart';
import '../../core/language.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, this.onSeeAll});

  final VoidCallback? onSeeAll;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  /// null = bulan berjalan.
  DateTime? _month;

  /// null = kartu "Semua".
  Bank? _bank;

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
    final banks = <Bank?>[
      null,
      ...shownSources(ledger.transactions, const {Bank.mandiri, Bank.bni, Bank.blu}),
    ];
    final bank = banks.contains(_bank) ? _bank : null;
    void shift(int by) => setState(() => _month = DateTime(month.year, month.month + by));
    List<Txn> of(Bank? b) => b == null
        ? ledger.transactions
        : ledger.transactions.where((t) => t.bank == b).toList();

    // Dihitung di sini: di dalam body Scaffold, viewPadding atas sudah dihapus.
    final fit = _fit(context);
    // Diukur pada huruf kecil: penskalaan Android 14+ nyaris tidak membesarkan
    // angka sebesar 124, padahal isi kartu ikut membesar.
    final fontScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    // Huruf besar: kartu tidak punya ruang untuk dipangkas.
    final cardCut = fontScale > 1 ? 0.0 : fit.cardCut;

    return HideFabOnScroll(
      fab: QuickAddFab(heroTag: 'add-dashboard', ledger: ledger),
      builder: (context, fab) => Scaffold(
        appBar: AppBar(
          title: const Row(mainAxisSize: MainAxisSize.min, children: [
            SplashTarget(child: TallyLogo(size: 32)),
            SizedBox(width: 10),
            Text('Tally'),
          ]),
          actions: [
            IconButton(
              tooltip: tr('Sinkronkan Gmail', 'Sync Gmail'),
              onPressed: sync.canSync ? () => sync.sync(interactive: true) : null,
              icon: const Icon(Icons.sync_rounded),
            ),
          ],
          // Selama muat pertama LedgerBody sudah menampilkan garisnya sendiri.
          bottom: sync.busy && (ledger.loaded || ledger.error != null)
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
              : null,
        ),
        floatingActionButton: fab,
        body: LedgerBody(
          ledger: ledger,
          builder: (context) {
            final theme = Theme.of(context);
            if (ledger.transactions.isEmpty &&
                ledger.budgets.isEmpty &&
                currentBills(ledger.billList).isEmpty) {
              return Column(children: [
                QuickTextField(ledger: ledger),
                Expanded(
                  child: CustomScrollView(slivers: [
                    // Ikut digulir, agar tidak meluap di layar pendek atau huruf besar.
                    SliverToBoxAdapter(child: HomeNotice()),
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: SyncAwareEmpty(
                        idle: EmptyState(
                          icon: Icons.credit_card_rounded,
                          title: tr('Belum ada transaksi', 'No transactions yet'),
                          message:
                              tr('Sinkronkan Gmail atau catat sendiri. Ringkasan bulan ini muncul di sini.', "Sync Gmail or add one yourself. This month's overview will show up here."),
                          action: GuideButton(),
                        ),
                      ),
                    ),
                  ]),
                ),
              ]);
            }
            List<Txn> inMonth(Bank? b) =>
                of(b).where((t) => sameMonth(t.occurredAt, month)).toList();
            // Kartu dibangun ulang tiap frame selama digeser; angka per bank cukup
            // dihitung sekali per build layar.
            final cards = <Bank?, ({MonthStats stats, int count})>{};
            ({MonthStats stats, int count}) card(Bank? b) => cards[b] ??= (
                  stats: MonthStats.of(ledger.transactions, month, today: now, bank: b),
                  count: inMonth(b).length,
                );
            final stats = card(bank).stats;
            final items = inMonth(bank);
            // Anggaran hanya untuk bulan berjalan di kartu "Semua".
            final budgeting = bank == null && sameMonth(month, now);
            final statuses = [
              if (budgeting)
                for (final s in budgetStatuses(ledger.budgets, stats.categories))
                  if (ledger.category(s.categoryId) != null) s
            ];
            final budgeted = {for (final s in statuses) s.categoryId};
            // Empat teratas seperti biasa, tanpa yang sudah tampil sebagai anggaran.
            final top = [
              for (final c in stats.categories.take(4))
                if (!budgeted.contains(c.id)) c
            ];
            // Tagihan juga hanya di sana; tanpa tagihan atau saran, tidak ada apa-apa.
            final billing = budgeting &&
                (currentBills(ledger.billList).isNotEmpty || ledger.billSuggestions.isNotEmpty);
            // Ajakan mengatur anggaran selagi belum ada satu pun.
            final inviting = budgeting && statuses.isEmpty && ledger.budgetsAvailable;
            final accent = bank == null
                ? theme.colorScheme.primary
                : theme.brightness == Brightness.light && bank == Bank.bni
                    ? theme.colorScheme.secondary
                    : bankCardColors(bank, theme.brightness).fill;
            return ListView(
              padding: EdgeInsets.only(bottom: 96 + MediaQuery.paddingOf(context).bottom),
              children: [
                QuickTextField(ledger: ledger),
                const HomeNotice(),
                _MonthSwitcher(
                  month: month,
                  compact: fit.compact,
                  onPrevious: month.isAfter(oldest) ? () => shift(-1) : null,
                  onNext: month.isBefore(current) ? () => shift(1) : null,
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: CardStack(
                    // Layar pendek: ruang kosong kartu dipangkas, sisanya ikut ukuran huruf.
                    height: fit.compact
                        ? 60 + 124 * fontScale - cardCut
                        : 140 + MediaQuery.textScalerOf(context).scale(72),
                    count: banks.length,
                    index: banks.indexOf(bank),
                    onChanged: (i) => setState(() => _bank = banks[i]),
                    builder: (context, i, detail) => _BankCard(
                      bank: banks[i],
                      stats: detail ? card(banks[i]).stats : null,
                      count: detail ? card(banks[i]).count : 0,
                      cut: cardCut,
                    ),
                  ),
                ),
                _BankTabs(
                  banks: banks,
                  selected: bank,
                  onSelected: (b) => setState(() => _bank = b),
                ),
                if (items.isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    // Akun baru yang sudah mengatur anggaran juga menunggu email.
                    child: _emptyMonth(ledger.transactions.isEmpty),
                  ),
                ] else ...[
                  _Heading(tr('Pengeluaran harian', 'Daily spending'), compact: fit.compact, topCut: fit.headingCut),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: DailyBars(
                      values: stats.daily,
                      color: accent,
                      today: sameMonth(stats.month, now) ? now.day : null,
                      height: fit.bars,
                    ),
                  ),
                ],
                if (billing) ...[
                  _Heading(tr('Tagihan rutin', 'Recurring bills'), compact: fit.compact, tall: true),
                  BillSection(
                    ledger: ledger,
                    onOpen: () => openBills(context, ledger,
                        background: context.read<BackgroundController?>()),
                  ),
                ],
                if (statuses.isNotEmpty) ...[
                  _Heading(tr('Anggaran bulan ini', "This month's budget"), compact: fit.compact, tall: true),
                  BudgetPanel(ledger: ledger, statuses: statuses, days: daysLeft(now)),
                  _BudgetButton(ledger: ledger),
                ],
                if (top.isNotEmpty) ...[
                  _Heading(tr('Kategori teratas', 'Top categories'), compact: fit.compact, tall: statuses.isEmpty && !billing),
                  for (final c in top)
                    _CategoryRow(ledger: ledger, id: c.id, amount: c.amount, total: stats.total),
                  if (inviting) _BudgetButton(ledger: ledger),
                ],
                // Hanya di kartu "Semua": tren menghitung semua sumber.
                if (bank == null && ledger.trends(6).enough) TrendCard(ledger: ledger),
                if (ledger.cleanup.groups.isNotEmpty) _CleanupRow(ledger: ledger),
                if (items.isNotEmpty) ...[
                  _Heading(tr('Transaksi terbaru', 'Recent transactions'), compact: fit.compact),
                  for (final (i, t) in items.take(5).indexed)
                    Entrance(
                      key: ValueKey(t.id),
                      delay: i * 50,
                      child: TransactionTile(ledger: ledger, txn: t, showDate: true),
                    ),
                  if (widget.onSeeAll != null)
                    Align(
                      child: TextButton(
                          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                          onPressed: widget.onSeeAll,
                          child: Text(tr('Lihat semua transaksi', 'See all transactions'))),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Ukuran Ringkasan menurut tinggi yang bisa dipakai (tanpa bilah status dan
/// navigasi), agar grafik harian tampil di atas tombol tambah.
typedef _Fit = ({bool compact, double bars, double cardCut, double headingCut});

_Fit _fit(BuildContext context) {
  final inset = MediaQuery.viewPaddingOf(context);
  final usable = MediaQuery.sizeOf(context).height - inset.top - inset.bottom;
  final compact = usable < 840;
  // Di ukuran rapat, grafik berakhir 624 dp di bawah bilah status dan tombol
  // mulai 148 dp di atas bilah navigasi: dengan jeda 4 dp perlu 776 dp.
  final deficit = (776 - usable).clamp(0.0, 60.0);
  // Batang dipangkas lebih dulu, lalu kartu, lalu jarak di atas judul grafik.
  final barCut = math.min(deficit, 44.0);
  final cardCut = math.min(deficit - barCut, 8.0);
  // Ruang lebih di atas 788 dp diisi batang, agar tombol tambah tetap di samping judul.
  final spare = (usable - 788).clamp(0.0, 44.0);
  return (
    compact: compact,
    bars: compact ? 108 - barCut + spare : 128,
    cardCut: cardCut,
    headingCut: math.min(deficit - barCut - cardCut, 8.0),
  );
}

/// Pintu ke "Rapikan kategori". Tidak ikut saringan bulan dan kartu.
class _CleanupRow extends StatelessWidget {
  const _CleanupRow({required this.ledger});
  final LedgerController ledger;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final groups = ledger.cleanup.groups;
    final total = groups.fold(0, (sum, g) => sum + (g.total * 100).round()) / 100;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: PressableScale(
        child: Material(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: Icon(Icons.sell_outlined, color: cs.primary),
            title: Text(tr('Rapikan kategori', 'Tidy categories')),
            subtitle: Text(keepAmounts(
                tr('${groups.length} nama masih di Lainnya, ${Fmt.rupiah(total)} di semua bulan',
            '${plural(groups.length, 'name')} still in Other, ${Fmt.rupiah(total)} across all months'))),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openCategoryCleanup(context, ledger),
          ),
        ),
      ),
    );
  }
}

Widget _emptyMonth(bool noneAtAll) {
  final idle = EmptyState(
    icon: Icons.credit_card_rounded,
    title: tr('Belum ada transaksi', 'No transactions yet'),
    message: tr('Tidak ada catatan untuk kartu dan bulan ini.', 'Nothing recorded for this card and month.'),
  );
  return noneAtAll ? SyncAwareEmpty(idle: idle) : idle;
}

class _MonthSwitcher extends StatefulWidget {
  const _MonthSwitcher(
      {required this.month, required this.compact, this.onPrevious, this.onNext});
  final DateTime month;
  final bool compact;
  final VoidCallback? onPrevious, onNext;

  @override
  State<_MonthSwitcher> createState() => _MonthSwitcherState();
}

class _MonthSwitcherState extends State<_MonthSwitcher> {
  double _direction = 1;

  @override
  void didUpdateWidget(_MonthSwitcher old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) _direction = widget.month.isAfter(old.month) ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(4, 0, 4, widget.compact ? 0 : 8),
        child: Row(children: [
          IconButton(
            tooltip: tr('Bulan sebelumnya', 'Previous month'),
            onPressed: widget.onPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            // Shared axis: label bulan geser searah waktu.
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(
                          begin: Offset(
                              0.3 *
                                  _direction *
                                  (child.key == ValueKey(widget.month) ? 1 : -1),
                              0),
                          end: Offset.zero)
                      .animate(a),
                  child: child,
                ),
              ),
              child: Text(widget.month.monthLabel,
                  key: ValueKey(widget.month),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          IconButton(
            tooltip: tr('Bulan berikutnya', 'Next month'),
            onPressed: widget.onNext,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ]),
      );
}

/// Alternatif tanpa geser untuk tumpukan kartu.
class _BankTabs extends StatefulWidget {
  const _BankTabs({required this.banks, required this.selected, required this.onSelected});
  final List<Bank?> banks;
  final Bank? selected;
  final ValueChanged<Bank?> onSelected;

  @override
  State<_BankTabs> createState() => _BankTabsState();
}

class _BankTabsState extends State<_BankTabs> {
  final _scroll = ScrollController();
  /// Satu key tetap per chip: key yang berpindah akan memutus animasi chip.
  final _keys = <Bank?, GlobalKey>{};

  /// Geser kartu bisa memilih chip yang di luar layar: gulir sampai terlihat.
  @override
  void didUpdateWidget(_BankTabs old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _keys[widget.selected]?.currentContext?.findRenderObject();
      if (chip == null || !_scroll.hasClients) return;
      // Hanya daftar chip yang digulir, bukan halaman.
      _scroll.position.ensureVisible(chip,
          alignment: 0.5,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banks = widget.banks;
    final selected = widget.selected;
    final onSelected = widget.onSelected;
    final cs = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelMedium!;
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(children: [
        for (final b in banks)
          Semantics(
            button: true,
            selected: b == selected,
            label: tr('Kartu ${bankCardName(b)}', '${bankCardName(b)} card'),
            excludeSemantics: true,
            onTap: () => onSelected(b),
            child: InkWell(
              key: ValueKey('tab-${b?.name ?? 'semua'}'),
              borderRadius: BorderRadius.circular(16),
              onTap: () => onSelected(b),
              child: SizedBox(
                key: _keys.putIfAbsent(b, GlobalKey.new),
                height: 48,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.only(right: 8),
                    padding: EdgeInsets.symmetric(
                        horizontal: b == selected ? 18 : 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: b == selected ? cs.onSurface : cs.surfaceContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(b == null ? tr('Semua', 'All') : b.label,
                        style: style.copyWith(
                            color: b == selected ? cs.surface : cs.onSurfaceVariant)),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class _BankCard extends StatelessWidget {
  const _BankCard(
      {required this.bank, required this.stats, required this.count, required this.cut});

  final Bank? bank;

  /// null = kartu di belakang; hanya namanya.
  final MonthStats? stats;
  final int count;

  /// Tinggi kartu yang dipangkas di layar pendek.
  final double cut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = bankCardColors(bank, theme.brightness);
    final label = theme.textTheme.labelMedium!.copyWith(color: colors.ink);
    final s = stats;
    return Container(
      // Seperempat di atas dan di bawah, agar isi dua baris tetap muat.
      padding: EdgeInsets.fromLTRB(20, 16 - cut / 4, 20, 16 - cut / 4),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.fill,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(-4, 6))
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(bankCardName(bank),
                semanticsLabel: tr('Kartu ${bankCardName(bank)}', '${bankCardName(bank)} card'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(color: colors.ink)),
          ),
          SizedBox(
              width: 28,
              height: 28,
              child: CustomPaint(painter: TallyMarkPainter(color: colors.ink))),
        ]),
        const Spacer(),
        if (s != null) ...[
          Text(tr('Total pengeluaran', 'Total spending'), style: label),
          Semantics(
            label: Fmt.rupiah(s.total),
            excludeSemantics: true,
            child: CountUp(
              value: s.total,
              builder: (context, shown) => FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(Fmt.rupiah(shown),
                    style: theme.textTheme.displayMedium?.copyWith(color: colors.ink)),
              ),
            ),
          ),
          const SizedBox(height: 6),
          _Change(stats: s, style: label, color: colors.ink),
          Text(tr('$count transaksi', plural(count, 'transaction')), style: label),
        ],
      ]),
    );
  }
}

class _Change extends StatelessWidget {
  const _Change({required this.stats, required this.style, required this.color});
  final MonthStats stats;
  final TextStyle style;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final previous = DateTime(stats.month.year, stats.month.month - 1).monthLabel.split(' ').first;
    final change = stats.changePercent;
    final versus = stats.partial ? tr('periode yang sama bulan lalu', 'the same period last month') : previous;
    final (icon, text) = switch (change) {
      null when stats.previousIncomplete =>
        (Icons.remove_rounded, tr('Data $previous belum lengkap', '$previous data is incomplete')),
      null => (Icons.remove_rounded, tr('Belum ada pembanding dari $versus', 'Nothing to compare from $versus')),
      0 => (Icons.remove_rounded, tr('Sama dengan $versus', 'Same as $versus')),
      > 0 => (Icons.arrow_upward_rounded, tr('$change% lebih tinggi dari $versus', '$change% higher than $versus')),
      _ => (Icons.arrow_downward_rounded, tr('${-change}% lebih rendah dari $versus', '${-change}% lower than $versus')),
    };
    return Row(children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 4),
      Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: style)),
    ]);
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {required this.compact, this.tall = false, this.topCut = 0});
  final String text;
  final bool compact;
  final double topCut;

  /// Baris judul setinggi 48 dp. Dipakai judul pertama di bawah grafik harian, agar
  /// tombol tambah jatuh di samping judul, bukan di atas nominal baris pertama.
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final title = Semantics(
        header: true, child: Text(text, style: Theme.of(context).textTheme.titleLarge));
    return Padding(
      padding: compact
          ? EdgeInsets.fromLTRB(16, 16 - topCut, 16, 4)
          : const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: tall
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: title),
            )
          : title,
    );
  }
}

/// Di ujung bagiannya, bukan di samping judul: di sana tertutup tombol tambah.
class _BudgetButton extends StatelessWidget {
  const _BudgetButton({required this.ledger});
  final LedgerController ledger;

  @override
  Widget build(BuildContext context) => Align(
        child: TextButton.icon(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => openBudgets(context, ledger),
          icon: const Icon(Icons.tune_rounded, size: 18),
          label: Text(tr('Atur anggaran', 'Set budget')),
        ),
      );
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
    // Dibaca sekali sebagai satu baris, bukan teks lalu batang kemajuan.
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: tr('${categoryName(category)}, ${Fmt.rupiah(amount)}, ${(share * 100).round()} persen',
          '${categoryName(category)}, ${Fmt.rupiah(amount)}, ${(share * 100).round()} percent'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          CategoryAvatar(category),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Wrap: bila tidak muat sebaris (huruf besar), nominal turun.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [
                  Text(categoryName(category)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(Fmt.rupiah(amount), style: theme.textTheme.amountRow),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: CoverScope.of(context) ? 0 : share),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => LinearProgressIndicator(
                  value: value,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  color: categoryColor(category, theme.brightness),
                  backgroundColor: theme.colorScheme.surfaceContainer,
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
