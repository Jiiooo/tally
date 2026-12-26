import 'package:flutter/material.dart';

import '../../core/category_style.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import 'swipe_category.dart';
import 'transaction_detail_sheet.dart';
import '../../core/language.dart';

/// Nominal yang terbang dari daftar ke detail.
class AmountHero extends StatelessWidget {
  const AmountHero({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Hero(tag: 'amount-$id', child: Material(type: MaterialType.transparency, child: child));
}

/// Baris transaksi. Transfer sendiri diredupkan, refund ditampilkan sebagai uang
/// masuk. Geser ke samping untuk ganti kategori.
class TransactionTile extends StatelessWidget {
  const TransactionTile({super.key, required this.ledger, required this.txn, this.showDate = false});

  final LedgerController ledger;
  final Txn txn;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final category = ledger.category(txn.categoryId);
    final dim = txn.isInternal;
    final meta = [
      txn.type.label,
      txn.bank.label,
      if (showDate) Fmt.date(txn.occurredAt) else txn.occurredAt.clock,
    ].join(' · ');
    final amount = txn.isRefund ? '+ ${Fmt.rupiah(txn.amount)}' : Fmt.rupiah(txn.amount);
    final small = theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant);
    return SwipeAction(
      onAction: () => pickCategory(context, ledger, txn),
      child: InkWell(
        onTap: () => showTransactionDetail(context, ledger, txn),
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Opacity(opacity: dim ? 0.45 : 1, child: CategoryAvatar(category)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(txn.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(color: dim ? cs.onSurfaceVariant : null)),
                    const SizedBox(height: 2),
                    Text(meta, style: small),
                    if (dim) Text(tr('Transfer sendiri', 'Own transfer'), style: small),
                    if (txn.isRefund) Text(tr('Uang masuk', 'Money in'), style: small?.copyWith(color: cs.primary)),
                    if (txn.fee > 0) Text(tr('Termasuk biaya ${Fmt.rupiah(txn.fee)}', 'Includes fee ${Fmt.rupiah(txn.fee)}'), style: small),
                    if (txn.coveredNote(Fmt.rupiah) case final note?) Text(note, style: small),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              AmountHero(
                id: txn.id,
                child: Text(
                  amount,
                  style: theme.textTheme.amountRow.copyWith(
                      color: txn.isRefund
                          ? cs.primary
                          : dim
                              ? cs.onSurfaceVariant
                              : cs.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
