import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/quick_entry/quick_text_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('contoh utama: Kopi 20rb gopay', () {
    final d = parseQuickText('Kopi 20rb gopay');
    expect(d.amount, 20000);
    expect(d.merchant, 'Kopi');
    expect(d.source, PaySource.gopay);
    expect(d.bank, Bank.gopay);
    expect(d.income, isFalse);
  });

  test('kata sambung sebelum sumber ikut terbuang', () {
    final d = parseQuickText('makan siang warteg 25 ribu pakai ovo');
    expect(d.amount, 25000);
    expect(d.merchant, 'Makan siang warteg');
    expect(d.source, PaySource.ovo);
  });

  test('sumber di depan', () {
    final d = parseQuickText('dana bensin 50k');
    expect(d.source, PaySource.dana);
    expect(d.merchant, 'Bensin');
    expect(d.amount, 50000);
  });

  test('keempat dompet digital punya sumber di database', () {
    for (final (words, bank) in [
      ('gopay', Bank.gopay),
      ('go pay', Bank.gopay),
      ('pakai ovo', Bank.ovo),
      ('dana', Bank.dana),
      ('shopeepay', Bank.shopeepay),
      ('pakai Shopee Pay', Bank.shopeepay),
    ]) {
      final d = parseQuickText('Kopi 20rb $words');
      expect((d.bank, d.merchant), (bank, 'Kopi'), reason: words);
    }
    expect(parseQuickText('parkir 5rb tunai').bank, isNull);
  });

  test('bank atau tunai mengalahkan dompet digital; "dana" biasa bukan DANA', () {
    for (final (input, source, merchant) in [
      ('top up gopay 100rb bca', PaySource.bca, 'Top up gopay'),
      ('transfer dana 500rb bni', PaySource.bni, 'Transfer dana'),
      ('isi ovo 50rb tunai', PaySource.cash, 'Isi ovo'),
      ('dana darurat 500rb', null, 'Dana darurat'),
      ('kirim dana 100rb', null, 'Kirim dana'),
    ]) {
      final d = parseQuickText(input);
      expect((d.source, d.merchant), (source, merchant), reason: input);
    }
  });

  test('bank dipetakan ke Bank di skema', () {
    expect(parseQuickText('listrik 200rb mandiri').bank, Bank.mandiri);
    expect(parseQuickText('listrik 200rb bni').bank, Bank.bni);
    expect(parseQuickText('listrik 200rb bca').bank, Bank.bca);
    expect(parseQuickText('listrik 200rb mybca').bank, Bank.bca);
    expect(parseQuickText('listrik 200rb bri').bank, Bank.bri);
    expect(parseQuickText('listrik 200rb brimo').bank, Bank.bri);
    expect(parseQuickText('listrik 200rb seabank').bank, Bank.seabank);
    expect(parseQuickText('listrik 200rb Sea Bank').bank, Bank.seabank);
    expect(parseQuickText('listrik 200rb Sea Bank').merchant, 'Listrik');
    expect(parseQuickText('listrik 200rb blu').bank, Bank.blu);
    expect(parseQuickText('listrik 200rb jago').bank, Bank.jago);
  });

  test('tunai dan cash', () {
    expect(parseQuickText('parkir 5rb tunai').source, PaySource.cash);
    expect(parseQuickText('parkir 5000 cash').source, PaySource.cash);
    expect(parseQuickText('parkir 5000 cash').amount, 5000);
  });

  test('shopeepay', () {
    final d = parseQuickText('Shopeepay cilok 12.000');
    expect(d.source, PaySource.shopeepay);
    expect(d.amount, 12000);
  });

  test('pemasukan dari kata gaji, terima, masuk', () {
    expect(parseQuickText('gaji 5jt mandiri').income, isTrue);
    expect(parseQuickText('terima 150rb dari budi').income, isTrue);
    expect(parseQuickText('transfer masuk 1,5jt bni').income, isTrue);
    expect(parseQuickText('gaji 5jt mandiri').amount, 5000000);
    expect(parseQuickText('kopi 20rb').income, isFalse);
  });

  test('ucapan: angka dalam kata', () {
    final d = parseQuickText('beli kopi dua puluh ribu pakai gopay');
    expect(d.amount, 20000);
    expect(d.merchant, 'Beli kopi');
    expect(d.source, PaySource.gopay);
  });

  test('tanpa nominal: amount null, sisanya tetap terbaca', () {
    final d = parseQuickText('kopi gopay');
    expect(d.amount, isNull);
    expect(d.merchant, 'Kopi');
  });

  test('kosong dan spasi', () {
    final d = parseQuickText('   ');
    expect(d.amount, isNull);
    expect(d.merchant, isNull);
  });

  test('awalan Rp tidak jadi bagian merchant', () {
    final d = parseQuickText('Rp 20.000 bakso');
    expect(d.amount, 20000);
    expect(d.merchant, 'Bakso');
  });

  test('"cash" di dalam kata lain tidak dianggap sumber', () {
    expect(parseQuickText('cashback 5rb').source, isNull);
  });

  test('porsi tidak jadi nominal', () {
    final d = parseQuickText('bakso 2 porsi 30rb');
    expect(d.amount, 30000);
    expect(d.merchant, 'Bakso 2 porsi');
  });
}
