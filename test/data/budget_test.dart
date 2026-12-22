import 'package:expense_tracker/core/wib.dart';
import 'package:expense_tracker/data/budget.dart';
import 'package:expense_tracker/data/dashboard_stats.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_ledger.dart';

/// Status untuk satu anggaran Rp [limit] dengan pemakaian Rp [spent].
BudgetStatus one(double limit, double spent) =>
    budgetStatuses({'food': limit}, [(id: 'food', amount: spent)]).single;

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  test('ambang: 79,99% normal, 80% dan 100% hampir habis, 100,01% lewat', () {
    expect(one(10000, 7999).state, BudgetState.normal);
    expect(one(10000, 7999).percent, 79);
    expect(one(10000, 8000).state, BudgetState.nearly);
    expect(one(10000, 10000).state, BudgetState.nearly);
    expect(one(10000, 10001).state, BudgetState.over);
    // Satu sen di atas batas sudah "lewat", tanpa galat pembulatan double.
    expect(one(0.3, 0.1 + 0.2).state, BudgetState.nearly);
    expect(one(100, 100.01).state, BudgetState.over);
    expect(one(100, 100.01).left, -1);
  });

  test('sisa hari termasuk hari ini, di bulan 28/29/30/31 hari', () {
    expect(daysLeft(DateTime(2026, 12, 23)), 9);
    expect(daysLeft(DateTime(2026, 12, 31, 23, 59)), 1);
    expect(daysLeft(DateTime(2026, 2, 1)), 28);
    expect(daysLeft(DateTime(2028, 2, 1)), 29);
    expect(daysLeft(DateTime(2028, 2, 29)), 1);
    expect(daysLeft(DateTime(2026, 4, 30)), 1);
    expect(daysLeft(DateTime(2026, 4, 1)), 30);
  });

  test('batas bulan memakai WIB: 17.00 UTC tanggal 31 sudah bulan baru', () {
    final before = toWib(DateTime.utc(2026, 12, 31, 16, 59));
    final after = toWib(DateTime.utc(2026, 12, 31, 17));
    expect(daysLeft(before), 1);
    expect(daysLeft(after), 31);
    final items = [txn('a', 50000, before), txn('b', 7000, after)];
    expect(spentCents(MonthStats.of(items, before, today: before).categories), {'food': 5000000});
    expect(spentCents(MonthStats.of(items, after, today: after).categories), {'food': 700000});
  });

  test('jatah harian dibulatkan ke bawah ke Rp 1.000 dan disembunyikan bila habis', () {
    expect(dailyAllowance(toCents(300000), 9), toCents(33000));
    expect(dailyAllowance(toCents(9000), 9), toCents(1000));
    expect(dailyAllowance(toCents(8999.99), 9), isNull);
    expect(dailyAllowance(toCents(1999), 1), toCents(1000));
    expect(dailyAllowance(0, 9), isNull);
    expect(dailyAllowance(-100, 9), isNull);
  });

  test('keterangan per keadaan', () {
    expect(
      budgetLine(one(1500000, 1100000), 9),
      'Sisa Rp 400.000 · 9 hari lagi · ± Rp 44.000/hari',
    );
    expect(
      budgetLine(one(1500000, 1200000), 9),
      'Hampir habis · sisa Rp 300.000 · 9 hari lagi · ± Rp 33.000/hari',
    );
    expect(budgetLine(one(1500000, 1500000), 9), 'Hampir habis · sisa Rp 0 · 9 hari lagi');
    expect(budgetLine(one(1500000, 1545000), 9), 'Lewat Rp 45.000');
  });

  test('kategori tanpa belanja tampil 0; negatif atau habis direfund dihitung 0', () {
    final s = budgetStatuses({'food': 100000, 'shop': 50000}, [(id: 'shop', amount: -20000)]);
    expect([for (final b in s) b.spent], [0, 0]);
    expect(budgetStatuses({'food': 100000}, const []).single.spent, 0);
  });

  test('terpakai mengikuti MonthStats: top-up dompet, refund, biaya, transfer internal', () {
    final at = DateTime(2026, 12, 10, 9);
    final items = [
      // Top-up GoPay (biaya Rp 1.000) lalu dipakai belanja makan di bulan yang sama.
      txn(
        '1',
        101000,
        at,
        merchant: 'GoPay Top Up',
        type: TxType.topup,
        fee: 1000,
        categoryId: 'shop',
      ),
      txn('2', 60000, at, bank: Bank.gopay, merchant: 'Warung Contoh'),
      txn('3', 25000, at, merchant: 'Kedai Rekaan'),
      txn('4', 5000, at, type: TxType.refund),
      txn('5', 900000, at, type: TxType.transfer, internal: true),
    ];
    final s = budgetStatuses({
      'food': 100000,
      'shop': 100000,
    }, MonthStats.of(items, at, today: at).categories);
    expect(
      {for (final b in s) b.categoryId: b.spent},
      {
        'food': toCents(80000), // 60.000 + 25.000 - 5.000; transfer internal tidak ikut
        'shop': toCents(41000), // sisa top-up 40.000 + biaya 1.000
      },
    );
  });

  test('urutan: paling terpakai dulu; total hanya bila minimal dua anggaran', () {
    final s = budgetStatuses(
      {'a': 100000, 'b': 1000000, 'c': 50000},
      [(id: 'a', amount: 90000), (id: 'b', amount: 200000), (id: 'x', amount: 999)],
    );
    expect([for (final b in s) b.categoryId], ['a', 'b', 'c']);
    // Kategori tanpa anggaran ('x') tidak ikut total.
    expect(budgetTotal(s), (spent: toCents(290000), limit: toCents(1150000)));
    expect(budgetTotal(s.take(1).toList()), isNull);
    expect(budgetTotal(const []), isNull);
  });

  group('ambang yang baru dilewati', () {
    final month = DateTime(2026, 12);
    ({List<BudgetAlert> alerts, Set<String> keys}) run(
      double was,
      double now, {
      Set<String> shown = const {},
    }) => newlyCrossed(
      before: {'food': toCents(was)},
      after: [one(100000, now)],
      month: month,
      shown: shown,
    );

    test('naik melewati 80% lalu 100%, sekali per ambang', () {
      final first = run(10000, 82000);
      expect(first.alerts.single.threshold, 80);
      expect(first.keys, {'2026-12|food|80'});
      expect(run(82000, 90000, shown: first.keys).alerts, isEmpty);
      final second = run(90000, 120000, shown: first.keys);
      expect(second.alerts.single.threshold, 100);
      expect(second.keys, contains('2026-12|food|100'));
    });

    test('pas 100% bukan "lewat"; lompat jauh menutup kedua ambang', () {
      expect(run(85000, 100000).alerts, isEmpty);
      expect(run(100000, 100000.01).alerts.single.threshold, 100);
      expect(run(0, 150000).keys, {'2026-12|food|80', '2026-12|food|100'});
    });

    test('turun lalu naik lagi tidak mengulang; bulan lain dihitung terpisah', () {
      expect(run(10000, 85000, shown: {'2026-12|food|80'}).alerts, isEmpty);
      expect(run(10000, 85000, shown: {'2026-11|food|80'}).alerts, hasLength(1));
    });

    test('pemakaian tetap (anggaran baru diatur atau diubah) tidak memicu', () {
      expect(run(90000, 90000).alerts, isEmpty);
      expect(run(150000, 150000).alerts, isEmpty);
    });

    test('pesan: persen, nominal lewat, dan gabungan beberapa kategori', () {
      String name(String id) => id == 'food' ? 'Makan & Minum' : 'Belanja';
      expect(
        budgetAlertMessage(run(0, 82500).alerts, name),
        'Makan & Minum sudah 82% dari anggaran',
      );
      expect(
        budgetAlertMessage(run(0, 145000).alerts, name),
        'Makan & Minum lewat anggaran Rp 45.000',
      );
      final both = newlyCrossed(
        before: const {},
        after: budgetStatuses(
          {'food': 100, 'shop': 1000},
          [(id: 'food', amount: 150), (id: 'shop', amount: 900)],
        ),
        month: month,
      );
      expect(
        budgetAlertMessage(both.alerts, name),
        'Makan & Minum lewat anggaran Rp 50 · +1 kategori lain',
      );
    });
  });

  test('kolom nominal menerima format pembaca nominal, seluruh isinya', () {
    for (final (input, value) in [
      ('1.500.000', 1500000.0),
      ('1500000', 1500000.0),
      ('1,5jt', 1500000.0),
      ('1.5jt', 1500000.0),
      ('500rb', 500000.0),
      ('500 ribu', 500000.0),
      ('Rp 750.000', 750000.0),
      ('dua juta', 2000000.0),
      ('  2jt  ', 2000000.0),
    ]) {
      expect(parseBudgetAmount(input), value, reason: input);
    }
    for (final input in ['', '0', '50', '-500rb', 'kopi 20rb', '20rb lagi', '1.000.000jt', 'abc']) {
      expect(parseBudgetAmount(input), isNull, reason: input);
    }
  });
}
