/// Parser catatan cepat: "Kopi 20rb gopay", "gaji 5jt mandiri", atau transkrip suara.
/// Pure Dart.
library;

import '../parsers/bank_parser.dart';
import 'amount_parser.dart';
import '../core/language.dart';

/// Sumber dana yang dikenali dari kata kunci.
enum PaySource {
  mandiri('Mandiri', Bank.mandiri),
  bni('BNI', Bank.bni),
  blu('blu', Bank.blu),
  jago('Jago', Bank.jago),
  bri('BRI', Bank.bri),
  bca('BCA', Bank.bca),
  seabank('SeaBank', Bank.seabank),
  cimb('CIMB Niaga', Bank.cimb),
  ocbc('OCBC', Bank.ocbc),
  permata('Permata', Bank.permata),
  jenius('Jenius', Bank.jenius),
  superbank('Superbank', Bank.superbank),
  danamon('Danamon', Bank.danamon),
  uob('UOB', Bank.uob),
  bsi('BSI', Bank.bsi),
  btn('BTN', Bank.btn),
  gopay('GoPay', Bank.gopay),
  ovo('OVO', Bank.ovo),
  dana('DANA', Bank.dana),
  shopeepay('ShopeePay', Bank.shopeepay),
  cash('Cash');

  const PaySource(this._name, [this.bank]);
  final String _name;

  String get label => this == cash ? tr('Tunai', _name) : _name;

  /// Nilai di database; null untuk tunai (tidak ada di skema).
  final Bank? bank;
}

const _sourceWords = <String, PaySource>{
  'gopay': PaySource.gopay,
  'gopai': PaySource.gopay,
  'go-pay': PaySource.gopay,
  'ovo': PaySource.ovo,
  'dana': PaySource.dana,
  'shopeepay': PaySource.shopeepay,
  'shopee-pay': PaySource.shopeepay,
  'mandiri': PaySource.mandiri,
  'livin': PaySource.mandiri,
  'bni': PaySource.bni,
  'wondr': PaySource.bni,
  'bri': PaySource.bri,
  'brimo': PaySource.bri,
  'bca': PaySource.bca,
  'mybca': PaySource.bca,
  'seabank': PaySource.seabank,
  'blu': PaySource.blu,
  'cimb': PaySource.cimb,
  'octo': PaySource.cimb,
  'ocbc': PaySource.ocbc,
  'permata': PaySource.permata,
  'jenius': PaySource.jenius,
  'superbank': PaySource.superbank,
  'danamon': PaySource.danamon,
  'uob': PaySource.uob,
  'bsi': PaySource.bsi,
  'btn': PaySource.btn,
  'jago': PaySource.jago,
  'tunai': PaySource.cash,
  'cash': PaySource.cash,
};

const _incomeWords = {
  'gaji',
  'gajian',
  'terima',
  'diterima',
  'menerima',
  'masuk',
  'pemasukan',
  'bonus',
  'dapat',
  'dapet',
  'thr',
  'komisi',
};

const _englishIncomeWords = {'salary', 'income', 'received', 'bonus'};
const _englishConnectors = {'with', 'using', 'from', 'at', 'on', 'by', 'in', 'to'};

const _connectors = {'pakai', 'pake', 'via', 'dengan', 'lewat', 'dari', 'ke', 'di', 'pada', 'dgn'};

/// Bank yang hanya untuk catatan manual (ditambahkan belakangan).
bool _manualOnly(PaySource s) => const {
      PaySource.cimb,
      PaySource.ocbc,
      PaySource.permata,
      PaySource.jenius,
      PaySource.superbank,
      PaySource.danamon,
      PaySource.uob,
      PaySource.bsi,
      PaySource.btn,
    }.contains(s);

/// "permata" juga kata biasa (batu permata, nama tempat): berarti bank hanya
/// sesudah kata sambung pembayaran, atau sebagai kata terakhir sesudah kata lain.
const _paymentWords = {'pakai', 'pake', 'via', 'dengan', 'dgn', 'lewat', 'dari'};
const _englishPaymentWords = {'with', 'using', 'from', 'by'};

/// Kata yang boleh mengikuti nominal tanpa mengubah artinya (lihat amount_parser.dart).
bool isSourceOrConnector(String word, {required bool english}) =>
    // "permata" tidak selalu bank, jadi tidak ikut di sini.
    (word != 'permata' && _sourceWords.containsKey(word)) ||
    _connectors.contains(word) ||
    (english && _englishConnectors.contains(word));

class QuickDraft {
  const QuickDraft({
    this.amount,
    this.income = false,
    this.merchant,
    this.source,
    this.items = const [],
    this.at,
    this.hint,
  });

  final double? amount;
  final bool income;
  final String? merchant;
  final PaySource? source;

  /// Baris rincian struk; kosong untuk teks dan suara.
  final List<DraftItem> items;
  final DateTime? at;

  /// Catatan untuk user di sheet (mis. total hasil tebakan).
  final String? hint;

  Bank? get bank => source?.bank;
}

class DraftItem {
  const DraftItem({required this.name, required this.qty, required this.total});

  final String name;
  final int qty;
  final double total;

  double get unitPrice => total / qty;
}

final _spaces = RegExp(r'\s+');
final _wordPattern = RegExp(r"[A-Za-z0-9\-']+");

/// "dana" sebagai kata biasa ("dana darurat", "transfer dana"), bukan dompet DANA.
bool _isPlainDana(List<String> tokens, int i) {
  String at(int j) => j < 0 || j >= tokens.length ? '' : tokens[j].toLowerCase();
  return at(i) == 'dana' &&
      (const {'darurat', 'pensiun'}.contains(at(i + 1)) ||
          const {'transfer', 'kirim'}.contains(at(i - 1)));
}

/// [english] menambah kata bilangan, kata pemasukan, dan kata sambung Inggris.
QuickDraft parseQuickText(String input, {bool english = false}) {
  final connectors = {..._connectors, if (english) ..._englishConnectors};
  final incomeWords = {..._incomeWords, if (english) ..._englishIncomeWords};
  // Suara sering menulis "go pay" / "shopee pay" / "sea bank" terpisah.
  // "Niaga" adalah bagian nama CIMB, bukan nama merchant.
  final text = input.trim().replaceAll(_spaces, ' ').replaceAllMapped(
      RegExp(r'\b(go|shopee) pay\b', caseSensitive: false), (m) => '${m[1]}pay')
      .replaceAll(RegExp(r'\bsea bank\b', caseSensitive: false), 'seabank')
      .replaceAll(RegExp(r'\bcimb niaga\b', caseSensitive: false), 'cimb')
      .replaceAll(RegExp(r'\bocto mobile\b', caseSensitive: false), 'octo');
  final span = pickAmount(text, english: english);

  // Buang nominal, lalu kata sumber beserta kata sambung tepat di depannya.
  var rest = span == null ? text : '${text.substring(0, span.start)} ${text.substring(span.end)}';
  rest = rest.replaceAll(RegExp(r'\brp\.?(?=\s|$)', caseSensitive: false), ' ');
  PaySource? source;
  final tokens = [for (final m in _wordPattern.allMatches(rest)) m.group(0)!];
  final kept = <String>[];
  var income = false;
  bool afterPaymentWord(int i) {
    final before = i == 0 ? '' : tokens[i - 1].toLowerCase();
    return _paymentWords.contains(before) || (english && _englishPaymentWords.contains(before));
  }

  // Kata bank baru sering bagian nama ("KPR BTN", "anak jenius"). Bila sumber
  // lama juga disebut, sumber lama tetap menang, kecuali kata barunya didahului
  // kata pembayaran, atau yang lama dompet yang sedang diisi (top up).
  final oldSources = [
    for (final t in tokens)
      if (_sourceWords[t.toLowerCase()] case final s? when !_manualOnly(s)) s,
  ];
  final toppingUp = RegExp(r'\b(top[ -]?up|isi)\b', caseSensitive: false).hasMatch(text) &&
      oldSources.every((s) => s.bank?.isBank == false);

  PaySource? sourceAt(int i) {
    final lower = tokens[i].toLowerCase();
    final found = _sourceWords[lower];
    if (found == null || !_manualOnly(found)) return found;
    if (afterPaymentWord(i)) return found;
    if (lower == 'permata' && !(i > 0 && i == tokens.length - 1)) return null;
    return oldSources.isEmpty || toppingUp ? found : null;
  }

  // Bank atau tunai mengalahkan dompet digital: di "top up gopay 100rb bca" yang membayar BCA.
  final paidDirectly = Iterable<int>.generate(tokens.length).any((i) {
    final s = sourceAt(i);
    return s != null && !(s.bank?.isBank == false);
  });
  for (final (i, t) in tokens.indexed) {
    final lower = t.toLowerCase();
    var found = sourceAt(i);
    if (found?.bank?.isBank == false && (paidDirectly || _isPlainDana(tokens, i))) found = null;
    if (found != null) {
      source ??= found;
      if (kept.isNotEmpty && connectors.contains(kept.last.toLowerCase())) kept.removeLast();
      continue;
    }
    // "income tax" itu pengeluaran.
    final tax = lower == 'income' && i + 1 < tokens.length && tokens[i + 1].toLowerCase() == 'tax';
    if (incomeWords.contains(lower) && !tax) income = true;
    kept.add(t);
  }
  while (kept.isNotEmpty && connectors.contains(kept.last.toLowerCase())) {
    kept.removeLast();
  }
  var merchant = kept.join(' ').trim();
  if (merchant.isNotEmpty) merchant = merchant[0].toUpperCase() + merchant.substring(1);
  return QuickDraft(
    amount: span?.value,
    income: income,
    merchant: merchant.isEmpty ? null : merchant,
    source: source,
  );
}
