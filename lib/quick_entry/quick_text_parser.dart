/// Parser catatan cepat: "Kopi 20rb gopay", "gaji 5jt mandiri", atau transkrip suara.
/// Pure Dart.
library;

import '../parsers/bank_parser.dart';
import 'amount_parser.dart';

/// Sumber dana yang dikenali dari kata kunci.
enum PaySource {
  mandiri('Mandiri', Bank.mandiri),
  bni('BNI', Bank.bni),
  blu('blu (BCA)', Bank.blu),
  jago('Jago', Bank.jago),
  gopay('GoPay'),
  ovo('OVO'),
  dana('DANA'),
  shopeepay('ShopeePay'),
  cash('Tunai');

  const PaySource(this.label, [this.bank]);
  final String label;

  /// Bank di database; null untuk dompet digital dan tunai (tidak ada di skema).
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
  'bca': PaySource.blu,
  'blu': PaySource.blu,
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

const _connectors = {'pakai', 'pake', 'via', 'dengan', 'lewat', 'dari', 'ke', 'di', 'pada', 'dgn'};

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

QuickDraft parseQuickText(String input) {
  final text = input.trim().replaceAll(_spaces, ' ');
  final span = pickAmount(text);

  // Buang nominal, lalu kata sumber beserta kata sambung tepat di depannya.
  var rest = span == null ? text : '${text.substring(0, span.start)} ${text.substring(span.end)}';
  rest = rest.replaceAll(RegExp(r'\brp\.?(?=\s|$)', caseSensitive: false), ' ');
  PaySource? source;
  final tokens = [for (final m in _wordPattern.allMatches(rest)) m.group(0)!];
  final kept = <String>[];
  var income = false;
  for (final t in tokens) {
    final lower = t.toLowerCase();
    final found = _sourceWords[lower];
    if (found != null) {
      source ??= found;
      if (kept.isNotEmpty && _connectors.contains(kept.last.toLowerCase())) kept.removeLast();
      continue;
    }
    if (_incomeWords.contains(lower)) income = true;
    kept.add(t);
  }
  while (kept.isNotEmpty && _connectors.contains(kept.last.toLowerCase())) {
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
