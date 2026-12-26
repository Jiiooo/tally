import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tally_files/tally_files.dart';

import '../../core/wib.dart';
import '../../data/models.dart';
import '../../data/csv_export.dart';
import '../../data/ledger_repository.dart';
import '../../data/top_up.dart';
import '../../sync/errors.dart';
import '../../core/language.dart';

/// Menyimpan berkas; false bila dibatalkan. Diganti palsu di tes.
typedef SaveFile =
    Future<bool> Function({
      required String name,
      required String mimeType,
      required Uint8List bytes,
    });

String get exportEmptyMessage => tr('Tidak ada transaksi untuk diekspor di periode ini.',
    'No transactions to export for this period.');

/// Lembar pilih periode. Data dibaca ulang dari server, bukan dari layar.
Future<void> openExport(
  BuildContext context,
  LedgerRepository repository, {
  SaveFile save = TallyFiles.save,
  DateTime Function()? now,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) =>
        _ExportSheet(repository: repository, save: save, now: now ?? () => toWib(DateTime.now())),
  );
  if (saved != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('$saved transaksi disimpan ke CSV.', '${plural(saved, 'transaction')} saved to CSV.'))));
  }
}

class _ExportSheet extends StatefulWidget {
  const _ExportSheet({required this.repository, required this.save, required this.now});

  final LedgerRepository repository;
  final SaveFile save;
  final DateTime Function() now;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  ExportPeriod? _busy;
  String? _message;

  /// Lembar yang sedang menutup masih `mounted`; yang dicek rutenya.
  bool get _open => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  Future<void> _export(ExportPeriod period) async {
    setState(() {
      _busy = period;
      _message = null;
    });
    String? message;
    try {
      final all = await widget.repository.transactions();
      final categories = markBuiltInTwins(await widget.repository.categories());
      if (!_open) return;
      final now = widget.now();
      // Top-up dihitung pada seluruh riwayat, baru disaring per periode.
      final rows = exportRows(applyTopUps(all), period, now);
      if (rows.isEmpty) {
        message = exportEmptyMessage;
      } else {
        final saved = await widget.save(
          name: period.fileName(now),
          mimeType: 'text/csv',
          bytes: buildCsv(rows, categories),
        );
        if (saved && mounted && _open) return Navigator.of(context).pop(rows.length);
      }
    } on PlatformException catch (e) {
      message = switch (e.code) {
        'busy' => tr('Pemilih berkas masih terbuka. Selesaikan dulu.', 'The file picker is still open. Finish there first.'),
        'no_picker' => tr('HP ini tidak punya aplikasi untuk memilih tempat menyimpan.', 'This phone has no app for choosing where to save.'),
        _ => tr('Berkas gagal disimpan. Coba lagi, atau pilih tempat lain.', "Couldn't save the file. Try again or pick another place."),
      };
    } catch (e) {
      message = describeError(e);
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text(tr('Ekspor ke CSV', 'Export to CSV'), style: theme.textTheme.titleLarge)),
            const SizedBox(height: 8),
            Text(tr('Pilih periode, lalu pilih tempat menyimpan berkasnya.', 'Choose a period, then choose where to save the file.')),
            const SizedBox(height: 16),
            for (final period in ExportPeriod.values) ...[
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _busy == null ? () => _export(period) : null,
                child: Text(period.label),
              ),
              const SizedBox(height: 8),
            ],
            if (_busy != null) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(semanticsLabel: tr('Menyiapkan data', 'Preparing data')),
              const SizedBox(height: 8),
              Text(tr('Menyiapkan data…', 'Preparing data…')),
            ],
            if (_message != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  _message!,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.secondary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
