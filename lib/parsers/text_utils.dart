/// Bantuan baca body email: baris label/nilai, Rupiah, dan tanggal Indonesia.
library;

import 'bank_parser.dart';

/// Body email sebagai daftar "token": satu sel/baris per elemen. Menerima hasil
/// strip HTML maupun plaintext bergaya tabel (`| Label | Nilai |`).
class EmailLines {
  EmailLines(String body) : lines = _split(body);

  final List<String> lines;

  static List<String> _split(String body) {
    final out = <String>[];
    final flat = body
        .replaceAll(RegExp(r'#{2,}'), '\n')
        .replaceAll(RegExp(r'[​‌﻿]'), '');
    for (var line in flat.split(RegExp(r'[\n|]'))) {
      line = line
          .replaceAll(' ', ' ')
          .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .replaceFirst(RegExp(r'^#+\s*'), '');
      final emphasis = RegExp(r'^\*\s*([^*]+?)\s*\*$').firstMatch(line);
      if (emphasis != null) line = emphasis[1]!;
      if (line.isEmpty || RegExp(r'^-{2,}$').hasMatch(line)) continue;
      out.add(line);
    }
    return out;
  }

  /// Nilai untuk label: sel berikutnya, atau sisa baris bila satu baris.
  String? value(String label) {
    final l = label.toLowerCase();
    for (var i = 0; i < lines.length - 1; i++) {
      final s = lines[i].toLowerCase();
      if (s == l || s == '$l:') return lines[i + 1];
    }
    for (final line in lines) {
      final s = line.toLowerCase();
      if (s.startsWith('$l ') || s.startsWith('$l:')) {
        return line.substring(l.length + 1).trim();
      }
    }
    return null;
  }

  bool contains(String text) {
    final t = text.toLowerCase();
    return lines.any((l) => l.toLowerCase().contains(t));
  }
}

/// Baris email untuk format "sel": sel yang isinya hanya ":" dibuang dan ":"
/// di depan nilai dihapus (`Status | : | Successful`).
class Cells {
  Cells(EmailLines body)
      : lines = [
          for (final l in body.lines)
            if (l != ':') l.replaceFirst(RegExp(r'^:\s*'), '')
        ];

  final List<String> lines;

  /// Posisi nilai untuk label pertama di [labels] yang ada. Sel label utuh
  /// (titik dua boleh) lebih dulu; baru `Label: nilai` atau `Label nilai` satu
  /// sel. Bentuk tanpa titik dua hanya diterima bila nilainya cocok [spaced],
  /// agar "Total" tidak membaca "Total Transaksi".
  ({String value, int next})? _find(List<String> labels, RegExp? spaced) {
    for (final label in labels) {
      final l = label.toLowerCase();
      for (var i = 0; i < lines.length - 1; i++) {
        final s = lines[i].toLowerCase();
        if (s == l || s == '$l:' || s == '$l :') return (value: lines[i + 1], next: i + 2);
      }
    }
    for (final label in labels) {
      final l = label.toLowerCase();
      for (var i = 0; i < lines.length; i++) {
        final s = lines[i].toLowerCase();
        if (!s.startsWith(l)) continue;
        final rest = lines[i].substring(l.length);
        final colon = RegExp(r'^\s*:\s*').firstMatch(rest);
        if (colon != null) return (value: rest.substring(colon.end), next: i + 1);
        if (spaced != null && rest.startsWith(' ') && spaced.hasMatch(rest.trim())) {
          return (value: rest.trim(), next: i + 1);
        }
      }
    }
    return null;
  }

  String? value(List<String> labels, {RegExp? spaced}) => _find(labels, spaced)?.value;

  /// Nilai berupa uang (`Rp`, `IDR`, atau angka di awal).
  String? money(List<String> labels) => value(labels, spaced: _moneyStart);

  /// Tanggal dan jam berlabel -> UTC (WIB bila zona tidak disebut). Jam boleh di
  /// sel berikutnya (`05 Mar 2026 | 12:00:37 WIB`).
  DateTime? dateTime(List<String> labels) {
    final found = _find(labels, RegExp(r'^\d'));
    if (found == null) return null;
    var text = found.value;
    if (!RegExp(r'\d[:.]\d{2}').hasMatch(text) &&
        found.next < lines.length &&
        RegExp(r'^\d{1,2}[:.]\d{2}').hasMatch(lines[found.next])) {
      text = '$text ${lines[found.next]}';
    }
    return parseDateTime(text);
  }
}

final _moneyStart = RegExp(r'^(?:Rp|IDR|\d)', caseSensitive: false);

/// Satu teks berisi tanggal lalu jam: `05 Mar 2026 , 12:00 WIB` atau
/// `27-01-2026 00:00:01 WIB` (hari-bulan-tahun).
DateTime? parseDateTime(String text) {
  final numeric = RegExp(r'^\s*(\d{1,2})[-/](\d{1,2})[-/](\d{4})').firstMatch(text);
  if (numeric != null) {
    final month = int.parse(numeric[2]!);
    if (month < 1 || month > 12) return null;
    const names = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    return parseIndonesianDateTime(
        '${numeric[1]} ${names[month - 1]} ${numeric[3]}', text.substring(numeric.end));
  }
  final date = RegExp(r'\d{1,2}[\s-]+[A-Za-z]{3,}[\s-]+\d{4}').firstMatch(text);
  return date == null ? null : parseIndonesianDateTime(date[0], text.substring(date.end));
}

/// Rupiah yang mengisi seluruh sel: `Rp2.000.000,00`, `IDR 70.000`. Dengan
/// [bare] juga angka tanpa "Rp" (`18.000`). Selain itu null.
double? parseRupiahCell(String? text, {bool bare = false}) {
  if (text == null) return null;
  final m = RegExp(r'^(Rp\.?|IDR)?\s*(\d{1,3}(?:\.\d{3})*|\d+)(,\d{1,2})?$', caseSensitive: false)
      .firstMatch(text.trim());
  if (m == null || (m[1] == null && !bare)) return null;
  return double.parse('${m[2]!.replaceAll('.', '')}${(m[3] ?? '').replaceAll(',', '.')}');
}

/// Notasi Inggris dari myBCA: `IDR 1,250,000.00`. Hanya untuk email myBCA;
/// jangan dipakai untuk bank lain (`IDR 1.250` di sana berarti seribu lebih).
double? parseEnglishIdr(String? text) {
  if (text == null) return null;
  final m = RegExp(r'^IDR\s*(\d{1,3}(?:,\d{3})*|\d+)(\.\d{1,2})?$').firstMatch(text.trim());
  return m == null ? null : double.parse('${m[1]!.replaceAll(',', '')}${m[2] ?? ''}');
}

/// Nama pemilik dompet tujuan top-up yang terbaca, atau null untuk nomor telepon
/// dan akun tersamar (`rXXXXn`), yang dianggap dompet sendiri.
String? walletOwnerName(String raw) {
  final s = raw
      .replaceFirst(RegExp(r'^(?:GoPay|GP|OVO|DANA|ShopeePay)-(?:DNID)?\s*', caseSensitive: false), '')
      .trim();
  final handle = RegExp(r'^[^\sX]*X{2,}[^\sX]+$').hasMatch(s);
  final hidden = RegExp(r'^[X*•\s]*$').hasMatch(s);
  return hidden || handle || RegExp(r'\d').hasMatch(s) ? null : s;
}

/// Nama dompet baku (`GoPay`, `OVO`, `DANA`, `ShopeePay`) bila [name] hanya
/// berisi nama itu, boleh ditambah "top up"/"customer"; selain itu null.
String? walletName(String? name) {
  final key = (name ?? '')
      .toLowerCase()
      .replaceAll(RegExp(r'top[\s-]?up|customer'), '')
      .replaceAll(RegExp(r'[\s-]'), '');
  return const {'gopay': 'GoPay', 'ovo': 'OVO', 'dana': 'DANA', 'shopeepay': 'ShopeePay'}[key];
}

/// Baris `Status` di isi email: null bila tidak ada atau berhasil, selain itu
/// hasil yang harus dikembalikan parser.
ParserResult? statusProblem(Cells cells) {
  final status = cells.value(['Status'], spaced: RegExp('.'))?.trim().toLowerCase();
  if (status == null || const {'berhasil', 'sukses', 'successful', 'success'}.contains(status)) {
    return null;
  }
  return saysFailed(status)
      ? const Ignored('transaksi tidak berhasil')
      : const ParseFailed('status tidak dikenal');
}

/// Subjek yang menyatakan transaksi gagal atau batal.
bool saysFailed(String subject) => RegExp(
        r'gagal|(?:tidak|belum) berhasil|ditolak|dibatalkan|\bfailed\b|unsuccessful|declined|rejected|cancell?ed',
        caseSensitive: false)
    .hasMatch(subject);

const _dateLabels = [
  'Tanggal Transaksi',
  'Waktu Transaksi',
  'Transaction Date',
  'Tanggal Pembayaran',
  'Pada Tanggal',
  'Tanggal',
];

/// Isi email memuat tanggal DAN jam transaksi berlabel serta nominal Rupiah
/// berlabel. Dipakai untuk subjek yang belum dikenal: lebih baik masuk
/// "Perlu dicek" daripada hilang diam-diam.
bool looksLikeTransaction(EmailLines body) {
  final combined = body.value('Tgl & Jam Transaksi');
  final cells = Cells(body);
  final at = parseIndonesianDateTime(body.value('Tanggal') ?? combined,
          body.value('Jam') ?? body.value('Waktu') ?? combined?.split(RegExp(r'\d{4} ')).last) ??
      _dateLabels.map((l) => cells.dateTime([l])).nonNulls.firstOrNull;
  if (at == null) return false;
  final label = RegExp(r'^(?:nominal|total|jumlah|sejumlah|amount)\b', caseSensitive: false);
  final lines = cells.lines;
  for (var i = 0; i < lines.length; i++) {
    final found = label.firstMatch(lines[i]);
    if (found == null) continue;
    final next = i + 1 < lines.length ? lines[i + 1] : null;
    final amount = parseRupiah(lines[i]) ??
        parseRupiah(next) ??
        parseEnglishIdr(next) ??
        // "Total Transaksi | 18.000" tanpa "Rp".
        (lines[i].toLowerCase().startsWith('total transaksi')
            ? parseRupiahCell(next, bare: true)
            : null);
    if (amount != null && amount > 0) return true;
  }
  return false;
}

/// Subjek yang menyatakan uang masuk. "... diterima penerima/bank tujuan"
/// adalah uang keluar.
bool saysIncoming(String subject) =>
    !RegExp('penerima|tujuan', caseSensitive: false).hasMatch(subject) &&
    RegExp(r'\bmasuk\b|menerima|(?:uang|dana|transfer)(?: telah)? (?:di)?terima', caseSensitive: false)
        .hasMatch(subject);

/// `Rp 147.000,00`, `Rp37.000`, `IDR 305.146,00` -> angka. Nominal negatif atau
/// pemisah ribuan yang janggal -> null. Nol sah (biaya), parser menolaknya
/// sebagai jumlah transaksi.
double? parseRupiah(String? text) {
  if (text == null) return null;
  final m = RegExp(r'(?<![-−]\s*)(?:Rp|IDR)\.?\s*(\d{1,3}(?:\.\d{3})*|\d+)(,\d{1,2})?(?![.,]?\d)', caseSensitive: false)
      .firstMatch(text);
  if (m == null) return null;
  return double.parse('${m[1]!.replaceAll('.', '')}${(m[2] ?? '').replaceAll(',', '.')}');
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'mei': 5, 'may': 5, 'jun': 6, 'jul': 7,
  'agu': 8, 'agt': 8, 'ags': 8, 'aug': 8, 'sep': 9, 'okt': 10, 'oct': 10,
  'nov': 11, 'nop': 11, 'des': 12, 'dec': 12,
};

/// Tanggal (`10 Des 2026` / `04-Des-2026`) + jam (`19:07:40 WIB`) -> UTC.
/// Zona default WIB (UTC+7).
DateTime? parseIndonesianDateTime(String? date, String? time) {
  if (date == null || time == null) return null;
  final d = RegExp(r'(\d{1,2})[\s-]+([A-Za-z]{3,})[\s-]+(\d{4})').firstMatch(date);
  final t = RegExp(r'(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?\s*(WIB|WITA|WIT)?', caseSensitive: false)
      .firstMatch(time);
  if (d == null || t == null) return null;
  final month = _months[d[2]!.substring(0, 3).toLowerCase()];
  if (month == null) return null;
  final day = int.parse(d[1]!);
  final hour = int.parse(t[1]!);
  final minute = int.parse(t[2]!);
  if (day < 1 || day > 31 || hour > 23 || minute > 59) return null;
  final year = int.parse(d[3]!);
  // 31 Feb dsb. tidak boleh bergeser diam-diam ke bulan berikutnya.
  if (DateTime.utc(year, month, day).day != day) return null;
  final offset = switch (t[4]?.toUpperCase()) { 'WITA' => 8, 'WIT' => 9, _ => 7 };
  return DateTime.utc(year, month, day, hour - offset, minute, int.parse(t[3] ?? '0'));
}
