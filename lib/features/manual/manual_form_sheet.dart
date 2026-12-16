import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/category_style.dart';
import '../../core/formatters.dart';
import '../../core/limits.dart';
import '../../core/motion.dart';
import '../../core/wib.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../../parsers/bank_parser.dart';

/// Buka form tambah manual; [failure] mengisi awal dari email yang gagal dibaca.
Future<void> showManualForm(BuildContext context, LedgerController ledger,
        {ParseFailure? failure}) =>
    showModalBottomSheet<void>(
      barrierLabel: 'Tutup',
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ManualFormSheet(ledger: ledger, failure: failure),
    );

/// Titik hanya pemisah ribuan, koma desimal.
final _amountFormat = RegExp(r'^(\d{1,3}(\.\d{3})+|\d+)(,\d{1,2})?$');

/// "1.250.000,50" -> 1250000.5. null bila format salah ("1.5"), tidak positif,
/// atau tidak muat di DB.
double? parseAmount(String input) {
  final s = input.trim();
  if (!_amountFormat.hasMatch(s)) return null;
  final v = double.parse(s.replaceAll('.', '').replaceFirst(',', '.'));
  return v > 0 && v < 1e12 ? v : null;
}

class ManualFormSheet extends StatefulWidget {
  const ManualFormSheet({super.key, required this.ledger, this.failure});

  final LedgerController ledger;
  final ParseFailure? failure;

  @override
  State<ManualFormSheet> createState() => _ManualFormSheetState();
}

class _ManualFormSheetState extends State<ManualFormSheet> {
  final _amount = TextEditingController();
  final _merchant = TextEditingController();
  final _note = TextEditingController();
  late Bank _bank = widget.failure?.bank ?? Bank.mandiri;
  TxType _type = TxType.qris;
  String? _categoryId;
  late DateTime _at = widget.failure?.receivedAt ?? widget.ledger.now();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _merchant.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(widget.ledger.now());
    final d = await showDatePicker(
      context: context,
      initialDate: DateUtils.dateOnly(_at).isAfter(today) ? today : _at,
      firstDate: DateTime(2020),
      lastDate: today,
    );
    if (d != null && mounted) {
      setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute));
    }
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
      // Locale id menampilkan jam 24; tanpa ini input ketik menolak 13-23 bila
      // perangkat diatur 12 jam.
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (t != null && mounted) {
      setState(() => _at = DateTime(_at.year, _at.month, _at.day, t.hour, t.minute));
    }
  }

  Future<void> _save(double amount) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String? text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final error = await widget.ledger.addManual(
      ManualEntry(
        bank: _bank,
        type: _type,
        amount: amount,
        occurredAt: _at,
        merchant: text(_merchant),
        categoryId: _categoryId,
        note: text(_note),
        gmailMessageId: widget.failure?.gmailMessageId,
      ),
      failureId: widget.failure?.id,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = parseAmount(_amount.text);
    final failure = widget.failure;
    final future = fromWib(_at).isAfter(fromWib(widget.ledger.now()));
    final secondary = OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(_type == TxType.refund ? 'Tambah refund' : 'Tambah pengeluaran',
              style: theme.textTheme.titleLarge),
          if (failure != null) ...[
            const SizedBox(height: 4),
            Text('Dari email: ${failure.subject}'),
          ],
          const SizedBox(height: 16),
          TextField(
            key: const Key('amount'),
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            style: theme.textTheme.displayMedium,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Nominal',
              prefixText: 'Rp ',
              errorText: _amount.text.isNotEmpty && amount == null
                  ? (_amountFormat.hasMatch(_amount.text.trim()) || !_amount.text.contains('.')
                      ? 'Isi angka lebih dari 0.'
                      : 'Titik hanya untuk ribuan; desimal pakai koma.')
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('merchant'),
            controller: _merchant,
            maxLength: maxMerchant,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Merchant atau penerima'),
          ),
          const SizedBox(height: 12),
          Row(spacing: 12, children: [
            Expanded(
              child: DropdownButtonFormField<Bank>(
                initialValue: _bank,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Bank'),
                items: [
                  for (final b in Bank.values) DropdownMenuItem(value: b, child: Text(b.label))
                ],
                onChanged: (v) => setState(() => _bank = v!),
              ),
            ),
            Expanded(
              child: DropdownButtonFormField<TxType>(
                initialValue: _type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Jenis'),
                items: [
                  for (final t in TxType.values) DropdownMenuItem(value: t, child: Text(t.label))
                ],
                onChanged: (v) => setState(() => _type = v!),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Row(spacing: 12, children: [
            Expanded(
              child: OutlinedButton.icon(
                style: secondary,
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text(Fmt.date(_at)),
              ),
            ),
            Expanded(
              child: OutlinedButton.icon(
                style: secondary,
                onPressed: _pickTime,
                icon: const Icon(Icons.schedule, size: 18),
                label: Text(_at.clock),
              ),
            ),
          ]),
          if (future) ...[
            const SizedBox(height: 8),
            Text('Waktu tidak boleh di masa depan.',
                style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 16),
          Text('Kategori', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          CategoryPicker(
            categories: widget.ledger.categories,
            selected: _categoryId,
            onSelected: (id) => setState(() => _categoryId = id),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLength: maxNote,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Text(error, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 16),
          PressableScale(
            child: FilledButton(
              onPressed: amount == null || future || _saving ? null : () => _save(amount),
              child: Text(_saving ? 'Menyimpan…' : 'Simpan'),
            ),
          ),
        ],
      ),
    );
  }
}
