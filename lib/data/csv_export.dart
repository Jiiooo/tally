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

enum ExportPeriod {
  month('Bulan ini'),
  year('Tahun ini'),
  all('Semua');

  const ExportPeriod(this.label);
  final String label;

  /// [now] dan [at] jam dinding WIB.
  bool includes(DateTime at, DateTime now) => switch (this) {
    month => sameMonth(at, now),
    year => at.year == now.year,
    all => true,
  };

  String fileName(DateTime now) => switch (this) {
    month => 'tally-${DateFormat('yyyy-MM').format(now)}.csv',
    year => 'tally-${now.year}.csv',
    all => 'tally-semua.csv',
  };
}

const csvHeader = [
  'Tanggal',
  'Jam',
  'Sumber',
  'Jenis',
  'Arah',
  'Nama',
  'Kategori',
  'Nominal',
  'Biaya',
  'Dihitung',
  'Transfer internal',
  'Mata uang asing',
  'No referensi',
  'Catatan',
  'Asal',
];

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
/// `;`, tab, atau baris baru di dalam teks dijaga juga.
String guardFormula(String text) {
  final inner = text.replaceAllMapped(_innerFormula, (m) => "${m[1]}'");
  final first = text.trimLeft();
  final risky =
      text.startsWith('\t') ||
      text.startsWith('\r') ||
      text.startsWith('\n') ||
      _leadingFormula.hasMatch(first);
  return risky ? "'$inner" : inner;
}

const _triggers = r'[=+\-@＝＋－＠]';
final _leadingFormula = RegExp('^$_triggers');
final _innerFormula = RegExp('([;\t\r\n][\\s"]*)(?=$_triggers)');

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
  final names = {for (final c in categories) c.id: c.name};
  final date = DateFormat('yyyy-MM-dd'), clock = DateFormat('HH:mm');
  final out = StringBuffer('\uFEFF${csvHeader.join(',')}\r\n');
  for (final t in rows) {
    out.write(
      [
        date.format(t.occurredAt),
        clock.format(t.occurredAt),
        _text(t.bank.label),
        _text(t.type.label),
        t.direction == Direction.out ? 'Keluar' : 'Masuk',
        _text(t.merchant),
        _text(names[t.categoryId]),
        _number(t.amount),
        _number(t.fee),
        // Aturan total yang sama dengan seluruh aplikasi, untuk satu baris.
        _number(netTotal([t])),
        t.isInternal ? 'Ya' : 'Tidak',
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
