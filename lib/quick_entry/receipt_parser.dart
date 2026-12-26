/// Parser teks hasil OCR struk belanja Indonesia. Pure Dart.
library;

import '../core/limits.dart';
import 'amount_parser.dart';
import 'quick_text_parser.dart';
import '../core/language.dart';

class ReceiptResult {
  const ReceiptResult({
    this.total,
    this.totalIsGuess = false,
    this.merchant,
    this.at,
    this.hasTime = false,
    this.items = const [],
  });

  final double? total;

  /// true bila tidak ada baris TOTAL; angka diambil dari tebakan terbesar.
  final bool totalIsGuess;
  final String? merchant;

  /// Tanggal struk; jam 00:00 bila [hasTime] false.
  final DateTime? at;
  final bool hasTime;
  final List<DraftItem> items;

  QuickDraft toDraft() => QuickDraft(
    amount: total,
    merchant: merchant,
    at: at,
    items: items,
    hint: totalIsGuess && total != null
        ? tr('Baris TOTAL tidak terbaca; ini angka terbesar di struk. Periksa lagi.',
            "Couldn't read the TOTAL line, so this is the largest number on the receipt. Check it.")
        : null,
  );
}

/// Angka di akhir/di mana pun pada baris; harga struk polos boleh di bawah 100.
final _anyNumber = RegExp(r'(?<![A-Za-z0-9.,])(\d+(?:[.,]\d+)*)(?![A-Za-z0-9])');

double? _lineAmount(String s) {
  // Pakai parser nominal; angka polos < 100 diizinkan lewat awalan "Rp".
  final spans = digitAmounts(s);
  if (spans.isEmpty) return null;
  return spans.last.value;
}

/// Semua angka polos pada baris (termasuk kecil), kanan ke kiri tidak dijamin.
List<({int start, int end, double value})> _numbers(String s) {
  final out = <({int start, int end, double value})>[];
  for (final m in _anyNumber.allMatches(s)) {
    final raw = m.group(1)!;
    final spans = digitAmounts(raw);
    final v = spans.isNotEmpty
        ? spans.first.value
        : double.tryParse(raw.replaceAll(RegExp(r'[.,]'), ''));
    if (v != null && v > 0) out.add((start: m.start, end: m.end, value: v));
  }
  return out;
}

String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

final _totalStrong = RegExp(
  r'(grand\s*total|total\s*(bayar|pembayaran|tagihan|belanja|akhir|harga|yang\s*harus)|jumlah\s*(bayar|tagihan)|amount\s*due|total\s*due)',
  caseSensitive: false,
);
final _totalPlain = RegExp(r'(?<![a-z])total(?![a-z])', caseSensitive: false);
final _totalNot = RegExp(
  r'(sub\s*-?\s*total|total\s*(item|qty|barang|diskon|hemat|ppn|pajak|potongan|belanja\s*\d)|jumlah\s*item)',
  caseSensitive: false,
);
final _excluded = RegExp(
  r'(tunai|cash|kembali|kembalian|change|debit|kredit|credit|dibayar|uang|diskon|hemat|ppn|pajak|tax|service|poin|point)',
  caseSensitive: false,
);
final _skipItem = RegExp(
  r'(total|tunai|cash|kembali|change|bayar|ppn|pajak|tax|diskon|service|kasir|cashier|struk|nota|invoice|no\.?\s*\d|tanggal|tgl|telp|tel\b|npwp|terima\s*kasih|thank|jl\.|jalan|wifi|member|poin|point|qris|debit|kredit|subtotal)',
  caseSensitive: false,
);

const _months = {
  'jan': 1,
  'januari': 1,
  'feb': 2,
  'februari': 2,
  'mar': 3,
  'maret': 3,
  'apr': 4,
  'april': 4,
  'mei': 5,
  'may': 5,
  'jun': 6,
  'juni': 6,
  'jul': 7,
  'juli': 7,
  'agu': 8,
  'agt': 8,
  'agus': 8,
  'agustus': 8,
  'aug': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'okt': 10,
  'oct': 10,
  'oktober': 10,
  'nov': 11,
  'november': 11,
  'des': 12,
  'dec': 12,
  'desember': 12,
};

final _numericDate = RegExp(
  r'(?<!\d)(\d{1,2})\s?[/\-.]\s?(\d{1,2})\s?[/\-.]\s?(\d{4}|\d{2})(?!\d)',
);
final _isoDate = RegExp(r'(?<!\d)(\d{4})\s?[/\-.]\s?(\d{1,2})\s?[/\-.]\s?(\d{1,2})(?!\d)');
final _wordDate = RegExp(r'(?<!\d)(\d{1,2})\s+([A-Za-z]{3,9})\.?\s+(\d{4}|\d{2})(?!\d)');
final _time = RegExp(r'(?<!\d)([01]?\d|2[0-3])[:.]([0-5]\d)(?::[0-5]\d)?(?!\d)');

DateTime? _validDate(int y, int m, int d) {
  if (y < 100) y += 2000;
  if (y < 2000 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  final dt = DateTime(y, m, d);
  return dt.month == m && dt.day == d ? dt : null;
}

/// Tanggal dan jam dari seluruh teks; jam dicari di baris yang sama dengan tanggal dulu.
({DateTime at, bool hasTime})? _findDateTime(List<String> lines) {
  for (final line in lines) {
    DateTime? date;
    var m = _numericDate.firstMatch(line);
    if (m != null) {
      date = _validDate(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    }
    if (date == null && (m = _isoDate.firstMatch(line)) != null) {
      date = _validDate(int.parse(m![1]!), int.parse(m[2]!), int.parse(m[3]!));
    }
    if (date == null) {
      for (final w in _wordDate.allMatches(line)) {
        final month = _months[w[2]!.toLowerCase()];
        if (month != null) {
          date = _validDate(int.parse(w[3]!), month, int.parse(w[1]!));
          if (date != null) break;
        }
      }
    }
    if (date == null) continue;
    // Jam: buang tanggal dari baris agar "12.12.26" tidak terbaca sebagai jam.
    final withoutDate = line
        .replaceAll(_numericDate, ' ')
        .replaceAll(_isoDate, ' ')
        .replaceAll(_wordDate, ' ');
    final t = _time.firstMatch(withoutDate);
    if (t == null) return (at: date, hasTime: false);
    return (
      at: DateTime(date.year, date.month, date.day, int.parse(t[1]!), int.parse(t[2]!)),
      hasTime: true,
    );
  }
  return null;
}

({double value, bool guess})? _findTotal(List<String> lines) {
  // tier 2 = kata kunci kuat, 1 = "total" polos; yang terakhir menang dalam tier sama.
  double? best;
  var bestTier = 0;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_totalNot.hasMatch(line)) continue;
    final tier = _totalStrong.hasMatch(line) ? 2 : (_totalPlain.hasMatch(line) ? 1 : 0);
    if (tier == 0 || tier < bestTier) continue;
    // "Total Bayar Tunai" tetap dipakai; baris tunai/kembali murni tidak punya kata total.
    var v = _lineAmount(line);
    if (v == null && i + 1 < lines.length) {
      // OCR sering memisah label dan angka ke baris berikutnya.
      final next = lines[i + 1];
      final stripped = next.replaceAll(RegExp(r'rp\.?|[\s:]', caseSensitive: false), '');
      if (RegExp(r'^[\d.,]+$').hasMatch(stripped)) v = _lineAmount(next);
    }
    if (v != null) {
      best = v;
      bestTier = tier;
    }
  }
  if (best != null) return (value: best, guess: false);
  // Tanpa baris total: angka terbesar di baris yang bukan tunai/kembali/diskon.
  double? max;
  for (final line in lines) {
    if (_excluded.hasMatch(line) || _time.hasMatch(line) && _numericDate.hasMatch(line)) continue;
    final v = _lineAmount(line);
    if (v != null && (max == null || v > max)) max = v;
  }
  return max == null ? null : (value: max, guess: true);
}

String? _findMerchant(List<String> lines) {
  for (final line in lines.take(6)) {
    final s = _clean(line);
    final letters = RegExp(r'[A-Za-z]').allMatches(s).length;
    if (letters < 3) continue;
    if (RegExp(r'\d{4,}').hasMatch(s)) continue; // telepon, NPWP, nomor
    if (RegExp(
      r'(jl\.|jalan|telp|tel\b|npwp|kasir|struk|nota|no\.|tanggal|www\.|\.com)',
      caseSensitive: false,
    ).hasMatch(s)) {
      continue;
    }
    return clip(s, maxMerchant);
  }
  return null;
}

/// "2 x 11.000", "2x", "@ 11.000" di tengah baris.
final _qtyPrefix = RegExp(r'^(\d{1,2})\s*[xX]\s+');
final _qtyInline = RegExp(r'(?<![A-Za-z0-9])(\d{1,2})\s*[xX@]\s*(\d[\d.,]*)?');

List<DraftItem> _findItems(List<String> lines) {
  // Daerah barang berhenti di baris subtotal/total pertama.
  var stop = lines.indexWhere(
    (l) => RegExp(r'(sub\s*-?\s*total|total)', caseSensitive: false).hasMatch(l),
  );
  if (stop < 0) stop = lines.length;
  final items = <DraftItem>[];
  String? pendingName;
  for (final raw in lines.take(stop)) {
    final line = _clean(raw);
    if (line.isEmpty) continue;
    final numbers = _numbers(line);
    final letters = RegExp(r'[A-Za-z]').allMatches(line).length;
    if (letters >= 3 && _skipItem.hasMatch(line)) {
      pendingName = null;
      continue;
    }
    if (_numericDate.hasMatch(line) || _wordDate.hasMatch(line)) {
      pendingName = null;
      continue;
    }
    if (numbers.isEmpty) {
      // Baris nama saja; harga ada di baris berikutnya.
      pendingName = letters >= 3 ? line : null;
      continue;
    }
    final last = numbers.last;
    final price = _lineAmount(line.substring(last.start)) ?? last.value;
    if (price < 100) {
      pendingName = null;
      continue;
    }
    var name = _clean(line.substring(0, last.start))
        .replaceAll(RegExp(r'[Rr][Pp]\.?\s*$'), '')
        .trim();
    var qty = 1;
    final prefix = _qtyPrefix.firstMatch(name);
    if (prefix != null) {
      qty = int.parse(prefix[1]!);
      name = name.substring(prefix.end);
    }
    final inline = _qtyInline.firstMatch(name);
    if (inline != null) {
      qty = int.parse(inline[1]!);
      name = name.replaceRange(inline.start, inline.end, ' ');
    } else if (RegExp(r'\s\d{1,2}$').hasMatch(name) &&
        name.replaceAll(RegExp(r'[^A-Za-z]'), '').length >= 2) {
      // "Roti Coklat 2   44.000": angka kecil di ujung nama adalah qty.
      final m = RegExp(r'\s(\d{1,2})$').firstMatch(name)!;
      qty = int.parse(m[1]!);
      name = name.substring(0, m.start);
    }
    // Harga satuan lalu jumlah di satu baris ("1 x 22.000 22.000"): angka terakhir = jumlah.
    name = _clean(name.replaceAll(RegExp(r'[^\w\s&\-./()+]'), ' '));
    // OCR sering membaca angka 0 sebagai huruf O di ukuran ("60Oml" -> "600ml").
    name = name.replaceAllMapped(RegExp(r'(\d)O(?=\d|ml\b|l\b|g\b|gr\b|kg\b)'), (m) => '${m[1]}0');
    if (name.replaceAll(RegExp(r'[^A-Za-z]'), '').length < 2) {
      // Hanya "qty x harga": pakai nama dari baris sebelumnya.
      if (pendingName == null) continue;
      name = pendingName;
    }
    pendingName = null;
    if (qty < 1) qty = 1;
    items.add(DraftItem(name: clip(name, 80)!, qty: qty, total: price));
  }
  return items;
}

ReceiptResult parseReceipt(String text) {
  final lines = [
    for (final l in text.split(RegExp(r'\r?\n')))
      if (_clean(l).isNotEmpty) _clean(l),
  ];
  final total = _findTotal(lines);
  final when = _findDateTime(lines);
  return ReceiptResult(
    total: total?.value,
    totalIsGuess: total?.guess ?? false,
    merchant: _findMerchant(lines),
    at: when?.at,
    hasTime: when?.hasTime ?? false,
    items: _findItems(lines),
  );
}

/// Format harga satuan di catatan: 22000 -> "22.000".
String _money(double v) {
  final n = v.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < n.length; i++) {
    if (i > 0 && (n.length - i) % 3 == 0) b.write('.');
    b.write(n[i]);
  }
  return b.toString();
}

/// Catatan: teks user lalu "Item: Roti 1×22.000; ...", dipotong ke [maxNote] per
/// item utuh, sisa disebut "+N lainnya". null bila kosong.
String? buildNote(String? userNote, List<DraftItem> items, {int limit = maxNote}) {
  final user = (userNote ?? '').trim();
  if (items.isEmpty) return user.isEmpty ? null : clip(user, limit);
  final head = user.isEmpty ? '' : '$user\n';
  var text = '${head}Item: ';
  final parts = [for (final i in items) '${i.name} ${i.qty}×${_money(i.unitPrice)}'];
  final shown = <String>[];
  for (var n = 0; n < parts.length; n++) {
    final left = parts.length - n - 1;
    final tail = left == 0 ? '' : tr('; +$left lainnya', '; +$left more');
    final candidate = '$text${[...shown, parts[n]].join('; ')}$tail';
    if (candidate.runes.length > limit) break;
    shown.add(parts[n]);
  }
  if (shown.isEmpty) return clip(user.isEmpty ? text.trim() : user, limit);
  final left = parts.length - shown.length;
  return '$text${shown.join('; ')}${left == 0 ? '' : tr('; +$left lainnya', '; +$left more')}';
}
