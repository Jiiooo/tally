/// Kategori bawaan dari nama merchant, dan pencocokan aturan merchant milik user.
/// Semua fungsi pure.
library;

import '../parsers/bank_parser.dart';

/// Urutan = prioritas bila satu nama cocok dengan beberapa kategori.
const _keywords = <String, List<String>>{
  'Makan & Minum': [
    'COFFEE', 'KOPI', 'CAFE', 'BAKERY', 'BAKSO', 'MIE', 'PEMPEK', 'FRIED CHICKEN', 'KEBAB',
    'WARUNG', 'RESTO', 'RESTORAN', 'GORENGAN', 'BATAGOR', 'SIOMAY', 'KFC', 'MCD', 'STARBUCKS',
  ],
  'Tagihan & Pulsa': [
    'TELKOMSEL', 'TELEKOMUNIKASI', 'PLN', 'PULSA', 'PREPAID', 'INDIHOME', 'XL', 'BPJS', 'PDAM',
  ],
  'Hiburan': ['CINEPOLIS', 'XXI', 'CGV'],
  'Langganan': ['ANTHROPIC', 'CLAUDE', 'NETFLIX', 'SPOTIFY', 'YOUTUBE', 'GOOGLE', 'APPLE'],
  'Belanja': [
    'SHOPEE', 'TOKOPEDIA', 'WATSONS', 'COSMETIC', 'INDOMARET', 'ALFAMART', 'TOKO', 'KIOS',
    'SOUVENIR', 'KELONTONG',
  ],
  'Transportasi': ['GRAB', 'GOJEK', 'GO-JEK', 'MAXIM', 'PERTAMINA', 'SPBU', 'PARKIR'],
};

/// Huruf kecil, spasi dirapikan: bentuk tersimpan pola aturan.
String normalizePattern(String s) => s.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');

/// Cocok hanya pada batas kata ("bca" tidak cocok dengan "abcabc").
bool _containsWords(String text, String phrase) => RegExp(
        '(?<![a-z0-9])${RegExp.escape(normalizePattern(phrase))}(?![a-z0-9])')
    .hasMatch(normalizePattern(text));

/// Pola di bawah 4 karakter terlalu luas untuk dijadikan aturan.
const minRuleLength = 4;

bool canBeRule(String? merchant) => normalizePattern(merchant ?? '').length >= minRuleLength;

bool ruleMatches(String pattern, String? merchant) =>
    merchant != null && canBeRule(pattern) && _containsWords(merchant, pattern);

/// Nama kategori bawaan, atau null bila tidak ada yang cocok.
String? defaultCategoryName(TxType type, String? merchant, {required bool isInternal}) {
  if (merchant != null) {
    for (final MapEntry(key: name, value: words) in _keywords.entries) {
      if (words.any((w) => _containsWords(merchant, w))) return name;
    }
  }
  final transfer = type == TxType.transfer || type == TxType.bifast;
  return transfer && !isInternal ? 'Transfer' : null;
}
