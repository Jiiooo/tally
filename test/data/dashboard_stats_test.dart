import 'package:expense_tracker/data/dashboard_stats.dart';
import 'package:expense_tracker/features/manual/manual_form_sheet.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_ledger.dart';

void main() {
  final december = DateTime(2026, 12);

  test('total bulan: tanpa transfer sendiri, dikurangi refund', () {
    final s = MonthStats.of(sampleTransactions(), december);
    expect(s.total, 37000 + 120000 - 20000);
    expect(s.previousTotal, 100000);
    expect(s.changePercent, 37);
  });

  test('kategori terurut, refund mengurangi, internal tidak dihitung', () {
    final s = MonthStats.of(sampleTransactions(), december);
    expect(s.categories.map((c) => (c.id, c.amount)), [('shop', 100000.0), ('food', 37000.0)]);
  });

  test('harian: indeks per tanggal, tidak pernah negatif', () {
    final s = MonthStats.of(
        [txn('r', 5000, DateTime(2026, 12, 3), type: TxType.refund)], december);
    expect(s.daily, hasLength(31));
    expect(s.daily[2], 0);
    expect(MonthStats.of(sampleTransactions(), december).daily[13], 100000);
  });

  test('bulan lalu kosong atau nol: tidak ada persentase; lintas tahun', () {
    expect(MonthStats.of(sampleTransactions(), DateTime(2026, 11)).previousTotal, isNull);
    final s = MonthStats.of([
      txn('a', 1000, DateTime(2026, 12, 31)),
      txn('b', 2000, DateTime(2027, 1, 1)),
    ], DateTime(2027, 1));
    expect(s.changePercent, 100);
  });

  test('nominal manual', () {
    expect(parseAmount('1.250.000,50'), 1250000.5);
    expect(parseAmount('37000'), 37000);
    for (final bad in ['', '0', '-5', '1,2,3', '12,345', 'abc', '1000000000000']) {
      expect(parseAmount(bad), isNull, reason: bad);
    }
  });
}
