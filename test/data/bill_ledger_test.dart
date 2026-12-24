import 'package:expense_tracker/data/bills.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_ledger.dart';

/// Semua data fiktif. "Sekarang" = 15 Des 2026.
void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  Future<(LedgerController, FakeLedger)> load({Object? error}) async {
    final fake = FakeLedger(items: [
      for (var m = 10; m <= 12; m++)
        txn('$m', 100000, DateTime(2026, m, 5), merchant: 'Listrik Contoh'),
    ])..billError = error;
    final ledger = LedgerController(fake, now: () => fakeNow);
    await ledger.load();
    return (ledger, fake);
  }

  test('tabel belum ada: fiturnya tidak tampil, yang lain tetap termuat', () async {
    final (ledger, _) = await load(error: StateError('tidak ada tabel'));
    expect(ledger.loaded, isTrue);
    expect(ledger.error, isNull);
    expect(ledger.billsAvailable, isFalse);
    expect(ledger.billSuggestions, isEmpty);
    expect(ledger.billList, isEmpty);
  });

  test('gagal baca ulang mempertahankan yang terakhir', () async {
    final (ledger, fake) = await load();
    await ledger.answerSuggestion(ledger.billSuggestions.single, remind: true);
    fake.billError = StateError('putus');
    await ledger.load();
    expect(ledger.billsAvailable, isTrue);
    expect(ledger.billList, hasLength(1));
  });

  test('saran: ya lalu urungkan, bukan lalu urungkan', () async {
    final (ledger, fake) = await load();
    for (final remind in [true, false]) {
      final result = await ledger.answerSuggestion(ledger.billSuggestions.single, remind: remind);
      expect(result.error, isNull);
      expect(ledger.billSuggestions, isEmpty);
      expect(ledger.billList, hasLength(remind ? 1 : 0));
      expect(await result.undo(), isNull);
      expect(ledger.billSuggestions, hasLength(1));
      expect(fake.billRows, isEmpty);
    }
  });

  test('hapus tagihan berpola tidak memunculkan saran lagi, dan bisa diurungkan', () async {
    final (ledger, fake) = await load();
    await ledger.answerSuggestion(ledger.billSuggestions.single, remind: true);
    final removed = await ledger.removeBill(ledger.billList.single.bill);
    expect(ledger.billList, isEmpty);
    expect(ledger.billSuggestions, isEmpty);
    expect(fake.billRows.single.ignored, isTrue);
    await removed.undo();
    expect(ledger.billList, hasLength(1));
  });

  test('tagihan isian: tambah, tandai (tanpa transaksi), batalkan, hapus, urungkan', () async {
    final (ledger, fake) = await load();
    await ledger.saveBill(
        Bill(name: 'Kos Contoh', amount: 800000, dueDay: 17, createdOn: billDay(fakeNow)));
    final rows = fake.items.length;
    await ledger.markBillPaid(ledger.billList.single.bill);
    expect(ledger.billList.single.state, BillState.paid);
    expect(fake.items, hasLength(rows));
    expect(fake.added, isEmpty);
    await ledger.unmarkBill(ledger.billList.single);
    expect(ledger.billList.single.state, BillState.upcoming);
    final removed = await ledger.removeBill(ledger.billList.single.bill);
    expect(fake.billRows, isEmpty);
    await removed.undo();
    expect(fake.billRows.single.name, 'Kos Contoh');
  });

  test('gagal menulis: pesan, tidak ada yang berubah', () async {
    final (ledger, fake) = await load();
    fake.writeError = StateError('putus');
    final result = await ledger.answerSuggestion(ledger.billSuggestions.single, remind: true);
    expect(result.error, startsWith('Belum tersimpan.'));
    expect(ledger.billSuggestions, hasLength(1));
  });
}
