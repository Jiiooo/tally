import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/category_style.dart';
import '../../core/empty_state.dart';
import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/state_views.dart';
import '../../core/theme.dart';
import '../../data/categorizer.dart';
import '../../data/category_cleanup.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../../sync/sync_controller.dart';
import '../budget/budget_section.dart' show keepAmounts;
import 'category_form.dart';
import '../../core/language.dart';

/// [ledger] diteruskan: rute baru tidak melihat provider milik layar utama.
/// Sync ikut diteruskan untuk tarik-untuk-sinkron.
Future<void> openCategoryCleanup(BuildContext context, LedgerController ledger) {
  final sync = context.read<SyncController?>();
  return Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) {
    final screen = CategoryCleanupScreen(ledger: ledger);
    return sync == null ? screen : ChangeNotifierProvider.value(value: sync, child: screen);
  }));
}

/// Nama yang masih di "Lainnya", terbesar dulu; satu ketukan per nama.
class CategoryCleanupScreen extends StatefulWidget {
  const CategoryCleanupScreen({super.key, required this.ledger});

  final LedgerController ledger;

  @override
  State<CategoryCleanupScreen> createState() => _CategoryCleanupScreenState();
}

class _CategoryCleanupScreenState extends State<CategoryCleanupScreen> {
  LedgerController get ledger => widget.ledger;

  /// Satu item terbuka.
  String? _open;

  /// Sudah dipilih, menunggu atau sudah tersimpan; salinannya dipakai selama
  /// animasi keluar walau data sudah tidak memuatnya.
  final _hidden = <String, CleanupGroup>{};
  final _saved = <String>{};
  final _collapsed = <String>{};

  /// Kembali setelah gagal atau diurungkan: masuk dengan animasi.
  final _returned = <String>{};

  void _show(Iterable<String> keys) {
    for (final key in keys) {
      _hidden.remove(key);
      _saved.remove(key);
      _collapsed.remove(key);
      _returned.add(key);
    }
  }

  Future<void> _assign(CleanupGroup group, String categoryId) async {
    if (_hidden.containsKey(group.key)) return;
    final messenger = ScaffoldMessenger.of(context);
    final category = categoryName(ledger.category(categoryId));
    final groups = ledger.cleanup.groups;
    // Nama lain yang ikut tercakup aturan ini keluar bersamaan.
    final ids = {for (final r in ledger.planCategory(group, categoryId).rows) r.id};
    final leaving = [
      for (final g in groups)
        if (g.key == group.key || g.transactions.every((t) => ids.contains(t.id))) g
    ];
    final keys = [for (final g in leaving) g.key];
    final at = groups.indexWhere((g) => g.key == group.key);
    bool stays(CleanupGroup g) => !keys.contains(g.key) && !_hidden.containsKey(g.key);
    final next = groups.skip(at + 1).where(stays).firstOrNull ?? groups.where(stays).firstOrNull;
    HapticFeedback.selectionClick();
    setState(() {
      for (final g in leaving) {
        _hidden[g.key] = g;
      }
      _returned.removeAll(keys);
      _open = next?.key;
    });

    final (:error, :change) = await ledger.assignCategory(group, categoryId);
    if (mounted) {
      setState(() {
        if (error == null) {
          _saved.addAll(keys);
        } else {
          _show(keys);
          _open = group.key;
        }
      });
    }
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(error ?? tr('${group.name}: $category, ${change.rows.length} transaksi',
              '${group.name}: $category, ${plural(change.rows.length, 'transaction')}')),
      persist: false,
      action: error != null
          ? null
          : SnackBarAction(
              label: tr('Urungkan', 'Undo'),
              onPressed: () => _undo(messenger, change, keys, group.key),
            ),
    ));
  }

  Future<void> _undo(ScaffoldMessengerState messenger, CategoryChange change,
      List<String> keys, String key) async {
    final failed = await ledger.undoCategory(change);
    if (failed != null) {
      // Bisa gagal separuh jalan; mengulang aman.
      messenger.showSnackBar(SnackBar(
        content: Text(failed),
        persist: false,
        action: SnackBarAction(
            label: tr('Coba lagi', 'Try again'), onPressed: () => _undo(messenger, change, keys, key)),
      ));
    } else if (mounted) {
      setState(() {
        _show(keys);
        _open = key;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Rapikan kategori', 'Tidy categories'))),
        body: ListenableBuilder(
          listenable: ledger,
          builder: (context, _) => LedgerBody(ledger: ledger, builder: _content),
        ),
      );

  Widget _content(BuildContext context) {
    // Di dalam scrollable agar tarik-untuk-sinkron tetap jalan.
    Widget full(Widget child) => CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [SliverFillRemaining(hasScrollBody: false, child: child)]);
    if (!ledger.rulesAvailable) {
      return full(EmptyState(
        icon: Icons.cloud_off_outlined,
        title: tr('Aturan kategori belum terbaca', "Category rules didn't load"),
        message: tr('Periksa internet, lalu coba lagi.', 'Check your internet, then try again.'),
        action: FilledButton.tonal(
            style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
            onPressed: ledger.load,
            child: Text(tr('Coba lagi', 'Try again'))),
      ));
    }

    final data = ledger.cleanup;
    // Sudah tersimpan dan selesai keluar: bila namanya masih ada di data, itu
    // transaksi baru dan harus tampil lagi.
    _hidden.removeWhere((k, _) {
      final done = _saved.contains(k) && _collapsed.contains(k);
      if (done) {
        _saved.remove(k);
        _collapsed.remove(k);
      }
      return done;
    });
    final waiting = [
      for (final g in data.groups)
        if (!_hidden.containsKey(g.key)) g
    ];
    if (!waiting.any((g) => g.key == _open)) _open = waiting.firstOrNull?.key;
    final shown = [
      ...waiting,
      for (final g in _hidden.values)
        if (!_collapsed.contains(g.key)) g
    ]..sort(compareGroups);

    final nameless = data.nameless == 0
        ? null
        : tr('${data.nameless} transaksi tanpa nama diubah satu per satu di Transaksi.',
            '${plural(data.nameless, 'unnamed transaction')}: change them one by one in Transactions.');
    if (shown.isEmpty) {
      return full(EmptyState(
        icon: Icons.check_circle_outline,
        title: tr('Semua sudah punya kategori', 'Everything has a category'),
        message: nameless ?? tr('Tidak ada nama yang tersisa di Lainnya.', 'No names left in Other.'),
      ));
    }

    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final total = waiting.fold(0.0, (sum, g) => sum + (g.total * 100).round()) / 100;
    String header(double amount) => keepAmounts(
        tr('${Fmt.rupiah(amount)} di ${waiting.length} nama belum punya kategori',
            '${Fmt.rupiah(amount)} across ${plural(waiting.length, 'name')} with no category'));
    final categories = [
      for (final c in ledger.categories)
        if (!c.isFallback) c
    ];
    final fallback = systemCategory(ledger.categories, fallbackKey)?.id;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        Semantics(
          header: true,
          // Pembaca layar mendapat nilai akhir, bukan yang sedang menghitung.
          label: header(total),
          excludeSemantics: true,
          child: CountUp(
            value: total,
            builder: (context, v) => Text(header(v), style: theme.textTheme.titleLarge),
          ),
        ),
        const SizedBox(height: 8),
        Text(tr('Pilih sekali: transaksi baru dengan nama yang sama ikut otomatis.', 'Choose once: new transactions with the same name follow automatically.'), style: muted),
        const SizedBox(height: 4),
        // Column, bukan item daftar lepas: tiap kartu mempertahankan animasinya.
        Column(children: [
          for (final g in shown)
            _Collapse(
              key: ValueKey(g.key),
              gone: _hidden.containsKey(g.key),
              arriving: _returned.contains(g.key),
              onGone: () {
                if (mounted && _hidden.containsKey(g.key)) {
                  setState(() => _collapsed.add(g.key));
                }
              },
              child: _NameCard(
                group: g,
                open: g.key == _open,
                categories: categories,
                onOpen: () => setState(() => _open = g.key),
                onCategory: (id) => _assign(g, id),
                // Sekali ketuk tetap berlaku: kategori baru langsung dipakai nama ini.
                onCreate: () async {
                  final id = await showNewCategory(context, ledger);
                  if (id != null && mounted) await _assign(g, id);
                },
                onKeep: fallback == null ? null : () => _assign(g, fallback),
              ),
            ),
        ]),
        if (nameless != null)
          Padding(padding: const EdgeInsets.only(top: 16), child: Text(nameless, style: muted)),
      ],
    );
  }
}

/// Menyusut dan memudar saat [gone]; kebalikannya saat kembali.
class _Collapse extends StatefulWidget {
  const _Collapse({
    super.key,
    required this.gone,
    required this.arriving,
    required this.onGone,
    required this.child,
  });

  final bool gone;
  final bool arriving;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_Collapse> createState() => _CollapseState();
}

class _CollapseState extends State<_Collapse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: widget.arriving || widget.gone ? 0 : 1,
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    if (widget.arriving && !widget.gone) _c.forward();
  }

  @override
  void didUpdateWidget(_Collapse old) {
    super.didUpdateWidget(old);
    if (old.gone == widget.gone) return;
    if (widget.gone) {
      // Dibatalkan (gagal sebelum selesai keluar) = onGone tidak dipanggil.
      _c.reverse().then((_) => widget.onGone());
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _a.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: widget.gone,
        child: ExcludeSemantics(
          excluding: widget.gone,
          child: SizeTransition(
            sizeFactor: _a,
            child: FadeTransition(opacity: _a, child: widget.child),
          ),
        ),
      );
}

class _NameCard extends StatelessWidget {
  const _NameCard({
    required this.group,
    required this.open,
    required this.categories,
    required this.onOpen,
    required this.onCategory,
    required this.onCreate,
    required this.onKeep,
  });

  final CleanupGroup group;
  final bool open;
  final List<Category> categories;
  final VoidCallback onOpen;
  final ValueChanged<String> onCategory;
  final VoidCallback onCreate;
  final VoidCallback? onKeep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.labelMedium?.copyWith(color: muted);
    // Huruf besar: nominal turun ke bawah nama agar keduanya tetap terbaca.
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 21;
    final name = Text(group.name,
        maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium);
    final amount = Text(keepAmounts(Fmt.rupiah(group.total)), style: theme.textTheme.amountRow);
    final meta = Text(
        tr('${group.count} transaksi · terakhir ${Fmt.date(group.transactions.first.occurredAt)}',
                        '${plural(group.count, 'transaction')} · last ${Fmt.date(group.transactions.first.occurredAt)}'),
        style: small);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(24)),
      child: Material(
        type: MaterialType.transparency,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MergeSemantics(
            child: Semantics(
              button: true,
              expanded: open,
              child: InkWell(
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        name,
                        if (stacked) amount,
                        const SizedBox(height: 2),
                        meta,
                      ]),
                    ),
                    if (!stacked) ...[const SizedBox(width: 12), amount],
                  ]),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final t in group.transactions.take(3))
                        MergeSemantics(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                spacing: 12,
                                children: [
                                  Text('${Fmt.date(t.occurredAt)} · ${t.bank.label}',
                                      style: small),
                                  Text(
                                      t.isRefund
                                          ? 'Refund ${Fmt.rupiah(t.amount)}'
                                          : Fmt.rupiah(t.amount),
                                      style: small),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (!canBeRule(group.key))
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                              tr('Nama ini terlalu pendek untuk aturan: transaksi barunya '
'tidak dipilah otomatis.',
'This name is too short for a rule, so new transactions '
'won\'t be sorted automatically.'),
                              style: small),
                        ),
                      const SizedBox(height: 8),
                      CategoryPicker(
                          categories: categories,
                          selected: null,
                          onSelected: onCategory,
                          onCreate: onCreate),
                      if (onKeep != null)
                        TextButton(
                          style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48), foregroundColor: muted),
                          onPressed: onKeep,
                          child: Text(tr('Tetap Lainnya', 'Keep in Other')),
                        ),
                    ]),
                  ),
          ),
        ]),
      ),
    );
  }
}
