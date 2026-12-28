import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/category_style.dart';
import '../../core/formatters.dart';
import '../../core/limits.dart';
import '../../core/motion.dart';
import '../../core/thousands_formatter.dart';
import '../../core/wib.dart';
import '../../data/ledger_controller.dart';
import '../../data/categorizer.dart';
import '../../data/models.dart';
import '../../parsers/bank_parser.dart';
import '../../parsers/parser_registry.dart';
import '../../quick_entry/quick_text_parser.dart';
import '../../quick_entry/receipt_parser.dart';
import '../categories/category_form.dart';
import 'source_picker.dart';
import '../../core/language.dart';

/// Buka form tambah manual; [failure] mengisi awal dari email yang gagal dibaca,
/// [draft] dari catat cepat (teks, suara, struk). true bila tersimpan.
Future<bool?> showManualForm(
  BuildContext context,
  LedgerController ledger, {
  ParseFailure? failure,
  QuickDraft? draft,
}) => showModalBottomSheet<bool>(
  barrierLabel: tr('Tutup', 'Close'),
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => ManualFormSheet(ledger: ledger, failure: failure, draft: draft),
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
  const ManualFormSheet({super.key, required this.ledger, this.failure, this.draft});

  final LedgerController ledger;
  final ParseFailure? failure;

  /// Isi awal dari catat cepat; sheet menjadi lembar konfirmasi.
  final QuickDraft? draft;

  @override
  State<ManualFormSheet> createState() => _ManualFormSheetState();
}

class _ManualFormSheetState extends State<ManualFormSheet> {
  final _amount = TextEditingController();
  final _merchant = TextEditingController();
  final _note = TextEditingController();

  /// null hanya pada draf catat cepat bersumber tunai (tidak ada di skema), atau tanpa sumber
  /// dan belum ada transaksi: user memilih sendiri, tidak ditebak.
  late Bank? _bank = _initialBank();

  Bank? _initialBank() {
    final d = widget.draft;
    if (d == null) return widget.failure?.bank ?? Bank.mandiri;
    if (d.bank != null) return d.bank;
    // Tanpa sumber: pakai sumber transaksi terbaru; tunai: kosong.
    if (d.source != null) return null;
    return widget.ledger.transactions
        .map((t) => t.bank)
        .where((b) => b != Bank.unknown)
        .firstOrNull;
  }

  late TxType _type = widget.draft == null ? TxType.qris : TxType.other;
  late bool _income = widget.draft?.income ?? false;
  String? _categoryId;
  bool _categoryTouched = false;
  bool _itemsExpanded = false;
  static const _itemsPreview = 3;
  late DateTime _at = widget.draft?.at ?? widget.failure?.receivedAt ?? widget.ledger.now();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final d = widget.draft;
    if (d == null) return;
    if (d.amount != null) _amount.text = _plainAmount(d.amount!);
    _merchant.text = d.merchant ?? '';
    // Tunai tidak ada di daftar sumber dana: simpan di catatan.
    if (d.source != null && d.source!.bank == null) {
      _note.text = 'Via ${d.source!.label}';
    }
    _suggestCategory();
  }

  /// 20000 -> "20.000"; 1250.5 -> "1.250,5": format yang diterima [parseAmount], terbaca sekilas.
  static String _plainAmount(double v) {
    final whole = v.truncate().toString();
    final grouped = whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
    final frac = v - v.truncate();
    if (frac < 0.005) return grouped;
    return '$grouped,${frac.toStringAsFixed(2).substring(2).replaceFirst(RegExp(r'0$'), '')}';
  }

  void _suggestCategory() {
    // Hanya untuk draf catat cepat; form manual biasa tidak menebak kategori.
    if (widget.draft == null || _categoryTouched || _income) return;
    final items = widget.draft!.items;
    // Merchant dulu, lalu nama barang; struk tanpa kata kunci dikenal dianggap belanja.
    final key =
        defaultCategoryKey(_type, _merchant.text, isInternal: false) ??
        defaultCategoryKey(_type, items.map((i) => i.name).join(' '), isInternal: false) ??
        (items.isEmpty ? null : shoppingKey);
    final categories = widget.ledger.categories;
    _categoryId = key == null
        ? null
        : (systemCategory(categories, key) ?? systemCategory(categories, fallbackKey))?.id;
  }

  @override
  void dispose() {
    _amount.dispose();
    _merchant.dispose();
    _note.dispose();
    super.dispose();
  }

  void _choose(String id) => setState(() {
        _categoryId = id;
        _categoryTouched = true;
      });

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
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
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
        bank: _bank!,
        type: _income ? TxType.refund : _type,
        amount: amount,
        occurredAt: _at,
        merchant: text(_merchant),
        categoryId: _categoryId,
        note: buildNote(_note.text, widget.draft?.items ?? const []),
        gmailMessageId: widget.failure?.gmailMessageId,
      ),
      failureId: widget.failure?.id,
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  /// Sumber dana dan jenis: sebaris, atau bertumpuk bila huruf besar agar nama
  /// bank tidak terpotong di tengah kata.
  List<Widget> _sourceAndType(ThemeData theme) {
    // Setengah lebar tidak cukup untuk "Superbank" di layar sempit atau huruf besar.
    final stacked = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.15 ||
        MediaQuery.sizeOf(context).width < 360;
    final source = SourceField(
      selected: _bank,
      used: {for (final t in widget.ledger.transactions) t.bank},
      onSelected: (v) => setState(() => _bank = v),
    );
    final type = _income
        ? null
        : DropdownButtonFormField<TxType>(
            initialValue: _type,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Jenis', 'Type')),
            items: [
              for (final t in TxType.values) DropdownMenuItem(value: t, child: Text(t.label)),
            ],
            onChanged: (v) => setState(() => _type = v!),
          );
    final bank = _bank;
    final note = bank != null && bank.isBank && !bank.emailsRead
        ? Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('Email ${bank.label} belum dibaca Tally. Catat sendiri tiap transaksi.',
                  "Tally doesn't read ${bank.label} emails yet. Add each transaction yourself."),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        : null;
    if (stacked) {
      return [
        source,
        ?note,
        // Jarak lebih: label Jenis yang besar menonjol ke atas isiannya.
        if (type != null) ...[const SizedBox(height: 24), type],
      ];
    }
    return [
      Row(
        spacing: 12,
        children: [
          Expanded(child: source),
          if (type != null) Expanded(child: type),
        ],
      ),
      ?note,
    ];
  }

  /// Mengecil hanya bila huruf sangat besar tidak muat.
  static Widget _oneLine(String text) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(text, softWrap: false));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = parseAmount(_amount.text);
    final failure = widget.failure;
    final draft = widget.draft;
    final future = fromWib(_at).isAfter(fromWib(widget.ledger.now()));
    final secondary = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      padding: const EdgeInsets.symmetric(horizontal: 12),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Text(
            draft != null
                ? tr('Periksa lalu simpan', 'Check, then save')
                : _type == TxType.refund
                ? tr('Tambah refund', 'Add refund')
                : tr('Tambah pengeluaran', 'Add expense'),
            style: theme.textTheme.titleLarge,
          ),
          if (draft != null) ...[
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              style: SegmentedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                selectedBackgroundColor: theme.colorScheme.primaryContainer,
                selectedForegroundColor: theme.colorScheme.onPrimaryContainer,
              ),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, label: Text(tr('Pengeluaran', 'Expense'))),
                ButtonSegment(value: true, label: Text(tr('Pemasukan', 'Money in'))),
              ],
              selected: {_income},
              onSelectionChanged: (v) => setState(() {
                _income = v.first;
                if (_income) {
                  _categoryId = null;
                } else {
                  _categoryTouched = false;
                  _suggestCategory();
                }
              }),
            ),
            if (_income) ...[
              const SizedBox(height: 8),
              Text(
                tr('Pemasukan dicatat sebagai refund: ikut mengurangi total pengeluaran bulan ini.', "Money in is recorded as a refund: it lowers this month's spending total."),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (draft.hint case final hint?) ...[
              const SizedBox(height: 8),
              Text(hint, style: TextStyle(color: theme.colorScheme.secondary)),
            ],
          ],
          if (failure != null) ...[
            const SizedBox(height: 4),
            Text(tr('Dari email: ${failure.displaySubject}', 'From email: ${failure.displaySubject}')),
          ],
          const SizedBox(height: 16),
          TextField(
            key: const Key('amount'),
            controller: _amount,
            autofocus: draft == null || draft.amount == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ThousandsFormatter(),
            ],
            style: theme.textTheme.displayMedium,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: tr('Nominal', 'Amount'),
              prefixText: 'Rp ',
              errorText: _amount.text.isNotEmpty && amount == null
                  ? (_amountFormat.hasMatch(_amount.text.trim()) || !_amount.text.contains('.')
                        ? tr('Isi angka lebih dari 0.', 'Enter a number above 0.')
                        : tr('Titik hanya untuk ribuan; desimal pakai koma.', 'Use dots for thousands only; use a comma for decimals.'))
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('merchant'),
            controller: _merchant,
            maxLength: maxMerchant,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(_suggestCategory),
            decoration: InputDecoration(labelText: tr('Merchant atau penerima', 'Merchant or recipient')),
          ),
          const SizedBox(height: 12),
          ..._sourceAndType(theme),
          if (_bank == null) ...[
            const SizedBox(height: 8),
            Text(
              tr('Pilih sumber dana yang dipakai membayar'
              '${draft?.source == null ? '' : '; ${draft!.source!.label} dicatat di catatan'}.',
                  'Choose what you paid with'
              '${draft?.source == null ? '' : '; ${draft!.source!.label} goes in the note'}.'),
              style: TextStyle(color: theme.colorScheme.secondary),
            ),
          ],
          const SizedBox(height: 12),
          // Tanggal lebih panjang dari jam, jadi dapat ruang lebih; keduanya satu baris.
          Row(
            spacing: 12,
            children: [
              Expanded(
                flex: 3,
                child: OutlinedButton.icon(
                  style: secondary,
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                  label: _oneLine(Fmt.date(_at)),
                ),
              ),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  style: secondary,
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule, size: 18),
                  label: _oneLine(_at.clock),
                ),
              ),
            ],
          ),
          if (future) ...[
            const SizedBox(height: 8),
            Text(
              tr('Waktu tidak boleh di masa depan.', "The time can't be in the future."),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          Text(tr('Kategori', 'Category'), style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          CategoryPicker(
            categories: widget.ledger.categories,
            selected: _categoryId,
            onSelected: _choose,
            onCreate: () async {
              final id = await showNewCategory(context, widget.ledger);
              if (id != null && mounted) _choose(id);
            },
          ),
          if (draft != null && draft.items.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(tr('Rincian struk', 'Receipt details'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            for (final i in _itemsExpanded ? draft.items : draft.items.take(_itemsPreview))
              MergeSemantics(
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(i.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${i.qty} × ${Fmt.rupiah(i.unitPrice)}'),
                  trailing: Text(Fmt.rupiah(i.total), style: theme.textTheme.titleSmall),
                ),
              ),
            if (draft.items.length > _itemsPreview)
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => setState(() => _itemsExpanded = !_itemsExpanded),
                child: Text(
                  _itemsExpanded
                      ? tr('Ringkas rincian', 'Show less')
                      : tr('Tampilkan semua (${draft.items.length} barang)',
                  'Show all (${plural(draft.items.length, 'item')})'),
                ),
              ),
            Text(
              tr('Rincian ikut tersimpan di catatan.', 'The details are saved in the note.'),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLength: maxNote,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: tr('Catatan (opsional)', 'Note (optional)')),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Text(error, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 16),
          PressableScale(
            child: FilledButton(
              onPressed: amount == null || future || _saving || _bank == null
                  ? null
                  : () => _save(amount),
              child: Text(_saving ? tr('Menyimpan…', 'Saving…') : tr('Simpan', 'Save')),
            ),
          ),
        ],
      ),
    );
  }
}
