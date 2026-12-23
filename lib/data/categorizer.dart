/// Kategori bawaan dari nama merchant, dan pencocokan aturan merchant milik user.
/// Semua fungsi pure.
library;

import '../core/limits.dart';
import '../parsers/bank_parser.dart';

/// Urutan = prioritas bila satu nama cocok dengan beberapa kategori.
const _keywords = <String, List<String>>{
  'Makan & Minum': [
    'COFFEE', 'KOPI', 'CAFE', 'BAKERY', 'BAKSO', 'MIE', 'PEMPEK', 'FRIED CHICKEN', 'KEBAB',
    'WARUNG', 'RESTO', 'RESTORAN', 'GORENGAN', 'BATAGOR', 'SIOMAY', 'KFC', 'MCD', 'STARBUCKS',
    'RESTAURANT', 'RESTORANT', 'COFFE', 'KAFE',
    'KEDAI', 'ANGKRINGAN', 'SUSHI', 'RAMEN', 'NASI', 'AYAM', 'BEBEK', 'SATE', 'SOTO', 'MARTABAK',
    'SEAFOOD', 'DIMSUM', 'BOBA', 'BURGER', 'PIZZA', 'STEAK', 'KANTIN', 'CATERING', 'ROTI',
    'DONUT', 'GEPREK', 'PENTOL', 'JUICE', 'FOOD', 'MIXUE', 'WEDRINK', 'ES TEH', 'RUMAH MAKAN',
    // Sengaja tanpa "RM": juga gelar Raden Mas pada nama orang.
  ],
  'Tagihan & Pulsa': [
    'TELKOMSEL', 'TELEKOMUNIKASI', 'PLN', 'PULSA', 'PREPAID', 'INDIHOME', 'XL', 'BPJS', 'PDAM',
    'MYTELKOMSEL', 'INDOSAT', 'SMARTFREN', 'BIZNET',
  ],
  'Hiburan': [
    'CINEPOLIS', 'XXI', 'CGV', 'BILLIARD', 'BILLIAR', 'BILIAR', 'KARAOKE', 'TIMEZONE',
    'BIOSKOP', 'CINEMAXX', 'TIX ID',
  ],
  'Langganan': ['ANTHROPIC', 'CLAUDE', 'NETFLIX', 'SPOTIFY', 'YOUTUBE', 'GOOGLE', 'APPLE'],
  'Belanja': [
    'SHOPEE', 'TOKOPEDIA', 'WATSONS', 'COSMETIC', 'INDOMARET', 'ALFAMART', 'TOKO', 'KIOS',
    'SOUVENIR', 'KELONTONG', 'SUPERMARKET', 'MINIMARKET', 'SWALAYAN', 'HYPERMART', 'MART', 'IDM',
    'ALFAGIFT', 'LAZADA', 'BLIBLI', 'STORE', 'SHOP',
  ],
  'Transportasi': [
    'GRAB', 'GOJEK', 'GO-JEK', 'MAXIM', 'PERTAMINA', 'SPBU', 'PARKIR', 'BLUEBIRD', 'PERTASHOP',
    'TRANSJAKARTA', 'BENGKEL', 'CAR WASH', 'KERETA API',
  ],
};

final _spaces = RegExp(r'\s+');

/// Huruf kecil, spasi dirapikan: bentuk tersimpan pola aturan.
String normalizePattern(String s) => s.toLowerCase().trim().replaceAll(_spaces, ' ');

/// Pola yang disimpan untuk satu nama merchant, juga kunci pengelompokannya.
String ruleKey(String merchant) =>
    clip(normalizePattern(merchant), maxRulePattern)!.trim();

/// Cocok hanya pada batas kata ("bca" tidak cocok dengan "abcabc").
/// Keduanya sudah dinormalkan. `contains` dulu: membangun RegExp jauh lebih mahal.
bool _containsWords(String text, String phrase) =>
    text.contains(phrase) &&
    RegExp('(?<![a-z0-9])${RegExp.escape(phrase)}(?![a-z0-9])').hasMatch(text);

/// Pola di bawah 4 karakter terlalu luas untuk dijadikan aturan.
const minRuleLength = 4;

bool canBeRule(String? merchant) => normalizePattern(merchant ?? '').length >= minRuleLength;

bool ruleMatches(String pattern, String? merchant) =>
    merchant != null && normalizedRuleMatches(pattern, normalizePattern(merchant));

/// [ruleMatches] untuk nama yang sudah dinormalkan, agar tidak diulang per aturan.
bool normalizedRuleMatches(String pattern, String name) {
  final phrase = normalizePattern(pattern);
  return phrase.length >= minRuleLength && _containsWords(name, phrase);
}

/// Nama kategori bawaan, atau null bila tidak ada yang cocok.
String? defaultCategoryName(TxType type, String? merchant, {required bool isInternal}) {
  if (merchant != null) {
    final text = normalizePattern(merchant);
    for (final MapEntry(key: name, value: words) in _keywords.entries) {
      if (words.any((w) => _containsWords(text, normalizePattern(w)))) return name;
    }
  }
  final transfer = type == TxType.transfer || type == TxType.bifast;
  return transfer && !isInternal ? 'Transfer' : null;
}
