import 'package:expense_tracker/data/dashboard_stats.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/data/trends.dart';
import 'package:expense_tracker/features/trends/trend_text.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_ledger.dart';

var _id = 0;
Txn at(int year, int month, int day, double amount,
        {String? category = 'food',
        TxType type = TxType.qris,
        Bank bank = Bank.mandiri,
        String? merchant,
        bool internal = false}) =>
    txn('t${_id++}', amount, DateTime(year, month, day, 10),
        categoryId: category, type: type, bank: bank, merchant: merchant, internal: internal);

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  final now = DateTime(2026, 12, 23, 12);

  test('angka per bulan sama dengan MonthStats: refund, internal, top-up tertutup', () {
    final rows = [
      at(2026, 10, 1, 100000),
      at(2026, 10, 5, 200000, category: 'shop', merchant: 'Top up GoPay', type: TxType.topup),
      at(2026, 10, 6, 150000, bank: Bank.gopay),
      at(2026, 10, 7, 30000, type: TxType.refund),
      at(2026, 10, 8, 900000, internal: true, type: TxType.transfer),
      at(2026, 11, 9, 50000, category: 'shop'),
      at(2026, 11, 10, 80000, category: 'shop', type: TxType.refund),
      at(2026, 12, 2, 70000),
    ];
    final trends = Trends.of(rows, now, 6);
    expect([for (final m in trends.months) m.month.month], [10, 11, 12]);
    for (final m in trends.months) {
      final stats = MonthStats.of(rows, m.month, today: now);
      expect(m.total, stats.total, reason: '${m.month}');
      expect(m.categories, {for (final c in stats.categories) c.id: c.amount});
    }
    expect(trends.months[1].total, -30000);
  });

  test('bulan pertama sebagian bila mulai sesudah tanggal 3; bulan kosong dihitung 0', () {
    final late = Trends.of([at(2026, 9, 4, 900000), at(2026, 11, 20, 100000)], now, 6);
    expect([for (final m in late.months) (m.month.month, m.total, m.partial)],
        [(9, 900000.0, true), (10, 0.0, false), (11, 100000.0, false), (12, 0.0, false)]);
    expect(late.average(), 50000);
    expect(late.dataMonths, 2);

    final early = Trends.of([at(2026, 9, 3, 900000), at(2026, 12, 1, 1000)], now, 6);
    expect(early.months.first.partial, isFalse);
    expect(early.average(), 300000);
  });

  test('jendela 6 atau 12 bulan; data sebelum jendela tidak membuat bulan sebagian', () {
    final rows = [at(2025, 1, 20, 1000), at(2026, 12, 1, 2000)];
    expect(Trends.of(rows, now, 6).months, hasLength(6));
    expect(Trends.of(rows, now, 12).months, hasLength(12));
    expect(Trends.of(rows, now, 12).months.any((m) => m.partial), isFalse);
    expect(Trends.of(const [], now, 6).months, isEmpty);
  });

  test('bulan berjalan dibanding sampai tanggal yang sama', () {
    final rows = [
      at(2026, 10, 1, 100000),
      at(2026, 10, 28, 500000),
      at(2026, 11, 23, 300000),
      at(2026, 11, 24, 500000),
      at(2026, 12, 5, 224000),
    ];
    final trends = Trends.of(rows, now, 6);
    final c = trends.compare()!;
    expect((c.average, c.months, c.percent), (200000.0, 2, 12));
    expect(trends.average(), 700000);
    expect(trendSentence(trends),
        'Bulan ini Rp 224 rb, 12% lebih tinggi dibanding rata-rata 2 bulan sampai tanggal 23.');
  });

  test('Februari dibanding tanggal 31: bulan pendek dihitung penuh', () {
    final rows = [at(2027, 2, 1, 100000), at(2027, 2, 28, 100000), at(2027, 3, 31, 205000)];
    final c = Trends.of(rows, DateTime(2027, 3, 31, 12), 6).compare()!;
    expect((c.average, c.same, c.onlyMonth?.month), (200000.0, true, 2));
    expect(comparisonText(c, 31), 'kurang lebih sama dibanding Februari sampai tanggal 31');
  });

  test('tanpa bulan penuh tidak ada pembanding', () {
    final trends = Trends.of([at(2026, 11, 20, 1000), at(2026, 12, 2, 1000)], now, 6);
    expect(trends.compare(), isNull);
    expect(trends.average(), isNull);
    expect(trendSentence(trends), contains('Belum ada bulan penuh'));
  });

  test('kategori: baru, belum ada di periode itu, dan urutan', () {
    final rows = [
      at(2026, 11, 1, 100000, category: 'lama'),
      at(2026, 11, 30, 400000, category: 'akhir'),
      at(2026, 12, 2, 50000, category: 'baru'),
      at(2026, 12, 3, 20000, category: 'akhir'),
    ];
    final trends = Trends.of(rows, now, 6);
    String text(String id) => comparisonText(trends.compare((id: id))!, trends.day);
    expect(text('baru'), 'baru bulan ini');
    expect(text('akhir'), 'belum ada di November sampai tanggal 23');
    expect(text('lama'), '100% lebih rendah dibanding November sampai tanggal 23');
    expect(trends.categoryIds, ['baru', 'akhir', 'lama']);
  });

  test('cache: sama sampai data atau tanggal berganti', () async {
    var clock = DateTime(2026, 12, 31, 23);
    final ledger = LedgerController(FakeLedger(), now: () => clock);
    await ledger.load();
    final first = ledger.trends(6);
    expect(identical(ledger.trends(6), first), isTrue);
    clock = DateTime(2027, 1, 1);
    expect(ledger.trends(6).running!.month, DateTime(2027));
    final january = ledger.trends(6);
    await ledger.load();
    expect(identical(ledger.trends(6), january), isFalse);
  });

  test('nominal ringkas', () {
    expect(monthName(DateTime(2026, 5)), 'Mei');
    expect(trendSentence(Trends.of([at(2026, 11, 1, 1), at(2026, 12, 1, 5500000)], now, 6)),
        startsWith('Bulan ini Rp 5,5 jt'));
  });
}
