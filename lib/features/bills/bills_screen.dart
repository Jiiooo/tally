import 'package:flutter/material.dart';

import '../../background/background_controller.dart';
import '../../core/empty_state.dart';
import '../../core/motion.dart';
import '../../core/state_views.dart';
import '../../data/bills.dart';
import '../../data/ledger_controller.dart';
import '../budget/budget_section.dart' show keepAmounts;
import '../settings/background_section.dart';
import 'bill_section.dart' show billStatusStyle;
import 'bill_sheet.dart';
import '../../core/language.dart';
import '../../sync/errors.dart';

/// [ledger] dan [background] diteruskan: rute baru tidak melihat provider milik
/// layar utama.
Future<void> openBills(
  BuildContext context,
  LedgerController ledger, {
  BackgroundController? background,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(builder: (_) => BillsScreen(ledger: ledger, background: background)),
);

/// Semua tagihan; ketuk untuk mengubah, menandai, atau menghapus.
class BillsScreen extends StatelessWidget {
  const BillsScreen({super.key, required this.ledger, this.background});

  final LedgerController ledger;

  /// null bila perangkatnya tidak punya sinkron latar.
  final BackgroundController? background;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Tagihan rutin', 'Recurring bills'))),
    body: ListenableBuilder(
      listenable: Listenable.merge([ledger, background]),
      builder: (context, _) => _body(context),
    ),
  );

  Widget _body(BuildContext context) {
    Widget retry(String title, String message) => EmptyState(
      icon: Icons.cloud_off_outlined,
      title: title,
      message: message,
      action: FilledButton.tonal(
        style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
        onPressed: ledger.load,
        child: Text(tr('Coba lagi', 'Try again')),
      ),
    );
    if (!ledger.loaded) {
      final error = ledger.error;
      return error == null ? const SkeletonList() : retry(tr('Data belum termuat', "Data didn't load"), relocalize(error));
    }
    if (!ledger.billsAvailable) {
      return retry(
        tr('Tagihan belum bisa dimuat', "Bills couldn't be loaded"),
        tr('Catatanmu yang lain tetap aman. Periksa internet, lalu coba lagi.', 'Your other records are safe. Check your internet, then try again.'),
      );
    }

    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final views = ledger.billList;
    final sync = background;
    final reminding = sync == null || (sync.enabled && sync.notifications);
    return ListView(
      padding: EdgeInsets.fromLTRB(0, 4, 0, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        if (!reminding && sync.loaded)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('Pengingat butuh sinkron otomatis dan notifikasinya menyala.', 'Reminders need automatic sync and its notifications turned on.'),
                  style: muted,
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => _SyncSwitches(sync)),
                  ),
                  child: Text(tr('Buka pengaturan sinkron', 'Open sync settings')),
                ),
              ],
            ),
          ),
        if (views.isEmpty)
          Entrance(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 32, 32, 16),
              child: Column(
                children: [
                  Icon(Icons.event_repeat_rounded, size: 40, color: theme.colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(
                    tr('Belum ada tagihan. Tally menyarankannya sendiri sesudah tiga bulan dibayar.', 'No bills yet. Tally suggests them after three months of payments.'),
                    textAlign: TextAlign.center,
                    style: muted,
                  ),
                ],
              ),
            ),
          ),
        for (final v in views) _BillTile(key: ValueKey('manage-${v.bill.id}'), ledger, v),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: PressableScale(
            child: FilledButton.icon(
              onPressed: () => showBillSheet(context, ledger),
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Tambah tagihan', 'Add bill')),
            ),
          ),
        ),
      ],
    );
  }
}

class _BillTile extends StatelessWidget {
  const _BillTile(this.ledger, this.view, {super.key});

  final LedgerController ledger;
  final BillView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final amount = billAmountText(view);
    final due = view.due;
    final next = due == null ? null : tr('Berikutnya ${billDate(due)}', 'Next ${billDate(due)}');
    final status = billStatusText(view);
    final (icon, color) = billStatusStyle(view.state, cs);
    final line = [amount, next].nonNulls.join(', ');
    void open() => showBillSheet(context, ledger, view: view);
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: open,
      label: [view.bill.name, amount, next, status].nonNulls.join(', '),
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(view.bill.name, style: theme.textTheme.titleMedium),
                    if (line.isNotEmpty)
                      Text(
                        keepAmounts(line),
                        style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    const SizedBox(height: 2),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, size: 16, color: color),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            status,
                            style: theme.textTheme.labelMedium?.copyWith(color: color),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sakelar yang sama dengan di Pengaturan.
class _SyncSwitches extends StatelessWidget {
  const _SyncSwitches(this.controller);

  final BackgroundController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Sinkron otomatis', 'Automatic sync'))),
    body: ListView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => BackgroundSection(controller: controller),
        ),
      ],
    ),
  );
}
