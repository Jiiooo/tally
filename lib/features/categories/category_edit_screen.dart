import 'package:flutter/material.dart';

import '../../core/category_style.dart';
import '../../data/categorizer.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../../data/transaction_repository.dart' show MerchantRule;
import 'category_form.dart';
import '../../core/language.dart';

Future<void> openCategoryEdit(BuildContext context, LedgerController ledger, Category category) =>
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => CategoryEditScreen(ledger: ledger, id: category.id)));

/// Ubah satu kategori, aturan otomatisnya, dan hapus.
class CategoryEditScreen extends StatefulWidget {
  const CategoryEditScreen({super.key, required this.ledger, required this.id});

  final LedgerController ledger;
  final String id;

  @override
  State<CategoryEditScreen> createState() => _CategoryEditScreenState();
}

class _CategoryEditScreenState extends State<CategoryEditScreen> {
  LedgerController get ledger => widget.ledger;
  bool _deleting = false;

  /// Menahan ketukan ganda pada tombol aturan.
  bool _busy = false;

  Future<void> _delete(Category category) async {
    final count = ledger.transactions.where((t) => t.categoryId == category.id).length;
    final target = await showDialog<String>(
      context: context,
      builder: (context) => _DeleteDialog(
        category: category,
        transactions: count,
        rules: ledger.rulesAvailable ? ledger.rulesFor(category.id).length : null,
        targets: [
          for (final c in ledger.categories)
            if (c.id != category.id) c
        ],
      ),
    );
    if (target == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _deleting = true);
    final error = await ledger.deleteCategory(category.id, target);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(error ?? tr('${category.label} dihapus', '${category.label} deleted'))));
    if (!mounted) return;
    // Sudah hilang (juga bila hanya muat ulang yang gagal): kembali ke daftar.
    if (error == null || ledger.category(category.id) == null) {
      if (ModalRoute.of(context)?.isCurrent ?? false) navigator.pop();
    } else {
      setState(() => _deleting = false);
    }
  }

  Future<void> _move(MerchantRule rule) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final to = await showModalBottomSheet<String>(
      barrierLabel: tr('Tutup', 'Close'),
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Pindahkan "${rule.pattern}" ke', 'Move "${rule.pattern}" to'), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          CategoryPicker(
            categories: ledger.categories,
            selected: rule.categoryId,
            onSelected: (id) => Navigator.of(context).pop(id),
          ),
        ]),
      ),
    );
    if (to == null || to == rule.categoryId || !mounted) return;
    setState(() => _busy = true);
    final (:error, :change) = await ledger.moveRule(rule, to);
    if (mounted) setState(() => _busy = false);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(error ??
          tr('"${rule.pattern}" dipindah ke ${categoryName(ledger.category(to))}, '
'${change.rows.length} transaksi',
'"${rule.pattern}" moved to ${categoryName(ledger.category(to))}, '
'${plural(change.rows.length, 'transaction')}')),
      persist: false,
      action: error != null
          ? null
          : SnackBarAction(
              label: tr('Urungkan', 'Undo'),
              onPressed: () async {
                final failed = await ledger.undoCategory(change);
                if (failed != null) messenger.showSnackBar(SnackBar(content: Text(failed)));
              },
            ),
    ));
  }

  Future<void> _remove(MerchantRule rule) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final error = await ledger.deleteRule(rule);
    if (mounted) setState(() => _busy = false);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(error ?? tr('Aturan dihapus. Hanya transaksi baru yang terpengaruh.', 'Rule removed. Only new transactions are affected.')),
      persist: false,
      action: error != null
          ? null
          : SnackBarAction(
              label: tr('Urungkan', 'Undo'),
              onPressed: () async {
                final failed = await ledger.restoreRule(rule);
                if (failed != null) messenger.showSnackBar(SnackBar(content: Text(failed)));
              },
            ),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Ubah kategori', 'Edit category'))),
        body: ListenableBuilder(listenable: ledger, builder: (context, _) => _body(context)),
      );

  Widget _body(BuildContext context) {
    final category = ledger.category(widget.id);
    if (category == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    final rules = ledger.rulesFor(category.id);
    // Bukan ListView: form yang tergulir keluar tidak boleh kehilangan isian.
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CategoryForm(
          ledger: ledger,
          category: category,
          onSaved: (_) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(tr('Tersimpan', 'Saved'))));
          },
        ),
        const SizedBox(height: 24),
        Semantics(header: true, child: Text(tr('Aturan otomatis', 'Automatic rules'), style: theme.textTheme.titleLarge)),
        const SizedBox(height: 8),
        Text(
            !ledger.rulesAvailable
                ? tr('Aturan belum terbaca. Periksa internet, lalu coba lagi.', "Rules didn't load. Check your internet, then try again.")
                : rules.isEmpty
                    ? tr('Belum ada aturan untuk kategori ini.', 'No rules for this category yet.')
                    : category.isFallback
                        ? tr('Nama ini sengaja tetap di Lainnya. Hapus agar muncul lagi di '
'Rapikan kategori.',
'This name is kept in Other on purpose. Remove it to see it again in '
'Tidy categories.')
                        : tr('Nama yang memuat kata ini masuk ke ${category.label}. Menghapus '
'aturan tidak mengubah transaksi yang sudah ada.',
'Names containing this word go to ${category.label}. Removing a '
'rule doesn\'t change existing transactions.'),
            style: muted),
        for (final r in rules)
          Padding(
            key: ValueKey('rule-${r.pattern}'),
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(child: Text(r.pattern, style: theme.textTheme.titleMedium)),
              IconButton(
                tooltip: tr('Pindahkan aturan ${r.pattern}', 'Move rule ${r.pattern}'),
                onPressed: _busy ? null : () => _move(r),
                icon: const Icon(Icons.drive_file_move_outlined),
              ),
              IconButton(
                tooltip: tr('Hapus aturan ${r.pattern}', 'Remove rule ${r.pattern}'),
                onPressed: _busy ? null : () => _remove(r),
                icon: const Icon(Icons.delete_outline),
              ),
            ]),
          ),
        if (!category.isFallback) ...[
          const Divider(height: 48),
          TextButton.icon(
            style: TextButton.styleFrom(
                foregroundColor: cs.error, minimumSize: const Size.fromHeight(48)),
            onPressed: _deleting ? null : () => _delete(category),
            icon: const Icon(Icons.delete_outline),
            label: Text(_deleting ? tr('Menghapus…', 'Deleting…') : tr('Hapus kategori', 'Delete category')),
          ),
        ],
      ]),
    );
  }
}

/// Mengembalikan id kategori tujuan, null bila batal.
class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog({
    required this.category,
    required this.transactions,
    required this.rules,
    required this.targets,
  });

  final Category category;
  final int transactions;

  /// null bila aturan belum terbaca.
  final int? rules;
  final List<Category> targets;

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  late String? _target =
      (systemCategory(widget.targets, fallbackKey) ?? widget.targets.firstOrNull)?.id;

  @override
  Widget build(BuildContext context) {
    final rules =
        widget.rules == null
        ? tr('semua aturan otomatisnya', 'all its automatic rules')
        : tr('${widget.rules} aturan otomatis', plural(widget.rules!, 'automatic rule'));
    // Aturan ke "Lainnya" berarti "Tetap Lainnya", jadi di sana aturan dihapus.
    final toFallback = widget.targets.any((c) => c.id == _target && c.isFallback);
    final moved = toFallback
        ? tr('${widget.transactions} transaksi dipindah dan $rules dihapus; namanya muncul '
'lagi di Rapikan kategori.',
'Moves ${plural(widget.transactions, 'transaction')} and removes $rules. The names '
'will show up again in Tidy categories.')
        : tr('${widget.transactions} transaksi dan $rules dipindah.',
            'Moves ${plural(widget.transactions, 'transaction')} and $rules.');
    return AlertDialog(
      scrollable: true,
      title: Text(tr('Hapus ${widget.category.label}?', 'Delete ${widget.category.label}?')),
      content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('$moved Anggaran kategori ini, bila ada, ikut dihapus. Tidak bisa diurungkan.',
          "$moved This category's budget, if any, is deleted too. This can't be undone.")),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _target,
          isExpanded: true,
          itemHeight: null,
          decoration: InputDecoration(labelText: tr('Pindahkan ke', 'Move to')),
          items: [
            for (final c in widget.targets)
              DropdownMenuItem(value: c.id, child: Text(c.label)),
          ],
          onChanged: (v) => setState(() => _target = v),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Batal', 'Cancel'))),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          onPressed: _target == null ? null : () => Navigator.pop(context, _target),
          child: Text(tr('Hapus', 'Delete')),
        ),
      ],
    );
  }
}
