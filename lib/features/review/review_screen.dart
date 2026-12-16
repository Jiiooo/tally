import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/empty_state.dart';
import '../../core/formatters.dart';
import '../../core/state_views.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../manual/manual_form_sheet.dart';

class ReviewScreen extends StatelessWidget {
  const ReviewScreen({super.key});

  Future<void> _resolve(BuildContext context, LedgerController ledger, ParseFailure f) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await ledger.resolveFailure(f.id);
    messenger.showSnackBar(SnackBar(
      content: Text(error ?? 'Ditandai selesai.'),
      // Snackbar beraksi defaultnya menetap; biarkan hilang sendiri.
      persist: false,
      action: error != null
          ? null
          : SnackBarAction(
              label: 'Urungkan',
              onPressed: () async {
                final failed = await ledger.reopenFailure(f.id);
                if (failed != null) messenger.showSnackBar(SnackBar(content: Text(failed)));
              },
            ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final ledger = context.watch<LedgerController>();
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Perlu dicek')),
      body: LedgerBody(
        ledger: ledger,
        builder: (context) {
          final failures = ledger.failures;
          if (failures.isEmpty) {
            return const CustomScrollView(slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.check_circle_outline,
                  title: 'Semuanya beres',
                  message: 'Tidak ada email yang perlu dicek.',
                ),
              ),
            ]);
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: failures.length + 1,
            separatorBuilder: (_, _) => const Divider(height: 24),
            itemBuilder: (context, i) {
              if (i == 0) {
                return Text(
                    '${failures.length} email belum bisa dibaca otomatis. Buka di Gmail bila '
                    'perlu, lalu catat manual atau tandai selesai.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted));
              }
              final f = failures[i - 1];
              final meta = [
                f.bank?.label ?? f.sender,
                if (f.receivedAt case final at?) '${Fmt.date(at)}, ${at.clock}',
              ].where((s) => s.isNotEmpty).join(' · ');
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(f.subject, style: theme.textTheme.titleMedium),
                Text(meta, style: theme.textTheme.labelMedium?.copyWith(color: muted)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: () => showManualForm(context, ledger, failure: f),
                    child: const Text('Catat manual'),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: () => _resolve(context, ledger, f),
                    child: const Text('Tandai selesai'),
                  ),
                ]),
              ]);
            },
          );
        },
      ),
    );
  }
}
