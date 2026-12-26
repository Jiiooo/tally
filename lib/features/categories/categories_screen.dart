import 'package:flutter/material.dart';

import '../../core/category_style.dart';
import '../../core/state_views.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import 'category_edit_screen.dart';
import 'category_form.dart';
import '../../core/language.dart';

/// [ledger] diteruskan: rute baru tidak melihat provider milik layar utama.
Future<void> openCategories(BuildContext context, LedgerController ledger) =>
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => CategoriesScreen(ledger: ledger)));

/// Semua kategori dengan jumlah transaksinya; ketuk untuk mengubah atau menghapus.
class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key, required this.ledger});

  final LedgerController ledger;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Kategori', 'Categories'))),
        body: ListenableBuilder(
          listenable: ledger,
          builder: (context, _) => LedgerBody(ledger: ledger, builder: _content),
        ),
      );

  Widget _content(BuildContext context) {
    final counts = <String, int>{};
    for (final t in ledger.transactions) {
      if (t.categoryId case final id?) counts[id] = (counts[id] ?? 0) + 1;
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(0, 4, 0, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        for (final c in ledger.categories)
          _Row(
            key: ValueKey('category-${c.id}'),
            category: c,
            count: counts[c.id] ?? 0,
            onTap: () => openCategoryEdit(context, ledger, c),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: OutlinedButton.icon(
            onPressed: () => showNewCategory(context, ledger),
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('Kategori baru', 'New category')),
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.category, required this.count, required this.onTap});

  final Category category;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      label: tr('${category.label}, $count transaksi', '${category.label}, ${plural(count, 'transaction')}'),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            CategoryAvatar(category),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(category.label, style: theme.textTheme.titleMedium),
                Text(tr('$count transaksi', plural(count, 'transaction')),
                    style: theme.textTheme.labelMedium?.copyWith(color: muted)),
              ]),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: muted),
          ]),
        ),
      ),
    );
  }
}
