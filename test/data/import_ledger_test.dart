import 'package:expense_tracker/data/csv_import.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_ledger.dart';

/// [count] baris fiktif yang belum ada di akun.
ParsedCsv rows(int count, {String? category}) => (
  rows: [
    for (var i = 0; i < count; i++)
      ImportRow(
        bank: Bank.bni,
        type: TxType.qris,
        amount: 1000.0 + i,
        occurredAt: DateTime.utc(2026, 12, 1, 10),
        categoryName: category,
      ),
  ],
  unreadable: 0,
);

void main() {
  late FakeLedger repo;
  late LedgerController ledger;

  setUp(() {
    repo = FakeLedger();
    ledger = LedgerController(repo, now: () => fakeNow);
  });

  test('batch paling banyak 200; kategori baru sekali', () async {
    final r = await ledger.importRows(rows(450, category: 'Hobi'));
    expect((r.ids.length, r.total, r.error), (450, 450, null));
    expect(repo.importBatches.map((b) => b.length), [200, 200, 50]);
    expect(repo.calls.where((c) => c.startsWith('createCategory')), [
      'createCategory Hobi more_horiz ${repo.cats.last.color}',
    ]);
    expect(ledger.transactions, hasLength(455));
  });

  test('batch kedua gagal: yang tersimpan dipertahankan, mengulang aman', () async {
    repo.failImportBatch = 2;
    final r = await ledger.importRows(rows(250, category: 'Hobi'));
    expect((r.ids.length, r.total), (200, 250));
    expect(r.error, '200 dari 250 transaksi masuk. Coba lagi untuk sisanya.');
    expect(ledger.transactions, hasLength(205));
    repo.failImportBatch = 0;
    final again = await ledger.importRows(rows(250, category: 'Hobi'));
    expect((again.ids.length, again.error), (50, null));
    expect(repo.cats.where((c) => c.name == 'Hobi'), hasLength(1));
    expect(ledger.transactions, hasLength(255));
  });

  test('gagal sebelum ada yang masuk', () async {
    repo.writeError = StateError('x');
    final r = await ledger.importRows(rows(3));
    expect(r.ids, isEmpty);
    expect(r.error, startsWith('Belum tersimpan.'));
  });

  test('batalkan impor menghapus persis baris itu, per 100', () async {
    final r = await ledger.importRows(rows(250));
    final undo = await ledger.undoImport(r.ids);
    expect(undo.left, isEmpty);
    expect(undo.error, isNull);
    expect(repo.deletedBatches.map((b) => b.length), [100, 100, 50]);
    expect(ledger.transactions.map((t) => t.id), ['1', '2', '3', '4', '5']);
  });

  test('batalkan gagal: id yang belum terhapus dikembalikan', () async {
    final r = await ledger.importRows(rows(3));
    repo.writeError = StateError('x');
    final undo = await ledger.undoImport(r.ids);
    expect(undo.left, r.ids);
    expect(undo.error, isNotNull);
  });

  test('hapus yang masih tertunda diselesaikan sebelum menilai duplikat', () async {
    repo.items = [
      Txn(
        id: 'x',
        bank: Bank.bni,
        type: TxType.qris,
        amount: 1000,
        occurredAt: DateTime.utc(2026, 12, 1, 10),
        manual: true,
      ),
    ];
    await ledger.load();
    ledger.deleteLater('x');
    final plan = await ledger.previewImport(rows(1));
    expect(plan.rows, hasLength(1));
  });

  test('sudah keluar akun: tidak ada tulisan', () async {
    ledger.dispose();
    final r = await ledger.importRows(rows(3, category: 'Hobi'));
    expect(r.ids, isEmpty);
    final undo = await ledger.undoImport(['1']);
    expect(undo.left, ['1']);
    expect(repo.calls, isEmpty);
  });
}
