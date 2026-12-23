import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tally_files/tally_files.dart';

import '../../core/wib.dart';
import '../../data/csv_export.dart';
import '../../data/ledger_repository.dart';
import '../../data/top_up.dart';
import '../../sync/errors.dart';

/// Menyimpan berkas; false bila dibatalkan. Diganti palsu di tes.
typedef SaveFile =
    Future<bool> Function({
      required String name,
      required String mimeType,
      required Uint8List bytes,
    });

const exportEmptyMessage = 'Tidak ada transaksi untuk diekspor di periode ini.';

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
      ..showSnackBar(SnackBar(content: Text('$saved transaksi disimpan ke CSV.')));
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
      final categories = await widget.repository.categories();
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
        'busy' => 'Pemilih berkas masih terbuka. Selesaikan dulu.',
        'no_picker' => 'HP ini tidak punya aplikasi untuk memilih tempat menyimpan.',
        _ => 'Berkas gagal disimpan. Coba lagi, atau pilih tempat lain.',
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
            Semantics(header: true, child: Text('Ekspor ke CSV', style: theme.textTheme.titleLarge)),
            const SizedBox(height: 8),
            const Text('Pilih periode, lalu pilih tempat menyimpan berkasnya.'),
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
              const LinearProgressIndicator(semanticsLabel: 'Menyiapkan data'),
              const SizedBox(height: 8),
              const Text('Menyiapkan data…'),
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
