import 'dart:async';

import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_ledger.dart';

void main() {
  late FakeLedger repo;
  late LedgerController ledger;

  setUp(() {
    repo = FakeLedger(limits: {'food': 150000});
    ledger = LedgerController(repo, now: () => fakeNow);
  });

  test('anggaran dimuat bersama data lain', () async {
    await ledger.load();
    expect(ledger.budgets, {'food': 150000});
    expect(ledger.budgetsAvailable, isTrue);
  });

  test('gagal membaca anggaran (tabel belum ada): data lain tetap termuat', () async {
    repo.budgetError = StateError('relation "budgets" does not exist');
    await ledger.load();
    expect(ledger.loaded, isTrue);
    expect(ledger.error, isNull);
    expect(ledger.transactions, hasLength(5));
    expect(ledger.categories, hasLength(2));
    expect(ledger.budgets, isEmpty);
    expect(ledger.budgetsAvailable, isFalse);

    repo.budgetError = null;
    await ledger.load();
    expect(ledger.budgets, {'food': 150000});
    expect(ledger.budgetsAvailable, isTrue);
  });

  test('gagal membaca ulang: anggaran terakhir dipertahankan', () async {
    await ledger.load();
    final before = ledger.budgets;
    expect(before, isNotEmpty);
    repo.budgetError = StateError('jaringan putus');
    await ledger.load();
    expect(ledger.budgets, before);
    expect(ledger.budgetsAvailable, isTrue);
  });

  testWidgets('baca anggaran menggantung: data lain tetap termuat', (tester) async {
    repo.budgetGate = Completer<void>();
    unawaited(ledger.load());
    await tester.pump(const Duration(seconds: 11));
    expect(ledger.loaded, isTrue);
    expect(ledger.budgetsAvailable, isFalse);
    expect(ledger.transactions, isNotEmpty);
  });

  test('atur, ubah, hapus; gagal tulis mengembalikan pesan tetap', () async {
    await ledger.load();
    expect(await ledger.setBudget('shop', 200000), isNull);
    expect(await ledger.setBudget('food', 175000), isNull);
    expect(ledger.budgets, {'food': 175000, 'shop': 200000});
    expect(await ledger.removeBudget('food'), isNull);
    expect(ledger.budgets, {'shop': 200000});

    repo.writeError = StateError('rahasia');
    final message = await ledger.setBudget('food', 1000);
    expect(message, 'Belum tersimpan. Terjadi kesalahan. Coba lagi.');
    expect(ledger.budgets, {'shop': 200000});
  });
}
