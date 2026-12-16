import 'package:flutter/material.dart';

import '../../core/category_style.dart';
import '../../core/formatters.dart';
import '../../core/limits.dart';
import '../../data/categorizer.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../../parsers/bank_parser.dart';

Future<void> showTransactionDetail(BuildContext context, LedgerController ledger, Txn txn) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => TransactionDetailSheet(ledger: ledger, txn: txn),
    );

class TransactionDetailSheet extends StatefulWidget {
  const TransactionDetailSheet({super.key, required this.ledger, required this.txn});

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
        title: const Text('Hapus transaksi ini?'),
        content: Text('${t.title}, ${Fmt.rupiah(t.amount)}, akan dihapus dari catatanmu.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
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
      content: const Text('Transaksi dihapus'),
      duration: LedgerController.undoWindow,
      // Tanpa ini snackbar beraksi tidak pernah hilang sendiri.
      persist: false,
      action: SnackBarAction(label: 'Urungkan', onPressed: () => ledger.undoDelete(t.id)),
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
      ('Waktu', '${Fmt.date(t.occurredAt)}, ${t.occurredAt.clock}'),
      ('Bank', '${t.bank.label} · ${t.type.label}'),
      if (t.fee > 0) ('Biaya (sudah termasuk)', Fmt.rupiah(t.fee)),
      if (t.foreignAmount != null) ('Nominal asing', t.foreignAmount!),
      if (t.referenceNo != null) ('No. referensi', t.referenceNo!),
      ('Sumber', t.manual ? 'Dicatat manual' : 'Email bank'),
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(t.isRefund ? '+ ${Fmt.rupiah(t.amount)}' : Fmt.rupiah(t.amount),
              style: theme.textTheme.headlineMedium
                  ?.copyWith(color: t.isRefund ? cs.primary : null)),
          Text(t.title, style: theme.textTheme.titleMedium),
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
          const Divider(height: 32),
          Text('Kategori', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          CategoryPicker(
            categories: widget.ledger.categories,
            selected: _categoryId,
            onSelected: (id) => setState(() => _categoryId = id),
          ),
          if (merchant.isNotEmpty && category != null)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _rule && canBeRule(merchant),
              onChanged: canBeRule(merchant) ? (v) => setState(() => _rule = v!) : null,
              title: Text('Selalu kategorikan $merchant sebagai ${category.name}'),
              subtitle: Text(canBeRule(merchant)
                  ? 'Berlaku juga untuk transaksi lama yang kategorinya belum kamu ubah.'
                  : 'Nama terlalu pendek untuk dijadikan aturan (minimal $minRuleLength karakter).'),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLength: maxNote,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Catatan'),
          ),
          if (t.direction == Direction.out)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _internal,
              onChanged: (v) => setState(() => _internal = v),
              title: const Text('Transfer ke rekening sendiri'),
              subtitle: const Text('Tidak dihitung sebagai pengeluaran.'),
            ),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Text(error, style: TextStyle(color: cs.error)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Menyimpan…' : 'Simpan'),
          ),
          // Transaksi dari email tidak bisa dihapus.
          if (t.manual) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              style: TextButton.styleFrom(
                  foregroundColor: cs.error, minimumSize: const Size.fromHeight(48)),
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Hapus transaksi'),
            ),
          ],
        ],
      ),
    );
  }
}
