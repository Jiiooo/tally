/// Pembaca nominal rupiah dari teks bebas (ketikan atau hasil pengenalan suara).
/// Pure Dart, tanpa dependensi Flutter.
library;

/// Satu nominal yang ditemukan di [AmountSpan.start]..[AmountSpan.end] pada teks asal.
class AmountSpan {
  const AmountSpan(this.start, this.end, this.value, {required this.explicit});

  final int start;
  final int end;
  final double value;

  /// true bila ditandai jelas: sufiks (rb, k, jt), awalan "Rp", atau kata bilangan.
  final bool explicit;
}

const _maxAmount = 1e12;
const _minPlain = 100.0;

final _digits = RegExp(
  r'(?<![a-z0-9.,])(rp\.?\s*)?(\d+(?:[.,]\d+)*)(?:\s*(rb|ribu|k|jt|juta)(?![a-z]))?',
  caseSensitive: false,
);

double? _decimal(String s, {required bool hasSuffix}) {
  final dot = s.contains('.'), comma = s.contains(',');
  String normalized;
  if (dot && comma) {
    // Pemisah terakhir adalah desimal, yang lain ribuan.
    final decimalIsComma = s.lastIndexOf(',') > s.lastIndexOf('.');
    normalized = decimalIsComma
        ? s.replaceAll('.', '').replaceFirst(',', '.')
        : s.replaceAll(',', '');
  } else if (dot || comma) {
    final sep = dot ? '.' : ',';
    final parts = s.split(sep);
    final thousands = parts.length > 2 || parts.last.length == 3;
    if (thousands && parts.skip(1).any((p) => p.length != 3)) return null;
    normalized = thousands ? parts.join() : '${parts.first}.${parts.last}';
  } else {
    normalized = s;
  }
  return double.tryParse(normalized);
}

double _multiplier(String? suffix) => switch (suffix?.toLowerCase()) {
  'rb' || 'ribu' || 'k' => 1e3,
  'jt' || 'juta' => 1e6,
  _ => 1,
};

/// Semua nominal angka di [text] ("20rb", "1,5jt", "Rp 20.000", "20000").
/// Angka polos di bawah 100 diabaikan (jumlah porsi, tanggal, jam).
List<AmountSpan> digitAmounts(String text) {
  final out = <AmountSpan>[];
  for (final m in _digits.allMatches(text)) {
    final suffix = m.group(3);
    final prefixed = m.group(1) != null;
    final base = _decimal(m.group(2)!, hasSuffix: suffix != null);
    if (base == null) continue;
    final value = base * _multiplier(suffix);
    final explicit = suffix != null || prefixed;
    if (value <= 0 || value >= _maxAmount) continue;
    if (!explicit && value < _minPlain) continue;
    out.add(AmountSpan(m.start, m.end, value, explicit: explicit));
  }
  return out;
}

const _units = {
  'nol': 0,
  'satu': 1,
  'dua': 2,
  'tiga': 3,
  'empat': 4,
  'lima': 5,
  'enam': 6,
  'tujuh': 7,
  'delapan': 8,
  'sembilan': 9,
};
const _scales = {'ribu', 'juta', 'miliar'};
final _numberWords = {
  ..._units.keys,
  ..._scales,
  'sepuluh',
  'sebelas',
  'belas',
  'puluh',
  'ratus',
  'seratus',
  'seribu',
  'sejuta',
  'setengah',
  'koma',
};

/// Nilai kalimat bilangan Indonesia yang seluruhnya terdiri dari [words], atau null.
double? spokenNumber(List<String> words) {
  var total = 0.0, section = 0.0;
  int? pending; // satuan yang menunggu "puluh"/"ratus"/"belas"/skala
  void flush() {
    if (pending != null) section += pending!;
    pending = null;
  }

  for (final w in words) {
    if (_units.containsKey(w)) {
      flush();
      pending = _units[w];
    } else {
      switch (w) {
        case 'sepuluh':
          flush();
          section += 10;
        case 'sebelas':
          flush();
          section += 11;
        case 'belas':
          if (pending == null) return null;
          section += 10 + pending!;
          pending = null;
        case 'puluh':
          if (pending == null) return null;
          section += pending! * 10;
          pending = null;
        case 'seratus':
          flush();
          section += 100;
        case 'ratus':
          if (pending == null) return null;
          section += pending! * 100;
          pending = null;
        case 'setengah':
          flush();
          section += 0.5;
        case 'seribu':
          flush();
          total += (section == 0 ? 1 : section) * 1e3;
          section = 0;
        case 'sejuta':
          flush();
          total += (section == 0 ? 1 : section) * 1e6;
          section = 0;
        case 'ribu' || 'juta' || 'miliar':
          flush();
          final scale = switch (w) {
            'ribu' => 1e3,
            'juta' => 1e6,
            _ => 1e9,
          };
          total += (section == 0 ? 1 : section) * scale;
          section = 0;
        default:
          return null;
      }
    }
  }
  flush();
  final value = total + section;
  return value > 0 && value < _maxAmount ? value : null;
}

final _word = RegExp(r'[a-zA-Z]+');

/// Nominal yang diucapkan dalam kata ("dua puluh ribu", "satu setengah juta").
/// Hanya barisan kata bilangan yang bernilai minimal 100.
List<AmountSpan> spokenAmounts(String text) {
  final words = [
    for (final m in _word.allMatches(text)) (m.start, m.end, m.group(0)!.toLowerCase()),
  ];
  final out = <AmountSpan>[];
  var i = 0;
  while (i < words.length) {
    if (!_numberWords.contains(words[i].$3)) {
      i++;
      continue;
    }
    var j = i;
    while (j < words.length &&
        _numberWords.contains(words[j].$3) &&
        // Hanya spasi di antara kata, tanpa tanda baca atau angka.
        (j == i || text.substring(words[j - 1].$2, words[j].$1).trim().isEmpty)) {
      j++;
    }
    // Buang ekor yang tidak bisa menutup bilangan (mis. "... setengah").
    var end = j;
    double? value;
    while (end > i) {
      value = spokenNumber([for (var k = i; k < end; k++) words[k].$3]);
      if (value != null) break;
      end--;
    }
    if (value != null && value >= _minPlain) {
      var spanEnd = words[end - 1].$2;
      // "rupiah" langsung setelah bilangan ikut terbuang dari sisa teks.
      if (end < words.length &&
          words[end].$3 == 'rupiah' &&
          text.substring(spanEnd, words[end].$1).trim().isEmpty) {
        spanEnd = words[end].$2;
      }
      out.add(AmountSpan(words[i].$1, spanEnd, value, explicit: true));
    }
    i = j > i ? j : i + 1;
  }
  return out;
}

/// Nominal yang paling mungkin: yang pertama bertanda jelas, bila tidak ada,
/// angka polos terbesar. null bila tidak ada.
AmountSpan? pickAmount(String text) {
  final all = [...digitAmounts(text), ...spokenAmounts(text)]
    ..sort((a, b) => a.start.compareTo(b.start));
  for (final s in all) {
    if (s.explicit) return s;
  }
  if (all.isEmpty) return null;
  return all.reduce((a, b) => b.value > a.value ? b : a);
}

/// Hanya nilainya; lihat [pickAmount].
double? parseSpokenOrTypedAmount(String text) => pickAmount(text)?.value;
