import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/quick_entry/amount_parser.dart';
import 'package:expense_tracker/quick_entry/quick_text_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  double? id(String s) => pickAmount(s)?.value;
  double? en(String s) => pickAmount(s, english: true)?.value;

  void table(String name, double? Function(String) read, Map<String, double?> cases) {
    group(name, () {
      cases.forEach((input, want) {
        test('"$input" -> $want', () => expect(read(input), want));
      });
    });
  }

  table('campuran Inggris', en, {
    '25 thousand five hundred': 25500,
    '25 thousand 500': 25500,
    '25 thousand 500 rupiah': 25500,
    'twenty five thousand 500': 25500,
    '2 million 500 thousand': 2500000,
    '2 million five hundred thousand': 2500000,
    '2m 500k': 2500000,
    '1 million two hundred fifty thousand': 1250000,
    '150 thousand and five hundred': 150500,
    '5 hundred thousand': 500000,
    '2 hundred fifty thousand': 250000,
    '25 thousand 5 hundred': 25500,
  });

  table('campuran Indonesia', id, {
    '20 ribu lima ratus': 20500,
    '2 juta 500 ribu': 2500000,
    '2 juta lima ratus ribu': 2500000,
    '2jt 500rb': 2500000,
    'dua juta 500 ribu': 2500000,
  });

  table('tidak digabung (Inggris)', en, {
    '20rb 5rb': 20000,
    'kopi 20rb 2 gelas': 20000,
    'aqua 5rb 600ml': 5000,
    'water 5 thousand 600 ml': 5000,
    '2 thousand coffee 500': 2000,
    'coffee 25 thousand 7 eleven': 25000,
    '25 thousand, five hundred': 25000,
    '25 thousand. 500': 25000,
    '25 thousand 050': 25000,
    '2 million 500': 2000000,
  });

  table('tidak digabung (Indonesia)', id, {
    '20rb 5rb': 20000,
    'kopi 20rb 2 gelas': 20000,
    'aqua 5rb 600ml': 5000,
    '20 ribu, lima ratus': 20000,
    '2 juta. 500 ribu': 2000000,
    '2 juta ribu': 2000000,
    '20 ribu dua gelas': 20000,
    '20 ribu dan lima ratus': 20000,
    '2m 500k': 500000,
  });

  table('"m" meter', en, {
    'cable 3m 45000': 45000,
    'cable 3m 45k': 45000,
    'cable 3m 2m': null,
    'rent 2m': 2000000,
    'rent 2m for room 12': 2000000,
    '2m 500k': 2500000,
    '2m 50k': 50000,
    'rent 2 million 45000': 2000000,
  });

  table('setengah di belakang skala (Indonesia)', id, {
    '2 juta setengah': 2500000,
    '2jt setengah': 2500000,
    'dua juta setengah': 2500000,
    '25 ribu setengah': 25500,
    'sejuta setengah': 1500000,
    '25 ribu setengah rupiah': 25500,
    '25 ribu setengah pakai gopay': 25500,
    '25 ribu setengah gopay': 25500,
    '2 juta 500 ribu setengah': 2500500,
    'kopi 20 ribu setengah gelas': 20000,
    'kopi dua puluh ribu setengah gelas': 20000,
    '2 juta setengah kilo': 2000000,
    '2 juta and a half': 2000000,
  });

  table('setengah di belakang skala (Inggris)', en, {
    '2 juta setengah': 2500000,
    '25 ribu setengah': 25500,
    '2 million and a half': 2500000,
    'two million and a half': 2500000,
    'a million and a half': 1500000,
    '2 million and a half with gopay': 2500000,
    'coffee 20 thousand and a half cup': 20000,
  });

  table('tahun bukan nominal lain', en, {
    'rent 2m 2026': 2000000,
    'rent 2m december 1999': 2000000,
    'cable 3m 45000': 45000,
    'cable 3m 2100': 2100,
  });

  table('"Rp" menandai uang', en, {
    'rent Rp2m 2026': 2000000,
    'rent Rp 2m unit 1204': 2000000,
    'Rp 5 hundred thousand': 500000,
  });

  test('setengah yang dibaca ikut terbuang dari nama', () {
    final d = parseQuickText('sewa dua juta setengah pakai gopay');
    expect((d.amount, d.merchant, d.bank), (2500000, 'Sewa', Bank.gopay));
  });

  test('seluruh bagian terbuang dari nama', () {
    final lunch = parseQuickText('lunch 25 thousand five hundred gopay', english: true);
    expect((lunch.amount, lunch.merchant, lunch.bank), (25500, 'Lunch', Bank.gopay));
    final pay = parseQuickText('gaji 5 juta 250 ribu mandiri');
    expect(
      (pay.amount, pay.income, pay.merchant, pay.bank),
      (5250000, true, 'Gaji', Bank.mandiri),
    );
    expect(parseQuickText('cable 3m 45000', english: true).merchant, 'Cable 3m');
  });
}
