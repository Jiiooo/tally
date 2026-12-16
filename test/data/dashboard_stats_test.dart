import 'package:expense_tracker/core/wib.dart';
import 'package:expense_tracker/data/categorizer.dart';
import 'package:expense_tracker/data/dashboard_stats.dart';
import 'package:expense_tracker/data/models.dart';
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

  test('bulan berjalan dibandingkan dengan periode yang sama', () {
    final all = [
      txn('a', 30000, DateTime(2026, 12, 2)),
      txn('b', 20000, DateTime(2026, 11, 10)),
      txn('c', 80000, DateTime(2026, 11, 25)),
    ];
    final now = DateTime(2026, 12, 15);
    final current = MonthStats.of(all, december, today: now);
    expect((current.previousTotal, current.partial, current.changePercent), (20000, true, 50));
    final past = MonthStats.of(all, DateTime(2026, 11), today: now);
    expect(past.partial, isFalse);
    expect(MonthStats.of(all, december, today: DateTime(2027, 1, 3)).previousTotal, 100000);
  });

  test('batas bulan memakai WIB, bukan zona perangkat', () {
    final t = Txn.fromRow({
      'id': 'w',
      'bank': 'blu',
      'type': 'card',
      'amount': 1000,
      'direction': 'out',
      'is_internal': false,
      'occurred_at': '2026-11-30T20:00:00+00:00', // 1 Des 03:00 WIB
    });
    expect((t.occurredAt.month, t.occurredAt.day, t.occurredAt.hour), (12, 1, 3));
    expect(MonthStats.of([t], december).total, 1000);
    expect(fromWib(t.occurredAt), DateTime.utc(2026, 11, 30, 20));
  });

  group('kategori bawaan', () {
    String? of(String merchant, [TxType type = TxType.qris]) =>
        defaultCategoryName(type, merchant, isInternal: false);
    const cases = {
      'Makan & Minum': ['Kedai Kopi Rekaan', 'FICTIVE COFFEE-HO', 'ayam fried chicken', 'Mie Uji'],
      'Tagihan & Pulsa': ['PT TELEKOMUNIKASI CONTOH', 'XL Prepaid', 'PLN Token'],
      'Hiburan': ['CGV Contoh Mall', 'CINEPOLIS'],
      'Langganan': ['ANTHROPIC* CLAUDE SUB', 'Netflix.com', 'GOOGLE *YouTube'],
      'Belanja': ['TOKO REKAAN', 'Contoh Cosmetic', 'Tokopedia'],
      'Transportasi': ['GRAB* A-1', 'GO-JEK', 'SPBU 00.000', 'Parkir Fiktif'],
    };
    for (final MapEntry(key: name, value: merchants) in cases.entries) {
      test(name, () {
        for (final m in merchants) {
          expect(of(m), name, reason: m);
        }
      });
    }

    test('negatif: hanya batas kata', () {
      for (final m in ['Amien Jaya', 'Maxima Group', 'Pelnigrabak', 'Cafetaria', 'BUDI FIKTIF']) {
        expect(of(m), isNull, reason: m);
      }
    });

    test('transfer bukan internal', () {
      expect(of('BUDI FIKTIF', TxType.bifast), 'Transfer');
      expect(defaultCategoryName(TxType.transfer, 'BUDI', isInternal: true), isNull);
    });

    test('aturan user: minimal 4 karakter, batas kata, abaikan huruf besar', () {
      expect(ruleMatches('bca', 'BCA'), isFalse);
      expect(ruleMatches('toko', 'Tokopedia'), isFalse);
      expect(ruleMatches('toko  rekaan', 'TOKO REKAAN JAYA'), isTrue);
    });
  });

  test('nominal manual', () {
    expect(parseAmount('1.250.000,50'), 1250000.5);
    expect(parseAmount('37000'), 37000);
    for (final bad in ['', '1.5', '12.50', '1.00.000', '0', '-5', '1,2,3', '12,345', 'abc', '1000000000000']) {
      expect(parseAmount(bad), isNull, reason: bad);
    }
  });
}
