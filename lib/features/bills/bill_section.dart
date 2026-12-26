import 'package:flutter/material.dart';

import '../../data/bills.dart';
import '../../data/ledger_controller.dart';
import '../budget/budget_section.dart' show keepAmounts;
import '../../core/language.dart';

/// Sisa ruang di kanan isi panel, agar teks di baris pertama berakhir sebelum
/// kolom tombol tambah (lebarnya 72 dp dari tepi layar).
const _fabClear = 40.0;

/// "Tagihan rutin" di Ringkasan: satu kalimat, paling banyak empat baris, dan
/// satu saran. Judulnya milik Ringkasan.
class BillSection extends StatelessWidget {
  const BillSection({super.key, required this.ledger, required this.onOpen});

  final LedgerController ledger;

  /// Membuka layar kelola.
  final VoidCallback onOpen;

  static const maxRows = 4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final views = currentBills(ledger.billList);
    final suggestion = ledger.billSuggestions.firstOrNull;
    final panel = BoxDecoration(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(24),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (views.isNotEmpty)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            decoration: panel,
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16 + _fabClear, 4),
                    child: Text(
                      keepAmounts(billSummary(ledger.billList, ledger.now())),
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  for (final v in views.take(maxRows))
                    _BillRow(key: ValueKey('bill-${v.bill.id}'), view: v, onTap: onOpen),
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ),
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            child: suggestion == null
                ? const SizedBox(width: double.infinity)
                : Container(
                    key: ValueKey('suggest-${suggestion.pattern}'),
                    width: double.infinity,
                    margin: EdgeInsets.fromLTRB(16, views.isEmpty ? 0 : 8, 16, 0),
                    padding: const EdgeInsets.all(16),
                    decoration: panel,
                    child: _Suggestion(ledger: ledger, suggestion: suggestion),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Ikon dan warna pendamping kata-kata status; warna tidak pernah sendirian.
(IconData?, Color) billStatusStyle(BillState state, ColorScheme cs) => switch (state) {
  BillState.overdue => (Icons.error_outline_rounded, cs.error),
  BillState.today => (Icons.schedule_rounded, cs.secondary),
  BillState.paid => (Icons.check_circle_rounded, cs.primary),
  _ => (null, cs.onSurfaceVariant),
};

class _BillRow extends StatelessWidget {
  const _BillRow({super.key, required this.view, required this.onTap});

  final BillView view;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final amount = billAmountText(view);
    final status = billStatusText(view);
    final (icon, color) = billStatusStyle(view.state, cs);
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      label: '${view.bill.name}, ${amount == null ? '' : '$amount, '}$status',
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        view.bill.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (amount != null)
                        Text(
                          keepAmounts(amount),
                          style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 4,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (icon != null)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Icon(icon, size: 16, color: color),
                            ),
                          ),
                        TextSpan(text: status),
                      ],
                    ),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.labelMedium?.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Snackbar dengan "Urungkan" yang hilang sendiri.
void showUndo(
  ScaffoldMessengerState messenger,
  String message,
  Future<String?> Function() undo,
) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        persist: false,
        action: SnackBarAction(
          label: tr('Urungkan', 'Undo'),
          onPressed: () async {
            final error = await undo();
            if (error != null && messenger.mounted) {
              messenger.showSnackBar(SnackBar(content: Text(error)));
            }
          },
        ),
      ),
    );
}

class _Suggestion extends StatefulWidget {
  const _Suggestion({required this.ledger, required this.suggestion});

  final LedgerController ledger;
  final BillSuggestion suggestion;

  @override
  State<_Suggestion> createState() => _SuggestionState();
}

class _SuggestionState extends State<_Suggestion> {
  bool _busy = false;

  Future<void> _answer(bool remind) async {
    if (_busy) return;
    setState(() => _busy = true);
    // Diambil sekarang: kartu ini hilang begitu jawabannya tersimpan.
    final messenger = ScaffoldMessenger.of(context);
    final name = widget.suggestion.name;
    final result = await widget.ledger.answerSuggestion(widget.suggestion, remind: remind);
    if (mounted) setState(() => _busy = false);
    if (!messenger.mounted) return;
    if (result.error case final error?) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    showUndo(
      messenger,
      remind
          ? tr('$name akan diingatkan', "You'll be reminded about $name")
          : tr('$name tidak disarankan lagi', "$name won't be suggested again"),
      result.undo,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: _fabClear),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.suggestion.title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                keepAmounts(widget.suggestion.detail),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _busy ? null : () => _answer(true),
              child: Text(tr('Ya, ingatkan', 'Yes, remind me')),
            ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: _busy ? null : () => _answer(false),
              child: Text(tr('Bukan', 'No')),
            ),
          ],
        ),
      ],
    );
  }
}
