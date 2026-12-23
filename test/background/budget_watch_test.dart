import 'dart:async';

import 'package:expense_tracker/data/budget_watch.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_ledger.dart';

void main() {
  final december = DateTime(2026, 12, 15);
  const budgets = {'food': 100000.0};
  late List<(String, int)> said;
  var accept = true;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    said = [];
    accept = true;
  });

  // Instance baru tiap kali: tidak ada yang diingat di memori, seperti isolate
  // latar atau aplikasi yang baru dibuka lagi.
  Future<void> look(List<Txn> items, {DateTime? now, String user = 'u1'}) =>
      BudgetWatch(user).evaluate(
        transactions: items,
        budgets: budgets,
        known: (_) => true,
        now: now ?? december,
        deliver: (alerts) async {
          if (accept) said.addAll([for (final a in alerts) (a.status.categoryId, a.threshold)]);
          return accept;
        },
      );

  Txn spend(double amount, [DateTime? at]) => txn('$amount', amount, at ?? december);

  test('penilaian pertama hanya menyimpan titik awal', () async {
    await look([spend(90000)]);
    expect(said, isEmpty);
    await look([spend(90000), spend(20000)]);
    expect(said, [('food', 100)]);
  });

  test('mati sesudah sinkron, sebelum dimuat ulang: tetap diberitahukan', () async {
    await look([spend(10000)]);
    // Transaksi sudah tersimpan di server, tetapi aplikasi mati. Dibuka lagi:
    await look([spend(10000), spend(75000)]);
    expect(said, [('food', 80)]);
  });

  test('sudah diumumkan satu pihak, pihak lain tidak mengulang', () async {
    await look([spend(10000)]);
    await look([spend(85000)]);
    await look([spend(85000)]);
    await look([spend(10000)]);
    await look([spend(85000)]);
    expect(said, hasLength(1));
  });

  test('belum tersampaikan: titik awal tidak digeser, dicoba lagi', () async {
    await look([spend(10000)]);
    accept = false;
    await look([spend(85000)]);
    expect(said, isEmpty);
    accept = true;
    await look([spend(85000)]);
    expect(said, hasLength(1));
  });

  test('aplikasi dan latar menilai bersamaan: diumumkan sekali', () async {
    await look([spend(10000)]);
    final gate = Completer<void>();
    var delivered = 0;
    Future<void> slow() => const BudgetWatch('u1').evaluate(
      transactions: [spend(85000)],
      budgets: budgets,
      known: (_) => true,
      now: december,
      deliver: (_) async {
        delivered++;
        await gate.future;
        return true;
      },
    );
    final both = Future.wait([slow(), slow()]);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    gate.complete();
    await both;
    expect(delivered, 1);
  });

  test('bulan baru mulai dari nol dan catatan bulan lalu dibuang', () async {
    await look([spend(10000)]);
    await look([spend(85000)]);
    final january = DateTime(2027, 1, 2);
    await look([spend(85000), spend(90000, january)], now: january);
    expect(said, hasLength(2));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(BudgetWatch.alertsKey('u1')), ['2027-01|food|80']);
  });

  test('catatan tiap akun terpisah', () async {
    await look([spend(10000)]);
    await look([spend(85000)], user: 'u2');
    expect(said, isEmpty);
    await look([spend(85000)]);
    expect(said, hasLength(1));
  });
}
