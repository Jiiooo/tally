import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/indonesian_words.dart';

/// Penjaga dua bahasa: teks berbahasa Indonesia di lib/ harus jadi argumen
/// pertama tr(), dan argumen kedua tr() tidak boleh masih Indonesia.

/// Berkas yang isinya kata untuk DIBACA dari masukan, bukan ditampilkan.
const _inputFiles = [
  'lib/parsers/',
  'lib/quick_entry/amount_parser.dart',
  'lib/quick_entry/quick_text_parser.dart',
  'lib/quick_entry/receipt_parser.dart',
];

/// Teks Indonesia yang sah di luar tr(), per berkas.
const _allowed = <String, Set<String>>{
  // Pesan error internal, tidak ditampilkan.
  'lib/auth/session_guard.dart': {'sesi sedang diperbarui'},
  'lib/data/ledger_repository.dart': {'tidak ada transaksi manual yang terhapus'},
  // Nama bagian untuk log, nama kanal, dan error internal.
  'lib/data/ledger_controller.dart': {'anggaran', 'tagihan', 'akun sudah keluar'},
  'lib/background/notices.dart': {'transaksi', 'anggaran', 'tagihan'},
  // Kunci JSON version.json dan nama rute.
  'lib/core/update/update_info.dart': {'versi', 'catatan'},
  'lib/features/guide/guide.dart': {'panduan'},
  'lib/features/dashboard/dashboard_screen.dart': {'tab- ', 'semua'},
  // Kata yang dikenali dari nama merchant.
  'lib/data/categorizer.dart': {'RUMAH MAKAN'},
  // Kunci kolom CSV di dalam kode; judul berkas yang ditulis lewat tr().
  'lib/data/csv_import.dart': {'Tanggal', 'Sumber', 'Nominal', 'Biaya', 'Kategori', 'Nama', 'Mata uang asing', 'Catatan'},
  // Nilai basis data dan nama kategori bawaan (diterjemahkan hanya saat tampil).
  'lib/data/models.dart': {
    'Makan & Minum', 'Belanja', 'Tagihan & Pulsa', 'Hiburan', 'Langganan', 'Lainnya', '(tidak bisa dibaca)', '(tanpa subjek)',
  },
  'lib/sync/sync_service.dart': {'(tidak bisa dibaca)'},
  // Nama tombol di layar Google dan HP: mengikuti bahasa HP, bukan bahasa aplikasi.
  'lib/features/guide/guide_mockups.dart': {'Google belum memverifikasi aplikasi ini', 'Buka Tally (tidak aman)'},
  'lib/features/quick_entry/voice_guide.dart': {'Masukan suara', 'Pengenalan dan Sintesis Ucapan'},
  // Pola akhiran yang dibaca dari isian anggaran.
  'lib/features/budget/budget_sheet.dart': {r'\s*(rb|ribu|k|jt|juta|thousand|million|m)$', r'\s*(rb|ribu|k|jt|juta)$'},
};

/// Pasangan tr() yang memang sama dalam kedua bahasa.
const _sameInBoth = <String>{"'transfer'", "'Data'", "'Bank'"};

typedef Literal = ({int start, int end, String text});

/// Semua literal string di [src]; komentar dilewati, interpolasi jadi spasi.
/// [code] menerima src dengan isi komentar dan string dikosongkan.
List<Literal> literals(String src, StringBuffer code) {
  final found = <Literal>[];
  final blank = src.split('');
  var i = 0;

  void wipe(int from, int to) {
    for (var k = from; k < to; k++) {
      if (blank[k] != '\n') blank[k] = ' ';
    }
  }

  late void Function() string;

  /// Maju satu unsur kode (komentar, string, atau karakter).
  void step() {
    if (src.startsWith('//', i)) {
      final end = src.indexOf('\n', i);
      final to = end < 0 ? src.length : end;
      wipe(i, to);
      i = to;
    } else if (src.startsWith('/*', i)) {
      final to = src.indexOf('*/', i + 2) + 2;
      wipe(i, to);
      i = to;
    } else if (src[i] == "'" || src[i] == '"') {
      string();
    } else {
      i++;
    }
  }

  string = () {
    final start = i;
    final raw = i > 0 && src[i - 1] == 'r';
    final quote = src.startsWith(src[i] * 3, i) ? src[i] * 3 : src[i];
    final text = StringBuffer();
    final inner = <(int, int)>[];
    i += quote.length;
    while (!src.startsWith(quote, i)) {
      if (!raw && src[i] == r'\') {
        text.write(' ');
        i += 2;
      } else if (!raw && src.startsWith(r'${', i)) {
        final from = i += 2;
        for (var depth = 1; depth > 0;) {
          if (src[i] == '{') depth++;
          if (src[i] == '}') depth--;
          if (depth > 0) {
            step();
          } else {
            i++;
          }
        }
        inner.add((from, i - 1));
        text.write(' ');
      } else if (!raw && src[i] == r'$') {
        i++;
        while (RegExp(r'\w').hasMatch(src[i])) {
          i++;
        }
        text.write(' ');
      } else {
        text.write(src[i++]);
      }
    }
    i += quote.length;
    found.add((start: start, end: i, text: text.toString()));
    // Isi interpolasi tetap terbaca sebagai kode; sisanya dikosongkan.
    var from = start + quote.length;
    for (final (a, b) in inner) {
      wipe(from, a);
      from = b;
    }
    wipe(from, i - quote.length);
  };

  while (i < src.length) {
    step();
  }
  code.write(blank.join());
  return found;
}

/// Rentang argumen tiap pemanggilan tr() di [code] yang sudah dikosongkan.
List<List<(int, int)>> trCalls(String code) {
  final calls = <List<(int, int)>>[];
  for (final match in RegExp(r'(?<![\w.])tr\(').allMatches(code)) {
    final args = <(int, int)>[];
    var from = match.end;
    var depth = 0;
    for (var i = from; i < code.length; i++) {
      final c = code[i];
      if ('([{'.contains(c)) depth++;
      if (')]}'.contains(c)) depth--;
      if (depth < 0 || (depth == 0 && c == ',')) {
        if (code.substring(from, i).trim().isNotEmpty) args.add((from, i));
        from = i + 1;
        if (depth < 0) break;
      }
    }
    // Deklarasi tr(String id, String en) bukan pemanggilan.
    if (!code.substring(match.end).startsWith('String ')) calls.add(args);
  }
  return calls;
}

void main() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .map((f) => (path: f.path.replaceAll(r'\', '/'), file: f))
      .where((f) => f.path.endsWith('.dart') && !_inputFiles.any(f.path.startsWith))
      .toList();

  test('pemindai mengenali literal, komentar, dan tr()', () {
    final code = StringBuffer();
    final found = literals(
        "// 'x'\nfinal a = tr('satu \${n > 0 ? 'dua' : ''}', 'one'); /* 'y' */", code);
    expect([for (final l in found) l.text], ['dua', '', 'satu  ', 'one']);
    expect(trCalls(code.toString()).single, hasLength(2));
  });

  test('tidak ada teks Indonesia di luar argumen pertama tr()', () {
    final problems = <String>[];
    for (final (:path, :file) in files) {
      final src = file.readAsStringSync();
      final code = StringBuffer();
      final found = literals(src, code);
      final calls = trCalls(code.toString());
      for (final l in found) {
        if (calls.any((c) => c.isNotEmpty && l.start >= c.first.$1 && l.end <= c.first.$2)) continue;
        if (!indonesianWords.hasMatch(l.text) || (_allowed[path]?.contains(l.text) ?? false)) continue;
        final lineStart = src.lastIndexOf('\n', l.start) + 1;
        final before = src.substring(lineStart, l.start);
        if (RegExp(r'^\s*(import|export|part)\b').hasMatch(before) || before.contains('debugPrint(')) continue;
        problems.add('$path:${'\n'.allMatches(src.substring(0, l.start)).length + 1} ${l.text}');
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('tiap tr() punya dua teks yang tidak kosong dan berbeda', () {
    final problems = <String>[];
    for (final (:path, :file) in files) {
      final src = file.readAsStringSync();
      final code = StringBuffer();
      literals(src, code);
      for (final call in trCalls(code.toString())) {
        if (call.length != 2) continue;
        final texts = [
          for (final (from, to) in call) src.substring(from, to).trim(),
        ];
        final empty = texts.any((t) => t == "''" || t == '""');
        if ((empty || texts[0] == texts[1]) && !_sameInBoth.contains(texts[0])) {
          problems.add('$path: ${texts.join(' | ')}');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
