import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/formatters.dart';
import '../../core/limits.dart';
import '../../core/motion.dart';
import '../../core/thousands_formatter.dart';
import '../../data/bills.dart';
import '../../data/budget.dart';
import '../../data/ledger_controller.dart';
import '../budget/budget_section.dart' show keepAmounts;
import 'bill_section.dart' show showUndo;
import '../../core/language.dart';

/// [view] null = tagihan baru.
Future<void> showBillSheet(BuildContext context, LedgerController ledger, {BillView? view}) =>
    showModalBottomSheet<void>(
      barrierLabel: tr('Tutup', 'Close'),
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => BillSheet(ledger: ledger, view: view),
    );

/// Tambah tagihan, atau ubah, tandai, dan hapus yang ada.
class BillSheet extends StatefulWidget {
  const BillSheet({super.key, required this.ledger, this.view});

  final LedgerController ledger;
  final BillView? view;

  @override
  State<BillSheet> createState() => _BillSheetState();
}

class _BillSheetState extends State<BillSheet> {
  late final Bill? _bill = widget.view?.bill;

  /// Tagihan berpola mengikuti pembayaran: nominal dan tanggalnya tidak diisi.
  late final bool _manual = _bill?.pattern == null;
  late final _name = TextEditingController(text: _bill?.name ?? '');
  late final _amount = TextEditingController(
    text: _bill?.amount == null ? '' : Fmt.rupiah(_bill!.amount!).substring(3),
  );
  late final _day = TextEditingController(text: _bill?.dueDay?.toString() ?? '');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _day.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() write) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final route = ModalRoute.of(context);
    final error = await write();
    // Lembar sudah atau sedang ditutup: jangan pop layar di bawahnya, tetapi
    // kegagalannya tetap disampaikan.
    if (!mounted || route?.isCurrent != true) {
      if (error != null && messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(error)));
      }
      return;
    }
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  Future<void> _delete(Bill bill) async {
    final messenger = ScaffoldMessenger.of(context);
    await _run(() async {
      final result = await widget.ledger.removeBill(bill);
      if (result.error == null && messenger.mounted) {
        showUndo(messenger, tr('${bill.name} dihapus', '${bill.name} deleted'), result.undo);
      }
      return result.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    final view = widget.view;
    final bill = _bill;

    final name = _name.text.trim();
    final amountText = _amount.text.trim();
    final amount = parseBudgetAmount(amountText);
    final dayText = _day.text.trim();
    final parsedDay = int.tryParse(dayText);
    final day = parsedDay != null && parsedDay >= 1 && parsedDay <= 31 ? parsedDay : null;
    final complete = name.isNotEmpty && (!_manual || (amount != null && day != null));

    Bill edited() => bill == null
        ? Bill(name: name, amount: amount, dueDay: day, createdOn: billDay(widget.ledger.now()))
        : bill.copyWith(name: name, amount: amount, dueDay: day);

    final full = OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Semantics(
            header: true,
            child: Text(
              bill == null ? tr('Tambah tagihan', 'Add bill') : bill.name,
              style: theme.textTheme.titleLarge,
            ),
          ),
          if (view != null) ...[
            const SizedBox(height: 4),
            Text(
              keepAmounts(
                [
                  billAmountText(view),
                  if (view.due != null) tr('berikutnya ${billDate(view.due!)}', 'next ${billDate(view.due!)}'),
                  billStatusText(view),
                ].nonNulls.join(', '),
              ),
              style: muted,
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            key: const Key('bill-name'),
            controller: _name,
            autofocus: bill == null,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(maxBillName)],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: tr('Nama', 'Name')),
          ),
          const SizedBox(height: 12),
          if (_manual) ...[
            TextField(
              key: const Key('bill-amount'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [ThousandsFormatter()],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('Nominal', 'Amount'),
                prefixText: 'Rp ',
                helperText: amount == null || amountText == Fmt.rupiah(amount).substring(3)
                    ? null
                    : '= ${Fmt.rupiah(amount)}',
                errorText: amountText.isNotEmpty && amount == null
                    ? tr('Isi nominal, misalnya 150.000 atau 150rb.', 'Enter an amount, for example 150.000 or 150rb.')
                    : null,
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('bill-day'),
              controller: _day,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('Tanggal tiap bulan', 'Day of the month'),
                helperText: day != null && day >= 29
                    ? tr('Di bulan yang lebih pendek, dipakai tanggal terakhir.', 'In shorter months, the last day is used.')
                    : null,
                helperMaxLines: 3,
                errorText: dayText.isNotEmpty && day == null ? tr('Isi tanggal 1 sampai 31.', 'Enter a day from 1 to 31.') : null,
              ),
            ),
          ] else
            Text(tr('Nominal dan tanggal mengikuti pembayaran terakhir.', 'Amount and date follow your latest payment.'), style: muted),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Text(error, style: TextStyle(color: cs.error)),
          ],
          const SizedBox(height: 16),
          PressableScale(
            child: FilledButton(
              onPressed: !complete || _saving
                  ? null
                  : () => _run(() => widget.ledger.saveBill(edited())),
              child: Text(_saving ? tr('Menyimpan…', 'Saving…') : tr('Simpan', 'Save')),
            ),
          ),
          if (view != null && bill != null) ...[
            if (view.canMark && view.state != BillState.paid) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: full,
                onPressed: _saving ? null : () => _run(() => widget.ledger.markBillPaid(bill)),
                icon: const Icon(Icons.check_rounded),
                label: Text(tr('Tandai sudah dibayar', 'Mark as paid')),
              ),
            ],
            if (view.undoTo != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                style: full,
                onPressed: _saving ? null : () => _run(() => widget.ledger.unmarkBill(view)),
                child: Text(tr('Batalkan tanda dibayar', 'Undo paid mark')),
              ),
            ],
            if (view.undoTo != null || (view.canMark && view.state != BillState.paid)) ...[
              const SizedBox(height: 4),
              Text(tr('Tidak menambah pengeluaran.', "This doesn't add any spending."), textAlign: TextAlign.center, style: muted),
            ],
            const SizedBox(height: 8),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: cs.error,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _saving ? null : () => _delete(bill),
              icon: const Icon(Icons.delete_outline),
              label: Text(tr('Hapus', 'Delete')),
            ),
          ],
        ],
      ),
    );
  }
}
