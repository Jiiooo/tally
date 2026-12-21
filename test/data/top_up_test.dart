import 'package:expense_tracker/data/dashboard_stats.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/data/top_up.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_ledger.dart';

/// Semua data fiktif.
Txn topUp(
  String id,
  double amount,
  DateTime at, {
  Bank bank = Bank.mandiri,
  String merchant = 'Gopay',
  TxType type = TxType.topup,
  double fee = 0,
  bool internal = false,
}) => txn(
  id,
  amount,
  at,
  bank: bank,
  merchant: merchant,
  type: type,
  fee: fee,
  internal: internal,
  categoryId: 'shop',
);

Txn buy(
  String id,
  double amount,
  DateTime at, {
  Bank bank = Bank.gopay,
  TxType type = TxType.other,
  bool internal = false,
}) => txn(
  id,
  amount,
  at,
  bank: bank,
  merchant: 'Kedai Rekaan',
  type: type,
  internal: internal,
);

final dec = DateTime(2026, 12);
DateTime day(int d, [int month = 12, int year = 2026]) =>
    DateTime(year, month, d, 10);

double total(List<Txn> all, {Bank? bank, DateTime? month, DateTime? today}) =>
    MonthStats.of(all, month ?? dec, today: today, bank: bank).total;

void main() {
  group('contoh aturan', () {
    for (final (spent, expected) in [
      (0.0, 200000.0),
      (50000.0, 200000.0),
      (250000.0, 250000.0),
    ]) {
      test('top-up 200rb, belanja GoPay $spent -> total $expected', () {
        final all = [
          topUp('t', 200000, day(1)),
          if (spent > 0) buy('b', spent, day(5)),
        ];
        expect(total(all), expected);
      });
    }

    test('50rb: kartu Mandiri 150rb, GoPay 50rb, kategori dan harian ikut', () {
      final all = [topUp('t', 200000, day(1)), buy('b', 50000, day(5))];
      expect(total(all, bank: Bank.mandiri), 150000);
      expect(total(all, bank: Bank.gopay), 50000);
      final s = MonthStats.of(all, dec);
      expect(s.categories.map((c) => (c.id, c.amount)), [
        ('shop', 150000.0),
        ('food', 50000.0),
      ]);
      expect((s.daily[0], s.daily[4]), (150000.0, 50000.0));
    });

    test('belanja sebelum top-up di bulan yang sama tetap dihitung sekali', () {
      expect(
        total([buy('b', 50000, day(1)), topUp('t', 200000, day(20))]),
        200000,
      );
    });

    test('tidak dibawa ke bulan lain; batas bulan memakai jam WIB', () {
      final all = [
        topUp('t', 200000, DateTime(2026, 12, 31, 23, 59)),
        buy('b', 50000, DateTime(2027, 1, 1, 0, 1)),
      ];
      expect(total(all), 200000);
      expect(total(all, month: DateTime(2027, 1)), 50000);
    });
  });

  test('dua dompet: GoPay tidak mengurangi top-up DANA', () {
    final out = applyTopUps([
      topUp('g', 100000, day(1)),
      topUp('d', 100000, day(2), bank: Bank.bni, merchant: 'Danatopup'),
      buy('b', 60000, day(3)),
    ]);
    expect(out.map((t) => t.covered), [60000, 0, 0]);
    expect(total(out), 200000);
  });

  test(
    'top-up tertua dikurangi dulu; biaya selalu terhitung; hitung dalam sen',
    () {
      final all = [
        topUp('baru', 100000, day(9)),
        topUp('lama', 101000.30, day(2), fee: 1000.10),
        buy('b', 120000.40, day(12)),
      ];
      final out = applyTopUps(all);
      expect(out.map((t) => t.id), ['baru', 'lama', 'b']);
      expect(out[1].covered, 100000.20);
      expect(out[0].covered, 20000.20);
      expect(total(all), 201000.30);
      expect(
        applyTopUps([
          topUp('t', 102000, day(1), fee: 2000),
          buy('b', 500000, day(2)),
        ])[0].covered,
        100000,
      );
    },
  );

  test('refund dompet mengurangi belanjanya', () {
    final all = [
      topUp('t', 200000, day(1)),
      buy('b', 50000, day(2)),
      buy('r', 20000, day(3), type: TxType.refund),
    ];
    expect(applyTopUps(all)[0].covered, 30000);
    expect(total(all), 200000 - 30000 + 50000 - 20000);
  });

  test('refund melebihi belanja tidak menambah total', () {
    final out = applyTopUps([
      topUp('t', 200000, day(1)),
      buy('r', 30000, day(3), type: TxType.refund),
    ]);
    expect((out[0].covered, out[0].coveredBy), (0, null));
  });

  test(
    'baris transfer sendiri: top-up tidak dihitung, belanja tidak memakai',
    () {
      expect(
        total([
          topUp('t', 200000, day(1), internal: true),
          buy('b', 50000, day(2)),
        ]),
        50000,
      );
      expect(
        total([
          topUp('t', 200000, day(1)),
          buy('b', 50000, day(2), internal: true),
        ]),
        200000,
      );
    },
  );

  test('jumlah semua kartu sama dengan Semua', () {
    final all = [
      topUp('t1', 200000, day(1), fee: 1000),
      topUp('t2', 150000, day(3), bank: Bank.blu, merchant: 'ShopeePay'),
      buy('b1', 80000, day(4)),
      buy('b2', 400000, day(6), bank: Bank.shopeepay),
      buy('b3', 25000, day(7), bank: Bank.ovo),
      ...sampleTransactions(),
    ];
    final cards = [for (final b in Bank.values) total(all, bank: b)];
    expect(cards.reduce((a, b) => a + b), total(all));
  });

  test('pembanding bulan lalu menerapkan aturan di jendela yang sama', () {
    // Belanja tanggal 25 di luar jendela 1-15: top-up bulan lalu belum terpakai.
    final all = [
      topUp('t', 200000, day(3, 11)),
      buy('b', 150000, day(25, 11)),
      buy('c', 100000, day(2)),
    ];
    final current = MonthStats.of(all, dec, today: day(15), bank: Bank.mandiri);
    expect(current.previousTotal, 200000);
    // Seperti di Ringkasan: baris masuk sudah ber-`covered` dari sebulan penuh.
    expect(
      MonthStats.of(applyTopUps(all), dec, today: day(15)).previousTotal,
      200000,
    );
    expect(MonthStats.of(all, dec, today: day(15)).previousTotal, 200000);
    expect(MonthStats.of(all, dec).previousTotal, 200000);
    expect(total(all, month: DateTime(2026, 11), bank: Bank.mandiri), 50000);
  });

  test('tanpa belanja dompet, semua angka sama seperti tanpa aturan', () {
    final all = [
      topUp('t', 200000, day(1), fee: 1000),
      topUp('u', 50000, day(3, 11), merchant: 'DANA'),
      ...sampleTransactions(),
    ];
    expect(
      applyTopUps(all).every((t) => t.covered == 0 && t.coveredBy == null),
      isTrue,
    );
    for (final month in [dec, DateTime(2026, 11)]) {
      final s = MonthStats.of(all, month, today: day(15));
      final plain = netTotal(all.where((t) => sameMonth(t.occurredAt, month)));
      expect(s.total, plain);
      expect(s.categories.fold(0.0, (a, c) => a + c.amount), plain);
      expect(s.daily.fold(0.0, (a, b) => a + b), greaterThanOrEqualTo(plain));
    }
    expect(
      MonthStats.of(all, dec, today: day(15)).total,
      37000 + 120000 - 20000 + 200000,
    );
  });

  test(
    'controller: baris diberi keterangan; hapus belanja mengembalikan top-up',
    () async {
      final repo = FakeLedger(
        items: [topUp('t', 200000, day(1)), buy('b', 50000, day(2))],
      );
      final ledger = LedgerController(repo, now: () => day(15));
      await ledger.load();
      expect(
        ledger.transactions.first.coveredNote((v) => 'Rp ${v.toInt()}'),
        'Rp 50000 sudah tercatat sebagai belanja GoPay',
      );
      expect(ledger.transactions.first.amount, 200000);
      ledger.deleteLater('b');
      expect(ledger.transactions.single.covered, 0);
      ledger.undoDelete('b');
      expect(ledger.transactions.first.covered, 50000);
    },
  );

  group('pengenalan top-up', () {
    Txn row(
      String merchant, {
      TxType type = TxType.transfer,
      Bank bank = Bank.mandiri,
    }) => txn('x', 1000, day(1), merchant: merchant, type: type, bank: bank);

    test('dikenali', () {
      for (final (merchant, type, wallet) in [
        ('Gopay', TxType.topup, Bank.gopay),
        ('GO-PAY Customer', TxType.topup, Bank.gopay),
        ('Danatopup', TxType.topup, Bank.dana),
        ('DANA', TxType.topup, Bank.dana),
        ('OVO', TxType.topup, Bank.ovo),
        ('OVO Cash', TxType.topup, Bank.ovo),
        ('Shopee Pay', TxType.other, Bank.shopeepay),
        ('GoPay 0812****99', TxType.transfer, Bank.gopay),
        ('GOPAY-081234567890', TxType.transfer, Bank.gopay),
        ('GoPay-Customer', TxType.topup, Bank.gopay),
        ('Top-up GoPay', TxType.other, Bank.gopay),
        ('Top up gopay', TxType.other, Bank.gopay),
        ('Top up gopay', TxType.qris, Bank.gopay),
        ('Isi saldo DANA', TxType.bifast, Bank.dana),
      ]) {
        expect(
          topUpWallet(row(merchant, type: type)),
          wallet,
          reason: '$merchant $type',
        );
      }
    });

    test('tidak dikenali', () {
      for (final (merchant, type) in [
        ('Dana', TxType.transfer),
        ('Ovo', TxType.other),
        ('Dana Lestari', TxType.transfer),
        ('Dana Pensiun Rekaan', TxType.topup),
        ('Toko Ovo Jaya', TxType.topup),
        ('Gopay Budi Fiktif', TxType.transfer),
        ('Telkomsel Prepaid', TxType.topup),
        ('Top up', TxType.other),
        ('GoPay', TxType.qris),
        ('GoPay', TxType.card),
        ('Gopay dan OVO', TxType.topup),
      ]) {
        expect(
          topUpWallet(row(merchant, type: type)),
          isNull,
          reason: merchant,
        );
      }
      expect(topUpWallet(row('Top up gopay', bank: Bank.gopay)), isNull);
      expect(
        topUpWallet(txn('m', 1000, day(1), merchant: 'GoPay', manual: true)),
        Bank.gopay,
      );
      expect(
        topUpWallet(txn('m', 1000, day(1), merchant: 'Dana', manual: true)),
        isNull,
      );
      expect(
        topUpWallet(
          txn('i', 1000, day(1), merchant: 'Gopay', type: TxType.refund),
        ),
        isNull,
      );
    });
  });
}
