/// Bantuan baca body email: baris label/nilai, Rupiah, dan tanggal Indonesia.
library;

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

/// Isi email memuat tanggal DAN jam transaksi berlabel serta nominal Rupiah
/// berlabel. Dipakai untuk subjek yang belum dikenal: lebih baik masuk
/// "Perlu dicek" daripada hilang diam-diam.
bool looksLikeTransaction(EmailLines body) {
  final combined = body.value('Tgl & Jam Transaksi');
  final at = parseIndonesianDateTime(body.value('Tanggal') ?? combined,
      body.value('Jam') ?? body.value('Waktu') ?? combined?.split(RegExp(r'\d{4} ')).last);
  if (at == null) return false;
  final label = RegExp(r'^(?:nominal|total|jumlah)\b', caseSensitive: false);
  final lines = body.lines;
  for (var i = 0; i < lines.length; i++) {
    if (!label.hasMatch(lines[i])) continue;
    final amount =
        parseRupiah(lines[i]) ?? (i + 1 < lines.length ? parseRupiah(lines[i + 1]) : null);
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
