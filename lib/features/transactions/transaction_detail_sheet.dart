import 'package:flutter/material.dart';

import '../../core/bank_style.dart';
import '../../core/category_style.dart';
import '../../core/formatters.dart';
import '../../core/limits.dart';
import '../../core/motion.dart';
import '../../core/sheet_route.dart';
import '../../data/categorizer.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../../parsers/bank_parser.dart';
import '../categories/category_form.dart';
import 'transaction_tile.dart';
import '../../core/language.dart';

Future<void> showTransactionDetail(BuildContext context, LedgerController ledger, Txn txn) =>
    Navigator.of(context).push<void>(HeroSheetRoute(
      builder: (_, scroll) => TransactionDetailSheet(ledger: ledger, txn: txn, scroll: scroll),
    ));

class TransactionDetailSheet extends StatefulWidget {
  const TransactionDetailSheet({super.key, required this.ledger, required this.txn, this.scroll});

  final ScrollController? scroll;

  final LedgerController ledger;
  final Txn txn;

  @override
  State<TransactionDetailSheet> createState() => _TransactionDetailSheetState();
}

class _TransactionDetailSheetState extends State<TransactionDetailSheet> {
  late final _note = TextEditingController(text: widget.txn.note ?? '');
  late String? _categoryId = widget.txn.categoryId;
  late bool _internal = widget.txn.isInternal;
  bool _rule = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final note = _note.text.trim();
    final error = await widget.ledger.saveTransaction(
      widget.txn,
      categoryId: _categoryId,
      note: note.isEmpty ? null : note,
      isInternal: _internal,
      makeRule: _rule,
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  Future<void> _delete() async {
    final t = widget.txn;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Hapus transaksi ini?', 'Delete this transaction?')),
        content: Text(tr('${t.title}, ${Fmt.rupiah(t.amount)}, akan dihapus dari catatanmu.',
            '${t.title}, ${Fmt.rupiah(t.amount)}, will be removed from your records.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Batal', 'Cancel'))),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Hapus', 'Delete')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final ledger = widget.ledger;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    final done = ledger.deleteLater(t.id);
    messenger.hideCurrentSnackBar();
    final bar = messenger.showSnackBar(SnackBar(
      content: Text(tr('Transaksi dihapus', 'Transaction deleted')),
      duration: LedgerController.undoWindow,
      // Tanpa ini snackbar beraksi tidak pernah hilang sendiri.
      persist: false,
      action: SnackBarAction(label: tr('Urungkan', 'Undo'), onPressed: () => ledger.undoDelete(t.id)),
    ));
    final error = await done;
    if (error != null) {
      bar.close();
      messenger.showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.txn;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final category = widget.ledger.category(_categoryId);
    final merchant = t.merchant?.trim() ?? '';
    final facts = [
      (tr('Waktu', 'Time'), '${Fmt.date(t.occurredAt)}, ${t.occurredAt.clock}'),
      (t.bank.isBank ? tr('Bank', 'Bank') : tr('Sumber dana', 'Paid with'), '${t.bank.label} · ${t.type.label}'),
      if (t.fee > 0) (tr('Biaya (sudah termasuk)', 'Fee (included)'), Fmt.rupiah(t.fee)),
      if (t.foreignAmount != null) (tr('Nominal asing', 'Foreign amount'), t.foreignAmount!),
      if (t.referenceNo != null) (tr('No. referensi', 'Reference no.'), t.referenceNo!),
      (tr('Sumber', 'Source'), t.manual ? tr('Dicatat manual', 'Added manually') : tr('Email bank', 'Bank email')),
    ];
    final card = bankCardColors(t.bank, theme.brightness);
    final onCard = theme.textTheme.bodyMedium?.copyWith(color: card.ink);
    return ListView(
        controller: widget.scroll,
        padding: EdgeInsets.fromLTRB(16, 0, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                  color: cs.outline, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(20),
            decoration:
                BoxDecoration(color: card.fill, borderRadius: BorderRadius.circular(28)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${bankCardName(t.bank)} · ${t.type.label}', style: onCard),
              const SizedBox(height: 16),
              AmountHero(
                id: t.id,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(t.isRefund ? '+ ${Fmt.rupiah(t.amount)}' : Fmt.rupiah(t.amount),
                      style: theme.textTheme.displayMedium?.copyWith(color: card.ink)),
                ),
              ),
              Text(t.title, style: theme.textTheme.titleMedium?.copyWith(color: card.ink)),
            ]),
          ),
          const SizedBox(height: 16),
          for (final (label, value) in facts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Text(label,
                        style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant))),
                const SizedBox(width: 12),
                Expanded(child: Text(value, textAlign: TextAlign.end)),
              ]),
            ),
          if (t.coveredNote(Fmt.rupiah) case final note?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(note,
                  style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ),
          const Divider(height: 32),
          Text(tr('Kategori', 'Category'), style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          CategoryPicker(
            categories: widget.ledger.categories,
            selected: _categoryId,
            onSelected: (id) => setState(() => _categoryId = id),
            onCreate: () async {
              final id = await showNewCategory(context, widget.ledger);
              if (id != null && mounted) setState(() => _categoryId = id);
            },
          ),
          if (merchant.isNotEmpty && category != null)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _rule && canBeRule(merchant),
              onChanged: canBeRule(merchant) ? (v) => setState(() => _rule = v!) : null,
              title: Text(tr('Selalu kategorikan $merchant sebagai ${category.label}',
                        'Always put $merchant in ${category.label}')),
              subtitle: Text(canBeRule(merchant)
                  ? tr('Berlaku juga untuk transaksi lama yang kategorinya belum kamu ubah.', "Also applies to older transactions whose category you haven't changed.")
                  : tr('Nama terlalu pendek untuk dijadikan aturan (minimal $minRuleLength karakter).',
                            'The name is too short to make a rule (at least $minRuleLength characters).')),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLength: maxNote,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: tr('Catatan', 'Note')),
          ),
          if (t.direction == Direction.out)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _internal,
              onChanged: (v) => setState(() => _internal = v),
              title: Text(tr('Transfer ke rekening sendiri', 'Transfer to your own account')),
              subtitle: Text(tr('Tidak dihitung sebagai pengeluaran.', 'Not counted as spending.')),
            ),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Text(error, style: TextStyle(color: cs.error)),
          ],
          const SizedBox(height: 16),
          PressableScale(
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? tr('Menyimpan…', 'Saving…') : tr('Simpan', 'Save')),
            ),
          ),
          // Transaksi dari email tidak bisa dihapus.
          if (t.manual) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              style: TextButton.styleFrom(
                  foregroundColor: cs.error, minimumSize: const Size.fromHeight(48)),
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
              label: Text(tr('Hapus transaksi', 'Delete transaction')),
            ),
          ],
        ],
    );
  }
}
