import 'package:expense_tracker/data/bills.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_ledger.dart';

/// Semua data fiktif.
void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  var id = 0;
  Txn pay(DateTime at, [double amount = 100000, String merchant = 'Listrik Contoh']) =>
      txn('t${id++}', amount, at, merchant: merchant);
  DateTime d(int y, int m, int day) => billDay(DateTime(y, m, day));

  /// Pembayaran berjarak [gaps] hari, berakhir di [last].
  List<Txn> spaced(List<int> gaps, {DateTime? last, List<double>? amounts}) {
    var day = last ?? DateTime(2026, 12, 10);
    final days = [day];
    for (final gap in gaps.reversed) {
      day = DateTime(day.year, day.month, day.day - gap);
      days.insert(0, day);
    }
    return [for (final (i, at) in days.indexed) pay(at, amounts?[i] ?? 100000)];
  }

  final today = DateTime(2026, 12, 15);
  List<BillSuggestion> detect(List<Txn> items, {List<Bill> bills = const [], DateTime? now}) =>
      detectBills(items, bills, now ?? today);

  group('deteksi', () {
    test('minimal tiga pembayaran', () {
      expect(detect(spaced([30])), isEmpty);
      expect(detect(spaced([30, 30])), hasLength(1));
    });

    for (final (gap, ok) in [(24, false), (25, true), (35, true), (36, false)]) {
      test('jeda $gap hari', () => expect(detect(spaced([30, gap])), hasLength(ok ? 1 : 0)));
    }

    test('satu jeda lama yang tidak teratur menggugurkan', () {
      expect(detect(spaced([60, 30, 30])), isEmpty);
    });

    test('nominal paling besar 1,5 kali paling kecil', () {
      expect(detect(spaced([30, 30], amounts: [100000, 150000, 120000])), hasLength(1));
      expect(detect(spaced([30, 30], amounts: [100000, 150000.01, 120000])), isEmpty);
    });

    test('pembayaran terakhir paling lama 45 hari lalu', () {
      final items = spaced([30, 30], last: DateTime(2026, 10, 31));
      expect(detect(items), hasLength(1));
      expect(detect(items, now: DateTime(2026, 12, 16)), isEmpty);
    });

    test('refund, transfer internal, uang masuk, dan tanpa nama tidak dihitung', () {
      final dates = [DateTime(2026, 10, 10), DateTime(2026, 11, 10), DateTime(2026, 12, 10)];
      for (final type in [true, false]) {
        expect(
          detect([
            for (final at in dates)
              txn(
                'x${id++}',
                100000,
                at,
                merchant: 'Listrik Contoh',
                internal: type,
                type: type ? TxType.transfer : TxType.refund,
              ),
          ]),
          isEmpty,
        );
      }
      expect(detect([for (final at in dates) pay(at, 100000, '  ')]), isEmpty);
    });

    test('empat bentuk tagihan: tanggal tetap, bergeser 27 hari, nominal berubah, kartu asing', () {
      final items = [
        for (var m = 9; m <= 11; m++) pay(DateTime(2026, m, 20), 309000, 'Air Contoh'),
        for (final at in [DateTime(2026, 10, 7), DateTime(2026, 11, 3), DateTime(2026, 11, 30)])
          pay(at, 55000, 'Pulsa Contoh'),
        for (final (m, a) in [(9, 272000.0), (10, 309000.0), (11, 290000.0)])
          pay(DateTime(2026, m, 18), a, 'Internet Contoh'),
        for (final (m, a) in [(10, 367212.34), (11, 372090.11), (12, 369000.5)])
          pay(DateTime(2026, m, 2), a, 'STREAMING.COM SG'),
        // Kafe yang sering didatangi bukan tagihan.
        for (var day = 1; day <= 85; day += 4) pay(DateTime(2026, 9, 1 + day), 30000, 'Kafe Contoh'),
      ];
      expect(detect(items).map((s) => s.name).toSet(), {
        'Air Contoh',
        'Pulsa Contoh',
        'Internet Contoh',
        'STREAMING.COM SG',
      });
    });

    test('dua pembayaran dalam sebulan menggugurkan', () {
      expect(detect([...spaced([30, 30]), pay(DateTime(2026, 11, 25))]), isEmpty);
    });

    test('yang sudah dijawab (aktif atau ditolak) tidak disarankan lagi', () {
      for (final ignored in [true, false]) {
        final bill = Bill(
          name: 'x',
          pattern: 'listrik contoh',
          ignored: ignored,
          createdOn: d(2026, 1, 1),
        );
        expect(detect(spaced([30, 30]), bills: [bill]), isEmpty);
      }
    });

    test('kalimat saran', () {
      final s = detect([
        pay(DateTime(2026, 9, 20), 272000, 'PLN POSTPAID'),
        pay(DateTime(2026, 10, 20), 309000, 'PLN POSTPAID'),
        pay(DateTime(2026, 11, 20), 300000, 'PLN POSTPAID'),
      ]).single;
      expect(s.title, 'PLN POSTPAID sepertinya tagihan bulanan');
      expect(s.detail, 'Dibayar sekitar tanggal 20, Rp 272.000 sampai Rp 309.000.');
    });
  });

  Bill pattern({DateTime? paid}) => Bill(
    id: 'p',
    name: 'Listrik Contoh',
    pattern: 'listrik contoh',
    lastPaidOn: paid,
    createdOn: d(2026, 1, 1),
  );
  Bill manual(int day, {DateTime? paid, DateTime? created}) => Bill(
    id: 'm',
    name: 'Kos Contoh',
    amount: 800000,
    dueDay: day,
    lastPaidOn: paid,
    createdOn: created ?? d(2026, 1, 1),
  );
  BillView view(Bill bill, DateTime now, [List<Txn> items = const []]) =>
      billViews([bill], items, now).single;

  group('jatuh tempo', () {
    test('tanggal 31: dipotong di Februari, kembali 31 sesudahnya', () {
      expect(view(manual(31, paid: d(2027, 1, 31)), d(2027, 2, 1)).due, d(2027, 2, 28));
      expect(view(manual(31, paid: d(2027, 2, 28)), d(2027, 3, 1)).due, d(2027, 3, 31));
      final items = [
        for (final at in [DateTime(2026, 12, 31), DateTime(2027, 1, 31), DateTime(2027, 2, 28)])
          pay(at),
      ];
      expect(view(pattern(), d(2027, 3, 1), items).due, d(2027, 3, 31));
    });

    test('tahun kabisat', () {
      expect(view(manual(30, paid: d(2028, 1, 30)), d(2028, 2, 1)).due, d(2028, 2, 29));
    });

    test('pergantian tahun', () {
      final v = view(pattern(), d(2026, 12, 28), [
        pay(DateTime(2026, 11, 3)),
        pay(DateTime(2026, 12, 3)),
      ]);
      expect((v.due, v.days), (d(2027, 1, 3), 6));
    });

    test('paket 28 hari: tiga jeda terakhir 26..29 memakai jeda, bukan bulan', () {
      final items = spaced([28, 28, 28], last: DateTime(2026, 12, 10));
      expect(view(pattern(), today, items).due, d(2027, 1, 7));
      // Dua jeda saja: bulan kalender.
      final two = spaced([28, 28], last: DateTime(2026, 12, 10));
      expect(view(pattern(), today, two).due!.month, 1);
      expect(view(pattern(), today, two).due, isNot(d(2027, 1, 7)));
    });

    test('pembayaran awal dan telat masuk periode terdekat', () {
      for (final paidDay in [15, 20, 26]) {
        final v = view(pattern(), DateTime(2026, 12, 27), [
          pay(DateTime(2026, 10, 20)),
          pay(DateTime(2026, 11, 20)),
          pay(DateTime(2026, 12, paidDay)),
        ]);
        expect(v.due!.month, 1, reason: 'dibayar tanggal $paidDay');
        expect(v.state, BillState.paid);
      }
      // Jatuh tempo 30, dibayar 2 Jan: milik Desember.
      expect(
        view(manual(30, paid: d(2027, 1, 2)), d(2027, 1, 5)).due,
        d(2027, 1, 30),
      );
    });

    test('tanpa tanda: tanggal pertama pada atau sesudah dibuat', () {
      expect(view(manual(20, created: d(2026, 12, 20)), d(2026, 12, 20)).due, d(2026, 12, 20));
      expect(view(manual(20, created: d(2026, 12, 21)), d(2026, 12, 21)).due, d(2027, 1, 20));
    });
  });

  group('keadaan', () {
    Bill kos() => manual(10, created: d(2026, 12, 1));

    test('menunggu, hari ini, lewat, periode berikutnya, berhenti', () {
      String at(DateTime now) => billStatusText(view(kos(), now));
      expect(at(d(2026, 12, 7)), '3 hari lagi');
      expect(at(d(2026, 12, 10)), 'Hari ini');
      expect(at(d(2026, 12, 12)), 'Lewat 2 hari, belum tercatat');
      expect(at(d(2026, 12, 20)), 'Lewat 10 hari, belum tercatat');
      expect(at(d(2026, 12, 21)), '20 hari lagi');
      expect(at(d(2027, 1, 20)), 'Lewat 10 hari, belum tercatat');
      expect(view(kos(), d(2027, 1, 21)).state, BillState.stopped);
      expect(currentBills(billViews([kos()], const [], d(2027, 1, 21))), isEmpty);
    });

    test('tanda dibayar, dan batalnya', () {
      final before = view(kos(), d(2026, 12, 12));
      expect(before.canMark, isTrue);
      final after = view(kos().copyWith(lastPaidOn: () => d(2026, 12, 12)), d(2026, 12, 12));
      expect((after.state, billStatusText(after)), (BillState.paid, 'Dibayar 12 Des'));
      expect(after.undoTo, (lastPaidOn: null));
    });

    test('terlalu awal: tombol tandai tidak ada', () {
      final bill = manual(31, created: d(2026, 12, 1));
      expect(view(bill, d(2026, 12, 16)).canMark, isFalse);
      expect(view(bill, d(2026, 12, 17)).canMark, isTrue);
    });

    test('tanda pada tagihan berhenti menghidupkannya lagi', () {
      final v = view(kos().copyWith(lastPaidOn: () => d(2027, 3, 10)), d(2027, 3, 10));
      expect(v.due, d(2027, 4, 10));
    });

    test('nominal: pembayaran terakhir bila berpola, isian bila tidak', () {
      expect(view(pattern(), today, [pay(DateTime(2026, 12, 1), 123000)]).cents, 12300000);
      expect(view(kos(), today).cents, 80000000);
      expect(view(pattern(), today).state, BillState.unknown);
    });

    test('urutan: lewat, terdekat, sudah dibayar; ringkasan bulan ini', () {
      final now = d(2026, 12, 15);
      final paid = manual(14, paid: d(2026, 12, 14)).copyWith(name: 'C');
      final late_ = manual(12, created: d(2026, 12, 1)).copyWith(name: 'B');
      final soon = manual(18, created: d(2026, 12, 1)).copyWith(name: 'A');
      final views = billViews([paid, soon, late_], const [], now);
      expect(views.map((v) => v.bill.name), ['B', 'A', 'C']);
      expect(billSummary(views, now), 'Sekitar Rp 1.600.000 lagi bulan ini');
      expect(billSummary(billViews([paid], const [], now), now),
          'Semua tagihan bulan ini sudah dibayar');
      final next = manual(5, created: d(2026, 12, 10));
      expect(billSummary(billViews([next], const [], now), now),
          'Tidak ada tagihan lagi bulan ini');
    });

    test('pengingat: hanya 0 sampai 2 hari, tidak yang sudah dibayar', () {
      int remind(Bill b, DateTime now) => billsToRemind(billViews([b], const [], now)).length;
      expect(remind(kos(), d(2026, 12, 7)), 0);
      expect(remind(kos(), d(2026, 12, 8)), 1);
      expect(remind(kos(), d(2026, 12, 10)), 1);
      expect(remind(kos(), d(2026, 12, 11)), 0);
      expect(remind(kos().copyWith(lastPaidOn: () => d(2026, 12, 8)), d(2026, 12, 8)), 0);
    });
  });

  group('tampilan perkiraan', () {
    List<Txn> paid(List<double> amounts) => spaced([30, 30], amounts: amounts);

    test('saran dibulatkan ke ribuan; ujung yang sama ditulis sekali', () {
      String detail(List<double> amounts) => detect(paid(amounts)).single.detail;
      expect(
        detail([409516.74, 417668.58, 412000]),
        'Dibayar sekitar tanggal 10, Rp 410.000 sampai Rp 418.000.',
      );
      expect(detail([99600, 100400, 100000]), 'Dibayar sekitar tanggal 10, Rp 100.000.');
      expect(detect(paid([409516.74, 417668.58, 412000])).single.minCents, 40951674);
    });

    test('tagihan berpola dibulatkan mulai Rp 10.000, isian sendiri persis', () {
      String? amount(double value) =>
          billAmountText(view(pattern(), today, [pay(DateTime(2026, 12, 1), value)]));
      expect(amount(10499.99), 'sekitar Rp 10.000');
      expect(amount(10500), 'sekitar Rp 11.000');
      expect(amount(9999), 'sekitar Rp 9.999');
      final own = Bill(name: 'Iuran', amount: 125500, dueDay: 20, createdOn: d(2026, 12, 1));
      expect(billAmountText(billViews([own], const [], today).single), 'sekitar Rp 125.500');
    });

    test('ringkasan: jumlahnya yang dibulatkan, bukan tiap tagihan', () {
      Bill own(String name) =>
          Bill(name: name, amount: 10400, dueDay: 20, createdOn: d(2026, 12, 1));
      final views = billViews([own('A'), own('B')], const [], today);
      expect(billSummary(views, today), 'Sekitar Rp 21.000 lagi bulan ini');
    });

    test('sehari lagi ditulis Besok', () {
      final own = Bill(name: 'Iuran', amount: 1000, dueDay: 16, createdOn: d(2026, 12, 1));
      expect(billStatusText(billViews([own], const [], today).single), 'Besok');
    });
  });
}
