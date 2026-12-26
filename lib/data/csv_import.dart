/// Impor kembali berkas "Ekspor ke CSV". Fungsi murni, tanpa I/O.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../core/limits.dart';
import '../parsers/bank_parser.dart';
import 'categorizer.dart';
import 'csv_export.dart';
import 'models.dart';
import '../core/language.dart';

const maxImportBytes = 5 * 1024 * 1024;
const maxImportRows = 10000;

/// Sama dengan batas baris kategori per akun (migrasi 0500).
const maxCategories = 100;

String get notTallyFileMessage => tr('Ini bukan berkas ekspor Tally, atau sudah diubah aplikasi lain. '
    'Pakai berkas asli dari Ekspor ke CSV.',
    "This isn't a Tally export, or another app changed it. Use the original file from Export to CSV.");
String get emptyFileMessage => tr('Berkas ini tidak berisi transaksi.',
    "This file has no transactions.");
String get fileTooLargeMessage => tr('Berkas ini terlalu besar. Paling besar 5 MB.',
    "This file is too large. 5 MB at most.");
String get tooManyRowsMessage => tr('Berkas ini terlalu panjang. Paling banyak 10.000 transaksi.',
    "This file is too long. 10,000 transactions at most.");

/// Berkas ditolak seluruhnya; [message] kalimat tetap untuk UI.
class CsvImportError implements Exception {
  const CsvImportError(this.message);
  final String message;
}

/// Satu baris berkas yang lolos pemeriksaan. [occurredAt] jam dinding WIB.
class ImportRow {
  const ImportRow({
    required this.bank,
    required this.type,
    required this.amount,
    required this.occurredAt,
    this.fee = 0,
    this.direction = Direction.out,
    this.isInternal = false,
    this.merchant,
    this.categoryName,
    this.foreignAmount,
    this.referenceNo,
    this.note,
  });

  final Bank bank;
  final TxType type;
  final double amount;
  final double fee;
  final Direction direction;
  final bool isInternal;
  final DateTime occurredAt;
  final String? merchant;

  /// Sudah dirapikan, belum dipotong; null = kosong.
  final String? categoryName;
  final String? foreignAmount;
  final String? referenceNo;
  final String? note;
}

typedef ParsedCsv = ({List<ImportRow> rows, int unreadable});

/// Baris RFC 4180 (CRLF atau LF; baris baru di dalam kutip dipertahankan).
/// Null bila kutipnya rusak.
List<List<String>>? _records(String text) {
  final out = <List<String>>[];
  var record = <String>[];
  final cell = StringBuffer();
  var i = 0;
  while (i < text.length) {
    if (text[i] == '"') {
      // Sel berkutip: sampai kutip tunggal penutup.
      i++;
      while (true) {
        final at = text.indexOf('"', i);
        if (at < 0) return null;
        cell.write(text.substring(i, at));
        i = at + 1;
        if (i < text.length && text[i] == '"') {
          cell.write('"');
          i++;
        } else {
          break;
        }
      }
      if (i < text.length && !',\r\n'.contains(text[i])) return null;
    } else {
      final start = i;
      while (i < text.length && text[i] != ',' && text[i] != '\n' && !text.startsWith('\r\n', i)) {
        i++;
      }
      cell.write(text.substring(start, i));
    }
    record.add(cell.toString());
    cell.clear();
    // Baris kosong (misalnya di ujung berkas) bukan transaksi.
    void end() {
      if (record.length > 1 || record.single.isNotEmpty) out.add(record);
    }

    if (i >= text.length) break;
    if (text[i] == ',') {
      i++;
      // Koma di ujung berkas: masih ada satu sel kosong.
      if (i >= text.length) record.add('');
      continue;
    }
    i += text[i] == '\r' ? 2 : 1;
    end();
    // Jangan memuat seluruh berkas raksasa hanya untuk ditolak.
    if (out.length > maxImportRows + 1) return out;
    record = [];
  }
  if (record.isNotEmpty && (record.length > 1 || record.single.isNotEmpty)) out.add(record);
  return out;
}

final _date = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
final _time = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$');
// numeric(14,2): paling banyak 12 angka di depan titik.
final _number = RegExp(r'^\d{1,12}(\.\d{1,2})?$');

/// Kata-kata satu bahasa di berkas ekspor.
typedef _Words = ({
  List<String> header,
  Map<String, Bank> banks,
  Map<String, TxType> types,
  Map<String, Direction> directions,
  Map<String, bool> yesNo,
});

_Words _words(AppLanguage language) => inLanguage(language, () => (
      header: csvHeader,
      banks: {for (final b in Bank.selectable) b.label: b},
      types: {for (final t in TxType.values) t.label: t},
      directions: {csvOut: Direction.out, csvIn: Direction.inbound},
      yesNo: {csvYes: true, csvNo: false},
    ));

/// Null bila baris tidak sah. [latest] = tanggal WIB paling akhir yang diterima.
ImportRow? _row(List<String> cells, DateTime latest, _Words words) {
  // Kolom dibaca lewat nama Indonesianya, apa pun bahasa berkasnya.
  final columns = inLanguage(AppLanguage.id, () => csvHeader);
  if (cells.length != columns.length) return null;
  final c = {for (var i = 0; i < cells.length; i++) columns[i]: cells[i]};
  final date = _date.firstMatch(c['Tanggal']!), time = _time.firstMatch(c['Jam']!);
  final bank = words.banks[c['Sumber']], type = words.types[c['Jenis']];
  final direction = words.directions[c['Arah']], internal = words.yesNo[c['Transfer internal']];
  final amount = c['Nominal']!, fee = c['Biaya']!;
  if (date == null || time == null || bank == null || type == null) return null;
  if (direction == null || internal == null) return null;
  if (!_number.hasMatch(amount) || !_number.hasMatch(fee)) return null;
  // Aturan database: refund persis bila uangnya masuk.
  if ((type == TxType.refund) != (direction == Direction.inbound)) return null;

  final year = int.parse(date[1]!), month = int.parse(date[2]!), day = int.parse(date[3]!);
  final at = DateTime.utc(year, month, day, int.parse(time[1]!), int.parse(time[2]!));
  if (at.month != month || at.day != day || year < 2000) return null;
  if (DateTime.utc(year, month, day).isAfter(latest)) return null;

  // Dipotong dulu: regex penjaga rumus lambat pada sel raksasa berisi baris
  // baru. Tiga kali batas menyisakan ruang untuk petik penjaganya.
  String cell(String column, int max) => unguardFormula(clip(c[column]!, max * 3)!);

  String? text(String column, int max) {
    // Postgres menolak NUL; satu baris begitu tidak boleh menggagalkan satu batch.
    final value = cell(column, max).replaceAll('\u0000', '');
    return value.isEmpty ? null : clip(value, max);
  }

  final category = cell('Kategori', 200).replaceAll('\u0000', '').trim();
  return ImportRow(
    bank: bank,
    type: type,
    amount: double.parse(amount),
    fee: double.parse(fee),
    direction: direction,
    isInternal: internal,
    occurredAt: at,
    merchant: text('Nama', maxMerchant),
    categoryName: category.isEmpty ? null : category,
    foreignAmount: text('Mata uang asing', maxForeignAmount),
    referenceNo: text('No referensi', maxReferenceNo),
    note: text('Catatan', maxNote),
  );
}

/// [now] jam dinding WIB. Melempar [CsvImportError].
ParsedCsv parseCsv(Uint8List bytes, DateTime now) {
  if (bytes.length > maxImportBytes) throw CsvImportError(fileTooLargeMessage);
  final String text;
  try {
    // Utf8Decoder membuang BOM sendiri.
    text = utf8.decode(bytes);
  } on FormatException {
    throw CsvImportError(notTallyFileMessage);
  }
  final records = _records(text);
  if (records == null || records.isEmpty) throw CsvImportError(notTallyFileMessage);
  // Berkas bahasa mana pun diterima, apa pun bahasa aplikasi sekarang.
  final words = AppLanguage.values
      .map(_words)
      .where((w) => records.first.join(',') == w.header.join(','))
      .firstOrNull;
  if (words == null) throw CsvImportError(notTallyFileMessage);
  final data = records.sublist(1);
  if (data.length > maxImportRows) throw CsvImportError(tooManyRowsMessage);
  if (data.isEmpty) throw CsvImportError(emptyFileMessage);
  final latest = DateTime.utc(now.year, now.month, now.day + 1);
  final rows = <ImportRow>[for (final r in data) ?_row(r, latest, words)];
  return (rows: rows, unreadable: data.length - rows.length);
}

/// Yang akan ditulis. [rows] sudah tanpa yang ada di Tally.
class ImportPlan {
  const ImportPlan({
    required this.rows,
    required this.present,
    required this.unreadable,
    required this.newCategories,
    required this.categoriesFull,
  });

  final List<ImportRow> rows;
  final int present;
  final int unreadable;

  /// Nama kategori yang akan dibuat, masing-masing sekali.
  final List<String> newCategories;

  /// true bila sebagian nama baru tidak muat (masuk "Lainnya").
  final bool categoriesFull;

  DateTime? get first =>
      rows.isEmpty ? null : rows.map((r) => r.occurredAt).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime? get last =>
      rows.isEmpty ? null : rows.map((r) => r.occurredAt).reduce((a, b) => a.isAfter(b) ? a : b);
}

String _fold(String name) => name.trim().toLowerCase();

/// Nama kategori baru: dipotong ke batas aplikasi.
String newCategoryName(String name) => clip(name, maxCategoryName)!.trim();

/// Kategori yang sudah ada untuk [name]: nama utuh dulu, lalu nama yang dipotong
/// (kategori yang dibuat impor sebelumnya).
Category? matchCategory(Iterable<Category> categories, String name) {
  // Nama tersimpan didahulukan dari label Inggris kategori bawaan.
  for (final names in [(Category c) => [c.name], (Category c) => c.allNames]) {
    for (final wanted in [_fold(name), _fold(newCategoryName(name))]) {
      for (final c in categories) {
        if (names(c).any((n) => _fold(n) == wanted)) return c;
      }
    }
  }
  // Label Inggris kategori bawaan yang sejak ekspor sudah diganti namanya.
  for (final MapEntry(key: key, value: names) in systemCategoryNames.entries) {
    if (_fold(names.en) == _fold(name)) return systemCategory(categories, key);
  }
  return null;
}

int _cents(double value) => (value * 100).round();

String _minute(DateTime at) => '${at.year}-${at.month}-${at.day} ${at.hour}:${at.minute}';

/// Membandingkan sebagai himpunan ganda: tiap transaksi yang ada hanya bisa
/// membatalkan satu baris berkas. Nomor referensi dulu, lalu sisanya per menit.
ImportPlan planImport(ParsedCsv parsed, List<Txn> existing, List<Category> categories) {
  Object? byReference(Bank bank, double amount, String? reference) =>
      reference == null || reference.isEmpty ? null : (bank, _cents(amount), reference);
  Object byMinute(Bank bank, Direction direction, TxType type, double amount, DateTime at) =>
      (bank, direction, type, _cents(amount), _minute(at));

  final used = <String>{};
  var rows = parsed.rows;
  void cancel(Object? Function(Txn) keyOfTxn, Object? Function(ImportRow) keyOfRow) {
    final pool = <Object, List<String>>{};
    for (final t in existing) {
      if (used.contains(t.id)) continue;
      if (keyOfTxn(t) case final key?) (pool[key] ??= []).add(t.id);
    }
    rows = [
      for (final r in rows)
        if (!_take(pool, keyOfRow(r), used)) r,
    ];
  }

  cancel(
    (t) => byReference(t.bank, t.amount, t.referenceNo),
    (r) => byReference(r.bank, r.amount, r.referenceNo),
  );
  cancel(
    (t) => byMinute(t.bank, t.direction, t.type, t.amount, t.occurredAt),
    (r) => byMinute(r.bank, r.direction, r.type, r.amount, r.occurredAt),
  );

  final names = <String, String>{};
  for (final r in rows) {
    final name = r.categoryName;
    if (name == null || matchCategory(categories, name) != null) continue;
    final cut = newCategoryName(name);
    names.putIfAbsent(_fold(cut), () => cut);
  }
  final room = (maxCategories - categories.length).clamp(0, names.length);
  return ImportPlan(
    rows: rows,
    present: parsed.rows.length - rows.length,
    unreadable: parsed.unreadable,
    newCategories: names.values.take(room).toList(),
    categoriesFull: room < names.length,
  );
}

bool _take(Map<Object, List<String>> pool, Object? key, Set<String> used) {
  final ids = key == null ? null : pool[key];
  if (ids == null || ids.isEmpty) return false;
  used.add(ids.removeLast());
  return true;
}

/// Baris siap disimpan, dengan kategori yang sudah ditentukan.
typedef ImportedTxn = ({ImportRow row, String? categoryId, String categorySource});

/// [categories] sudah berisi kategori baru. Tanpa kategori: "Lainnya".
List<ImportedTxn> assignImportCategories(List<ImportRow> rows, List<Category> categories) {
  final fallback = systemCategory(categories, fallbackKey);
  return [
    for (final row in rows)
      () {
        final found = row.categoryName == null
            ? null
            : matchCategory(categories, row.categoryName!);
        final category = found ?? fallback;
        return (
          row: row,
          categoryId: category?.id,
          categorySource: category == null || category.isFallback ? 'auto' : 'manual',
        );
      }(),
  ];
}
