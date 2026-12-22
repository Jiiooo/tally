import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../data/budget.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import 'budget_section.dart';

Future<void> showBudgetSheet(
  BuildContext context,
  LedgerController ledger,
  Category category, {
  required double current,
  required double previous,
}) => showModalBottomSheet<void>(
  barrierLabel: 'Tutup',
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) =>
      BudgetSheet(ledger: ledger, category: category, current: current, previous: previous),
);

/// Memberi pemisah ribuan selagi angka diketik. Hanya bertindak bila yang diubah
/// angka pada teks yang sudah terkelompok; titik yang diketik sendiri dibiarkan,
/// sehingga "1.5jt" tidak berubah menjadi "15jt".
class ThousandsFormatter extends TextInputFormatter {
  static final _grouped = RegExp(r'^(\d+|\d{1,3}(\.\d{3})+)?$');
  static final _digitsAndDots = RegExp(r'^[\d.]+$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    int dots(String s) => '.'.allMatches(s).length;
    // Teks yang ditempel membawa titiknya sendiri ("1.5"): jangan jadi "15".
    final old = oldValue.selection;
    if (old.isValid) {
      final end = text.length - (oldValue.text.length - old.end);
      if (end > old.start && text.substring(old.start, end).contains('.')) return newValue;
    }
    if (!_grouped.hasMatch(oldValue.text) ||
        !_digitsAndDots.hasMatch(text) ||
        dots(text) > dots(oldValue.text)) {
      return newValue;
    }
    final grouped = text.replaceAll('.', '').replaceAll(RegExp(r'\B(?=(\d{3})+(?!\d))'), '.');
    // Kursor tetap sesudah angka yang sama.
    final cursor = newValue.selection.end.clamp(0, text.length);
    var digits = text.substring(0, cursor).replaceAll('.', '').length;
    var at = 0;
    while (at < grouped.length && digits > 0) {
      if (grouped[at] != '.') digits--;
      at++;
    }
    return TextEditingValue(
      text: grouped,
      selection: TextSelection.collapsed(offset: at),
    );
  }
}

/// Atur, ubah, atau hapus anggaran satu kategori.
class BudgetSheet extends StatefulWidget {
  const BudgetSheet({
    super.key,
    required this.ledger,
    required this.category,
    required this.current,
    required this.previous,
  });

  final LedgerController ledger;
  final Category category;

  /// Pemakaian bulan ini dan bulan lalu, sebagai petunjuk memilih batas.
  final double current, previous;

  @override
  State<BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<BudgetSheet> {
  late final double? _existing = widget.ledger.budgets[widget.category.id];
  late final _amount = TextEditingController(
    text: _existing == null ? '' : Fmt.rupiah(_existing).substring(3),
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// "1,5" + juta -> "1,5jt"; sufiks lama diganti.
  void _suffix(String suffix) {
    final number = _amount.text.trim().replaceFirst(RegExp(r'\s*(rb|ribu|k|jt|juta)$'), '');
    if (number.isEmpty) return;
    final text = '$number$suffix';
    setState(
      () => _amount.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    final text = _amount.text.trim();
    final value = parseBudgetAmount(text);
    final id = widget.category.id;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('Anggaran ${widget.category.name}', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            keepAmounts(
              'Bulan ini ${Fmt.rupiah(widget.current)} · '
              'bulan lalu ${Fmt.rupiah(widget.previous)}',
            ),
            style: muted,
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('budget-amount'),
            controller: _amount,
            autofocus: _existing == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [ThousandsFormatter()],
            style: theme.textTheme.headlineMedium,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Batas per bulan',
              prefixText: 'Rp ',
              // Memperlihatkan arti "1,5jt" sebelum disimpan.
              // Tidak diulang bila kolom sudah berisi angkanya.
              helperText: value == null || text == Fmt.rupiah(value).substring(3)
                  ? null
                  : '= ${Fmt.rupiah(value)}',
              errorText: text.isNotEmpty && value == null
                  ? 'Isi nominal, misalnya 1.500.000, 1,5jt, atau 500rb.'
                  : null,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final (label, suffix) in const [('ribu', 'rb'), ('juta', 'jt')])
                ActionChip(
                  label: Text(label),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onPressed: () => _suffix(suffix),
                ),
            ],
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Text(error, style: TextStyle(color: cs.error)),
          ],
          const SizedBox(height: 16),
          PressableScale(
            child: FilledButton(
              onPressed: value == null || _saving
                  ? null
                  : () => _run(() => widget.ledger.setBudget(id, value)),
              child: Text(_saving ? 'Menyimpan…' : 'Simpan'),
            ),
          ),
          if (_existing != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: cs.error,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _saving ? null : () => _run(() => widget.ledger.removeBudget(id)),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Hapus anggaran'),
            ),
          ],
        ],
      ),
    );
  }
}
