import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../guide/guide.dart';
import '../../core/category_style.dart';
import '../../core/empty_state.dart';
import '../../core/formatters.dart';
import '../../core/hide_on_scroll.dart';
import '../../core/motion.dart';
import '../../core/state_views.dart';
import '../../data/dashboard_stats.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../../parsers/bank_parser.dart';
import '../quick_entry/quick_add_menu.dart';
import 'transaction_tile.dart';
import '../../core/language.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key, this.onMenu});

  /// Menu filter dibuka atau ditutup; cangkang memakainya untuk tombol Kembali.
  final void Function(MenuController menu, bool open)? onMenu;

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  final _search = TextEditingController();
  Bank? _bank;
  String? _categoryId;

  /// null = bulan berjalan; [_allMonths] = semua bulan.
  DateTime? _month;
  static final _allMonths = DateTime(0);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ledger = context.watch<LedgerController>();
    return HideFabOnScroll(
      fab: QuickAddFab(heroTag: 'add-transactions', ledger: ledger),
      builder: (context, fab) => Scaffold(
        appBar: AppBar(title: Text(tr('Transaksi', 'Transactions'))),
        floatingActionButton: fab,
        body: LedgerBody(ledger: ledger, builder: (context) => _list(context, ledger)),
      ),
    );
  }

  Widget _list(BuildContext context, LedgerController ledger) {
    final now = ledger.now();
    final month = _month ?? DateTime(now.year, now.month);
    final query = _search.text.trim().toLowerCase();
    final sources = shownSources(
        ledger.transactions, const {Bank.mandiri, Bank.bni, Bank.blu, Bank.jago});
    // Filter yang sumbernya sudah tidak punya transaksi (dihapus) dilepas.
    final bank = sources.contains(_bank) ? _bank : null;
    final allSources = sources.every((b) => b.isBank) ? tr('Semua bank', 'All banks') : tr('Semua sumber', 'All sources');
    // Sama untuk kategori yang sudah dihapus.
    final categoryId = ledger.category(_categoryId)?.id;
    final shown = [
      for (final t in ledger.transactions)
        if ((month == _allMonths || sameMonth(t.occurredAt, month)) &&
            (bank == null || t.bank == bank) &&
            (categoryId == null || t.categoryId == categoryId) &&
            (query.isEmpty || t.title.toLowerCase().contains(query)))
          t
    ];
    // Header hari (DateTime + total) diselingi baris transaksi.
    final rows = <Object>[];
    DateTime? day;
    var start = 0;
    for (var i = 0; i < shown.length; i++) {
      final d = DateUtils.dateOnly(shown[i].occurredAt);
      if (d != day) {
        day = d;
        start = i;
        final total = netTotal(shown.skip(start).takeWhile((t) => DateUtils.isSameDay(t.occurredAt, d)));
        rows.add((day: d, total: total));
      }
      rows.add(shown[i]);
    }

    final theme = Theme.of(context);
    final months = {
      DateTime(now.year, now.month),
      for (final t in ledger.transactions) DateTime(t.occurredAt.year, t.occurredAt.month),
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    final filtered = bank != null || categoryId != null || query.isNotEmpty;

    return ListView.builder(
      padding: EdgeInsets.only(bottom: 88 + MediaQuery.paddingOf(context).bottom),
      itemCount: rows.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: tr('Cari merchant atau penerima', 'Search merchant or recipient'),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: tr('Hapus pencarian', 'Clear search'),
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(spacing: 8, children: [
                _FilterMenu<DateTime>(
                  label: month == _allMonths ? tr('Semua bulan', 'All months') : month.monthLabel,
                  values: [_allMonths, ...months],
                  labelOf: (m) => m == _allMonths ? tr('Semua bulan', 'All months') : m.monthLabel,
                  active: _month != null,
                  onMenu: widget.onMenu,
                  onSelected: (m) => setState(() => _month = m),
                ),
                _FilterMenu<Bank?>(
                  label: bank?.label ?? allSources,
                  values: [null, ...sources],
                  labelOf: (b) => b?.label ?? allSources,
                  active: bank != null,
                  onMenu: widget.onMenu,
                  onSelected: (b) => setState(() => _bank = b),
                ),
                _FilterMenu<String?>(
                  label: categoryId == null
                      ? tr('Semua kategori', 'All categories')
                      : categoryName(ledger.category(categoryId)),
                  values: [null, for (final c in ledger.categories) c.id],
                  labelOf: (id) =>
                      id == null ? tr('Semua kategori', 'All categories') : categoryName(ledger.category(id)),
                  active: categoryId != null,
                  onMenu: widget.onMenu,
                  onSelected: (id) => setState(() => _categoryId = id),
                ),
              ]),
            ),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 48),
                child: ledger.transactions.isEmpty
                    ? SyncAwareEmpty(
                        idle: EmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: tr('Belum ada transaksi', 'No transactions yet'),
                            message:
                                tr('Sinkronkan Gmail di Pengaturan, atau catat sendiri lewat tombol tambah.', 'Sync Gmail in Settings, or add one with the plus button.'),
                            action: GuideButton()))
                    : EmptyState(
                        icon: Icons.search_off,
                        title: tr('Tidak ada yang cocok', 'Nothing matches'),
                        message: filtered
                            ? tr('Ubah pencarian atau filter untuk melihat transaksi lain.', 'Change the search or filters to see other transactions.')
                            : tr('Belum ada transaksi di bulan ini.', 'No transactions this month.')),
              ),
          ]);
        }
        final row = rows[i - 1];
        if (row is Txn) return TransactionTile(ledger: ledger, txn: row);
        final header = row as ({DateTime day, double total});
        final style = theme.textTheme.titleMedium
            ?.copyWith(fontSize: 13, color: theme.colorScheme.onSurfaceVariant);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
          child: Row(children: [
            Expanded(child: Text(dayHeader(header.day, now), style: style)),
            Text(Fmt.rupiah(header.total), style: style),
          ]),
        );
      },
    );
  }
}

/// Chip filter yang membuka menu pilihan; berubah warna saat aktif.
class _FilterMenu<T> extends StatefulWidget {
  const _FilterMenu({
    required this.label,
    required this.values,
    required this.labelOf,
    required this.onSelected,
    required this.active,
    this.onMenu,
  });

  final String label;
  final List<T> values;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;
  final bool active;
  final void Function(MenuController menu, bool open)? onMenu;

  @override
  State<_FilterMenu<T>> createState() => _FilterMenuState<T>();
}

class _FilterMenuState<T> extends State<_FilterMenu<T>> {
  final _menu = MenuController();

  @override
  void dispose() {
    // Dibuang selagi terbuka, MenuAnchor tidak memanggil onClose.
    widget.onMenu?.call(_menu, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _FilterMenu<T>(:label, :values, :labelOf, :onSelected, :active) = widget;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ink = active ? cs.onPrimaryContainer : cs.onSurface;
    return MenuAnchor(
      controller: _menu,
      onOpen: () => widget.onMenu?.call(_menu, true),
      onClose: () => widget.onMenu?.call(_menu, false),
      menuChildren: [
        for (final v in values)
          MenuItemButton(onPressed: () => onSelected(v), child: Text(labelOf(v))),
      ],
      builder: (context, menu, _) => Semantics(
        button: true,
        child: PressableScale(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 48,
            decoration: BoxDecoration(
              color: active ? cs.primaryContainer : cs.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => menu.isOpen ? menu.close() : menu.open(),
                child: Padding(
                  padding: const EdgeInsets.only(left: 14, right: 8),
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(label, style: theme.textTheme.labelMedium?.copyWith(color: ink)),
                      Icon(Icons.arrow_drop_down_rounded, size: 20, color: ink),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
