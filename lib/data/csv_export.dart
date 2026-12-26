/// Ekspor CSV. Fungsi murni, tanpa I/O.
///
/// Format: UTF-8 dengan BOM, pemisah koma, CRLF, kutip RFC 4180, angka polos
/// bertitik desimal. Terbaru dulu.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';

import '../parsers/bank_parser.dart';
import 'dashboard_stats.dart';
import 'models.dart';
import '../core/language.dart';

enum ExportPeriod {
  month,
  year,
  all;

  String get label => switch (this) {
    month => tr('Bulan ini', 'This month'),
    year => tr('Tahun ini', 'This year'),
    all => tr('Semua', 'All'),
  };

  /// [now] dan [at] jam dinding WIB.
  bool includes(DateTime at, DateTime now) => switch (this) {
    month => sameMonth(at, now),
    year => at.year == now.year,
    all => true,
  };

  String fileName(DateTime now) => switch (this) {
    month => 'tally-${DateFormat('yyyy-MM').format(now)}.csv',
    year => 'tally-${now.year}.csv',
    all => tr('tally-semua.csv', 'tally-all.csv'),
  };
}

/// Judul kolom menurut bahasa sekarang. Impor mengenali bahasa berkas dari sini.
List<String> get csvHeader => [
  tr('Tanggal', 'Date'),
  tr('Jam', 'Time'),
  tr('Sumber', 'Source'),
  tr('Jenis', 'Type'),
  tr('Arah', 'Direction'),
  tr('Nama', 'Name'),
  tr('Kategori', 'Category'),
  tr('Nominal', 'Amount'),
  tr('Biaya', 'Fee'),
  tr('Dihitung', 'Counted'),
  tr('Transfer internal', 'Internal transfer'),
  tr('Mata uang asing', 'Foreign currency'),
  tr('No referensi', 'Reference no'),
  tr('Catatan', 'Note'),
  tr('Asal', 'Origin'),
];

/// Nilai tetap di dalam sel, menurut bahasa sekarang.
String get csvOut => tr('Keluar', 'Out');
String get csvIn => tr('Masuk', 'In');
String get csvYes => tr('Ya', 'Yes');
String get csvNo => tr('Tidak', 'No');

/// Baris periode itu, terbaru dulu. [all] harus seluruh riwayat yang sudah lewat
/// `applyTopUps`, agar top-up yang terpakai sama dengan di aplikasi.
List<Txn> exportRows(List<Txn> all, ExportPeriod period, DateTime now) =>
    all.where((t) => period.includes(t.occurredAt, now)).toList()..sort((a, b) {
      final byTime = b.occurredAt.compareTo(a.occurredAt);
      return byTime != 0 ? byTime : b.id.compareTo(a.id);
    });

/// Teks dari luar (merchant, catatan, referensi, nama kategori) tidak boleh
/// dibaca spreadsheet sebagai rumus. Excel berbahasa Indonesia memisah kolom
/// dengan `;` dan tidak mengenali kutip di tengah baris, jadi bagian sesudah
/// `;`, tab, atau baris baru di dalam teks dijaga juga. Petik yang sudah ada di
/// depan pemicu ikut ditambah satu, agar [unguardFormula] tepat membaliknya.
String guardFormula(String text) {
  final inner = text.replaceAllMapped(_innerFormula, (m) => "${m[1]}'");
  return _risky(text) ? "'$inner" : inner;
}

/// Kebalikan [guardFormula], untuk impor.
String unguardFormula(String cell) {
  final rest = cell.startsWith("'") && _risky(cell.substring(1)) ? cell.substring(1) : cell;
  return rest.replaceAllMapped(_guardedInner, (m) => m[1]!);
}

bool _risky(String text) => _leadingBreak.hasMatch(text) || _leadingFormula.hasMatch(text);

const _triggers = r'[=+\-@＝＋－＠]';
const _separator = r'([;\t\r\n][\s"]*)';
final _leadingBreak = RegExp("^'*[\t\r\n]");
final _leadingFormula = RegExp("^[\\s'\u0085]*$_triggers");
final _innerFormula = RegExp("$_separator(?='*$_triggers)");
final _guardedInner = RegExp("$_separator'(?='*$_triggers)");

String _quote(String cell) =>
    cell.contains(RegExp('[",;\t\r\n]')) || cell != cell.trim()
    ? '"${cell.replaceAll('"', '""')}"'
    : cell;

String _text(String? value) => _quote(guardFormula(value ?? ''));

String _number(double value) {
  final s = value.toStringAsFixed(2);
  return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
}

Uint8List buildCsv(List<Txn> rows, List<Category> categories) {
  // Label yang kembar dengan kategori lain ditulis sebagai nama tersimpan, agar
  // impor mengembalikannya ke kategori yang benar.
  final stored = {for (final c in categories) c.name.trim().toLowerCase()};
  // plainLabel: pembeda "(built-in)" tidak pernah masuk berkas.
  final names = {
    for (final c in categories)
      c.id: c.plainLabel != c.name && stored.contains(c.plainLabel.toLowerCase())
          ? c.name
          : c.plainLabel,
  };
  final date = DateFormat('yyyy-MM-dd'), clock = DateFormat('HH:mm');
  final out = StringBuffer('\uFEFF${csvHeader.join(',')}\r\n');
  for (final t in rows) {
    out.write(
      [
        date.format(t.occurredAt),
        clock.format(t.occurredAt),
        _text(t.bank.label),
        _text(t.type.label),
        t.direction == Direction.out ? csvOut : csvIn,
        _text(t.merchant),
        _text(names[t.categoryId]),
        _number(t.amount),
        _number(t.fee),
        // Aturan total yang sama dengan seluruh aplikasi, untuk satu baris.
        _number(netTotal([t])),
        t.isInternal ? csvYes : csvNo,
        _text(t.foreignAmount),
        _text(t.referenceNo),
        _text(t.note),
        t.manual ? 'Manual' : 'Email',
      ].join(','),
    );
    out.write('\r\n');
  }
  return utf8.encode(out.toString());
}
