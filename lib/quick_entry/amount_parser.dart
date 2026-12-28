/// Pembaca nominal rupiah dari teks bebas (ketikan atau hasil pengenalan suara).
/// Pure Dart, tanpa dependensi Flutter.
library;

import 'quick_text_parser.dart' show isSourceOrConnector;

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

RegExp _amountPattern(String suffixes) => RegExp(
  r'(?<![a-z0-9.,])(rp\.?\s*)?(\d+(?:[.,]\d+)*)(?:\s*(' '$suffixes' r')(?![a-z]))?',
  caseSensitive: false,
);

final _digits = _amountPattern('rb|ribu|k|jt|juta');

/// "m" berarti juta hanya dalam bahasa Inggris; dalam bahasa Indonesia bisa
/// berarti miliar, jadi tetap diabaikan.
final _digitsEnglish = _amountPattern(
  // "m" hanya bila menempel pada angka: "cable 3 m" itu meter.
  r'rb|ribu|k|jt|juta|thousand|million|(?<=\d)m',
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
  'rb' || 'ribu' || 'k' || 'thousand' => 1e3,
  'jt' || 'juta' || 'million' || 'm' => 1e6,
  _ => 1,
};

/// Semua nominal angka di [text] ("20rb", "1,5jt", "Rp 20.000", "20000").
/// Angka polos di bawah 100 diabaikan (jumlah porsi, tanggal, jam).
/// [english] menambah sufiks "thousand", "million", dan "m".
List<AmountSpan> digitAmounts(String text, {bool english = false}) {
  final out = <AmountSpan>[];
  for (final m in (english ? _digitsEnglish : _digits).allMatches(text)) {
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

const _englishUnits = {
  'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6,
  'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12,
  'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16,
  'seventeen': 17, 'eighteen': 18, 'nineteen': 19,
};
const _englishTens = {
  'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60,
  'seventy': 70, 'eighty': 80, 'ninety': 90,
};
const _englishScales = {'thousand': 1e3, 'million': 1e6};
final _englishNumberWords = {
  ..._englishUnits.keys,
  ..._englishTens.keys,
  ..._englishScales.keys,
  'hundred',
  'and',
  'a',
  'half',
  'point',
};

/// Seperti [spokenNumber] untuk bilangan Inggris: "one hundred and fifty
/// thousand", "one point five million", "half a million".
double? spokenEnglishNumber(List<String> words) {
  var total = 0.0, section = 0.0, lastScale = 0.0;
  String at(int i) => i < words.length ? words[i] : '';
  bool scale(String w) => w == 'hundred' || _englishScales.containsKey(w);
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (int.tryParse(w) case final digits? when at(i + 1) == 'hundred') {
      // "5 hundred thousand", "15 hundred".
      if (section % 100 != 0) return null;
      section += digits;
    } else if (_englishUnits[w] case final unit?) {
      final rest = section % 100;
      // "five five" atau "twelve three" bukan satu bilangan.
      if (rest != 0 && (rest < 20 || rest % 10 != 0 || unit > 9)) return null;
      section += unit;
    } else if (_englishTens[w] case final ten?) {
      if (section % 100 != 0) return null;
      section += ten;
    } else if (_englishScales[w] case final value?) {
      // Tanpa bilangan atau "a" di depannya itu nama ("Million Coffee").
      if (section == 0) return null;
      total += section * value;
      lastScale = value;
      section = 0;
    } else if (w == 'hundred') {
      if (section == 0) return null;
      section *= 100;
    } else if (w == 'half') {
      section += 0.5;
      // "half a million": "a" sesudahnya tidak menambah apa pun.
      if (at(i + 1) == 'a') i++;
    } else if (w == 'a' && (scale(at(i + 1)) || at(i + 1) == 'half')) {
      if (at(i + 1) != 'half') section += 1;
    } else if (w == 'point') {
      var place = 0.1;
      var digits = 0;
      while ((_englishUnits[at(i + 1)] ?? 10) < 10) {
        section += _englishUnits[words[++i]]! * place;
        place /= 10;
        digits++;
      }
      if (digits == 0) return null;
    } else if (w == 'and' && (total > 0 || section > 0) && i + 1 < words.length) {
      continue;
    } else {
      return null;
    }
  }
  // "a million and a half" = satu setengah juta.
  if (section == 0.5 && total > 0) section = lastScale / 2;
  final value = total + section;
  return value > 0 && value < _maxAmount ? value : null;
}

final _word = RegExp(r'[a-zA-Z]+');

/// Seperti [_word], ditambah angka satu atau dua digit tepat sebelum "hundred".
final _wordEnglish = RegExp(
  r'[a-z]+|(?<![a-z0-9.,])\d{1,2}(?=\s*hundred(?![a-z]))',
  caseSensitive: false,
);

/// Nominal yang diucapkan dalam kata ("dua puluh ribu", "satu setengah juta").
/// Hanya barisan kata bilangan yang bernilai minimal 100.
/// [english] juga membaca bilangan Inggris.
List<AmountSpan> spokenAmounts(String text, {bool english = false}) => [
  ..._spoken(text, _numberWords, spokenNumber),
  if (english) ..._spoken(text, _englishNumberWords, spokenEnglishNumber, _wordEnglish),
];

List<AmountSpan> _spoken(
  String text,
  Set<String> numberWords,
  double? Function(List<String>) parse, [
  RegExp? pattern,
]) {
  final words = [
    for (final m in (pattern ?? _word).allMatches(text))
      (m.start, m.end, m.group(0)!.toLowerCase()),
  ];
  // Pola Inggris hanya meloloskan angka yang berada sebelum "hundred".
  bool isNumber(String w) => numberWords.contains(w) || int.tryParse(w) != null;
  final out = <AmountSpan>[];
  var i = 0;
  while (i < words.length) {
    if (!isNumber(words[i].$3) || words[i].$3 == 'and' || words[i].$3 == 'point') {
      i++;
      continue;
    }
    var j = i;
    while (j < words.length &&
        isNumber(words[j].$3) &&
        // Hanya spasi di antara kata, tanpa tanda baca atau angka.
        (j == i || text.substring(words[j - 1].$2, words[j].$1).trim().isEmpty)) {
      j++;
    }
    // Buang ekor yang tidak bisa menutup bilangan (mis. "... setengah").
    var end = j;
    double? value;
    while (end > i) {
      value = parse([for (var k = i; k < end; k++) words[k].$3]);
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

final _trailingScale = RegExp(
  r'(?<![a-z])(rb|ribu|seribu|k|thousand|jt|juta|sejuta|million|m|miliar)(\s*rupiah)?$',
  caseSensitive: false,
);

/// Skala yang menutup [amount] ("2 juta" -> 1e6), atau null bila tidak ditutup skala.
double? _scaleOf(String text, AmountSpan amount) {
  final word = _trailingScale.firstMatch(text.substring(amount.start, amount.end))?.group(1);
  return switch (word?.toLowerCase()) {
    null => null,
    'rb' || 'ribu' || 'seribu' || 'k' || 'thousand' => 1e3,
    'miliar' => 1e9,
    _ => 1e6,
  };
}

final _gap = RegExp(r'\s+');
final _gapEnglish = RegExp(r'\s+(and\s+)?', caseSensitive: false);
final _bareTail = RegExp(r'([1-9]\d\d)(\s+rupiah)?$', caseSensitive: false);
final _bareScale = RegExp(r'(ribu|juta|miliar)(?![a-z])', caseSensitive: false);

/// Bagian lanjutan tepat sesudah [head] ("2 juta" lalu "500 ribu"), atau null.
/// Posisinya mengacu ke [text].
AmountSpan? _nextPart(String text, AmountSpan head, {required bool english}) {
  final scale = _scaleOf(text, head);
  final gap = (english ? _gapEnglish : _gap).matchAsPrefix(text, head.end);
  if (scale == null || gap == null) return null;
  final rest = text.substring(gap.end);
  AmountSpan at(AmountSpan s) =>
      AmountSpan(gap.end + s.start, gap.end + s.end, s.value, explicit: true);

  // Angka polos hanya sebagai ratusan penutup: "25 thousand 500".
  if (_bareTail.matchAsPrefix(rest) case final m? when scale == 1e3) {
    return at(AmountSpan(0, m.end, double.parse(m[1]!), explicit: true));
  }
  // Dibaca dari potongan teks: di teks utuh "juta lima ratus ribu" terbaca sendiri.
  for (final s in [
    // Awalan "Rp" tanpa sufiks bukan lanjutan.
    ...digitAmounts(rest, english: english).where((s) => _scaleOf(rest, s) != null),
    if (_bareScale.matchAsPrefix(rest) == null)
      ...spokenAmounts(rest, english: english),
  ]) {
    if (s.start == 0 && s.explicit && s.value < scale) return at(s);
  }
  return null;
}

final _half = RegExp(r'\s+setengah(?![a-z])', caseSensitive: false);
final _halfEnglish = RegExp(r'\s+(setengah|and\s+a\s+half)(?![a-z])', caseSensitive: false);
final _halfSuffix = RegExp(r'\s+(setengah|and\s+a\s+half)$', caseSensitive: false);
final _afterHalf = RegExp(r'[\s,.!?]*([a-z][a-z\-]*)?', caseSensitive: false);

/// [amount] tanpa "setengah" di ekornya ("dua juta setengah"), supaya diperlakukan
/// sama dengan bentuk angka: [_withHalf] yang memutuskan ikut atau tidak.
AmountSpan _withoutHalf(String text, AmountSpan amount) {
  final own = text.substring(amount.start, amount.end);
  final tail = _halfSuffix.firstMatch(own);
  if (tail == null) return amount;
  final cut = AmountSpan(amount.start, amount.start + tail.start, 0, explicit: true);
  final scale = _scaleOf(text, cut);
  if (scale == null) return amount;
  // Pembaca Indonesia menambah 0,5; pembaca Inggris setengah dari skala.
  final added = tail[1]!.toLowerCase() == 'setengah' ? 0.5 : scale / 2;
  return AmountSpan(cut.start, cut.end, amount.value - added, explicit: true);
}

/// "2 juta setengah" = 2,5 juta: setengah dari skala terakhir. Hanya bila menutup
/// teks atau diikuti "rupiah", sumber dana, atau kata sambung; "20 ribu setengah
/// gelas" tetap 20 ribu.
AmountSpan _withHalf(
    String text, AmountSpan last, AmountSpan whole, {required bool english}) {
  final scale = _scaleOf(text, last);
  final half = (english ? _halfEnglish : _half).matchAsPrefix(text, last.end);
  if (scale == null || half == null) return whole;
  final after = _afterHalf.matchAsPrefix(text, half.end)!;
  final word = after[1]?.toLowerCase();
  var end = half.end;
  if (word == 'rupiah') {
    end = after.end;
  } else if (word == null
      ? after.end != text.length
      : !isSourceOrConnector(word, english: english) &&
          // "permata" sebagai kata terakhir berarti bank.
          !(word == 'permata' && text.substring(after.end).trim().isEmpty)) {
    return whole;
  }
  return AmountSpan(whole.start, end, whole.value + scale / 2, explicit: true);
}

/// [head] beserta semua lanjutannya sebagai satu nominal.
AmountSpan _joined(String text, AmountSpan head, {required bool english}) {
  var last = _withoutHalf(text, head);
  var whole = last;
  for (var next = _nextPart(text, last, english: english);
      next != null;
      next = _nextPart(text, last, english: english)) {
    last = _withoutHalf(text, next);
    whole = AmountSpan(head.start, last.end, whole.value + last.value, explicit: true);
  }
  return _withHalf(text, last, whole, english: english);
}

final _attachedM = RegExp(r'\dm$', caseSensitive: false);

final _hundredNext = RegExp(r'\s*hundred(?![a-z])', caseSensitive: false);

/// Angka polos berbentuk tahun bukan nominal lain: "rent 2m 2026".
final _year = RegExp(r'^(19|20)\d\d$');

/// "3m" dibaca meter bila teksnya punya nominal lain ("cable 3m 45000"),
/// kecuali bagian tepat sesudahnya melanjutkannya ("2m 500k").
bool _isMetres(String text, AmountSpan m, List<AmountSpan> all) {
  final own = text.substring(m.start, m.end);
  // "Rp2m" jelas uang, bukan meter.
  if (!_attachedM.hasMatch(own) || own.toLowerCase().startsWith('rp')) return false;
  final next = _nextPart(text, m, english: true);
  if (next != null && next.value >= 1e5) return false;
  return all.any(
    (o) =>
        (o.end <= m.start || o.start >= m.end) &&
        (o.explicit || (o.value >= 1000 && !_year.hasMatch(text.substring(o.start, o.end)))),
  );
}

/// Nominal yang paling mungkin: yang pertama bertanda jelas (beserta bagian
/// lanjutannya), bila tidak ada, angka polos terbesar. null bila tidak ada.
AmountSpan? pickAmount(String text, {bool english = false}) {
  var all = [
    ...digitAmounts(text, english: english),
    ...spokenAmounts(text, english: english),
  ]
    ..sort((a, b) => a.start.compareTo(b.start));
  if (english) {
    final found = all;
    all = [
      for (final s in found)
        // "Rp 5 hundred thousand": angkanya milik bilangan sesudahnya.
        if (!_isMetres(text, s, found) && _hundredNext.matchAsPrefix(text, s.end) == null) s,
    ];
  }
  for (final s in all) {
    if (s.explicit) return _joined(text, s, english: english);
  }
  if (all.isEmpty) return null;
  return all.reduce((a, b) => b.value > a.value ? b : a);
}

/// Hanya nilainya; lihat [pickAmount].
double? parseSpokenOrTypedAmount(String text, {bool english = false}) =>
    pickAmount(text, english: english)?.value;
