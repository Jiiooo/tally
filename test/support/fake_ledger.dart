import 'dart:async';

import 'package:expense_tracker/data/bills.dart';
import 'package:expense_tracker/data/category_cleanup.dart';
import 'package:expense_tracker/data/csv_import.dart';
import 'package:expense_tracker/data/ledger_repository.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/data/transaction_repository.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';

/// Semua data fiktif. "Sekarang" tetap: 15 Des 2026.
final fakeNow = DateTime(2026, 12, 15, 20);

const food = Category(
    id: 'food', name: 'Makan & Minum', icon: 'restaurant', color: '#D9822B', systemKey: 'food');
const shop = Category(
    id: 'shop', name: 'Belanja', icon: 'shopping_bag', color: '#8E5BA8', systemKey: 'shopping');

Txn txn(
  String id,
  double amount,
  DateTime at, {
  String? merchant,
  TxType type = TxType.qris,
  Bank bank = Bank.mandiri,
  String? categoryId = 'food',
  bool internal = false,
  double fee = 0,
  bool manual = false,
  String categorySource = 'auto',
}) =>
    Txn(
      id: id,
      bank: bank,
      type: type,
      amount: amount,
      fee: fee,
      manual: manual,
      categorySource: categorySource,
      occurredAt: at,
      merchant: merchant,
      categoryId: categoryId,
      isInternal: internal,
      direction: type == TxType.refund ? Direction.inbound : Direction.out,
    );

List<Txn> sampleTransactions() => [
      txn('1', 37000, DateTime(2026, 12, 15, 19, 7), merchant: 'Warung Contoh'),
      txn('2', 500000, DateTime(2026, 12, 15, 9),
          merchant: 'Budi Fiktif', type: TxType.transfer, internal: true),
      txn('3', 20000, DateTime(2026, 12, 14, 12),
          merchant: 'Toko Rekaan', type: TxType.refund, bank: Bank.blu, categoryId: 'shop'),
      txn('4', 120000, DateTime(2026, 12, 14, 10),
          merchant: 'Toko Rekaan', type: TxType.card, bank: Bank.blu, categoryId: 'shop'),
      txn('5', 100000, DateTime(2026, 11, 20, 10), merchant: 'Kedai Lama'),
    ];

class FakeLedger implements LedgerRepository {
  FakeLedger({List<Txn>? items, this.failures = const [], Map<String, double>? limits})
      : items = items ?? sampleTransactions(),
        limits = {...?limits};

  /// Anggaran tersimpan. [budgetError] dilempar hanya saat membaca anggaran.
  final Map<String, double> limits;
  Object? budgetError;

  /// Menahan baca / tulis anggaran saja.
  Completer<void>? budgetGate;

  List<Txn> items;
  List<ParseFailure> failures;
  List<Category> cats = const [food, shop];

  /// Aturan tersimpan. [rulesError] dilempar hanya saat membaca aturan.
  final rules = <MerchantRule>[];
  Object? rulesError;

  /// Menahan tulis "Rapikan kategori".
  Completer<void>? assignGate;

  /// Dilempar oleh setiap baca / tulis.
  Object? readError;
  Object? writeError;

  /// Menahan baca, untuk keadaan memuat.
  Completer<void>? gate;

  final calls = <String>[];
  final added = <ManualEntry>[];

  Future<T> _read<T>(T value) async {
    await gate?.future;
    if (readError != null) throw readError!;
    return value;
  }

  void _write(String call) {
    if (writeError != null) throw writeError!;
    calls.add(call);
  }

  @override
  Future<List<Txn>> transactions() => _read(items);

  @override
  Future<List<Category>> categories() => _read(cats);

  @override
  Future<List<ParseFailure>> parseFailures() => _read(failures);

  @override
  Future<void> updateTransaction(String id,
          {required String? categoryId,
          required String? note,
          required bool categoryChanged}) async =>
      _write('update $id $categoryId $note${categoryChanged ? ' manual' : ''}');

  @override
  Future<void> restoreCategory(String id,
          {required String? categoryId, required String source}) async =>
      _write('restore $id $categoryId $source');

  @override
  Future<void> setInternal(String id, bool value) async => _write('internal $id $value');

  @override
  Future<void> addMerchantRule(String pattern, String categoryId) async =>
      _write('rule $pattern $categoryId');

  @override
  Future<List<MerchantRule>> merchantRules() async {
    if (rulesError != null) throw rulesError!;
    return _read([...rules]);
  }

  /// Meniru server, termasuk filter baris `auto`.
  @override
  Future<void> assignCategory(CategoryChange change) async {
    await assignGate?.future;
    _write('assign ${change.pattern} ${change.categoryId} '
        '${change.rows.map((r) => r.id).join(',')}');
    if (change.pattern case final pattern?) _setRule(pattern, change.categoryId);
    final ids = {for (final r in change.rows) r.id};
    items = [
      for (final t in items)
        ids.contains(t.id) && t.categorySource == 'auto'
            ? _recategorized(t, change.categoryId, change.manual ? 'manual' : 'auto')
            : t
    ];
  }

  @override
  Future<void> undoCategory(CategoryChange change) async {
    _write('undo ${change.pattern}');
    if (change.pattern case final pattern?) _setRule(pattern, change.previousRule);
    final before = {for (final r in change.rows) r.id: r};
    final source = change.manual ? 'manual' : 'auto';
    items = [
      for (final t in items)
        before[t.id] != null &&
                t.categoryId == change.categoryId &&
                t.categorySource == source
            ? _recategorized(t, before[t.id]!.categoryId, before[t.id]!.source)
            : t
    ];
  }

  void _setRule(String pattern, String? categoryId) {
    rules.removeWhere((r) => r.pattern == pattern);
    if (categoryId != null) rules.add((pattern: pattern, categoryId: categoryId));
  }

  Txn _recategorized(Txn t, String? categoryId, String source) => txn(
      t.id, t.amount, t.occurredAt,
      merchant: t.merchant,
      type: t.type,
      bank: t.bank,
      categoryId: categoryId,
      internal: t.isInternal,
      fee: t.fee,
      manual: t.manual,
      categorySource: source);

  @override
  Future<void> saveRule(String pattern, String categoryId) async {
    _write('saveRule $pattern $categoryId');
    _setRule(pattern, categoryId);
  }

  @override
  Future<void> deleteRule(String pattern) async {
    _write('deleteRule $pattern');
    _setRule(pattern, null);
  }

  /// Dilempar hanya saat menulis kategori (misalnya 23505 dari server).
  Object? categoryError;

  @override
  Future<String> createCategory(
      {required String name, required String icon, required String color}) async {
    if (categoryError != null) throw categoryError!;
    _write('createCategory $name $icon $color');
    final id = 'baru-${cats.length}';
    cats = [...cats, Category(id: id, name: name, icon: icon, color: color)];
    return id;
  }

  @override
  Future<void> updateCategory(String id,
      {required String name, required String icon, required String color}) async {
    if (categoryError != null) throw categoryError!;
    _write('updateCategory $id $name $icon $color');
    cats = [
      for (final c in cats)
        c.id == id
            ? Category(id: id, name: name, icon: icon, color: color, systemKey: c.systemKey)
            : c
    ];
  }

  /// Meniru fungsi `delete_category`.
  @override
  Future<void> deleteCategory(String id, String moveTo) async {
    _write('deleteCategory $id $moveTo');
    final dropRules = cats.any((c) => c.id == moveTo && c.isFallback);
    cats = [
      for (final c in cats)
        if (c.id != id) c
    ];
    items = [
      for (final t in items)
        t.categoryId == id ? _recategorized(t, moveTo, t.categorySource) : t
    ];
    for (final r in [...rules]) {
      if (r.categoryId == id) _setRule(r.pattern, dropRules ? null : moveTo);
    }
    limits.remove(id);
  }

  @override
  Future<void> resolveFailure(String id) async {
    _write('resolve $id');
    failures = failures.where((f) => f.id != id).toList();
  }

  @override
  Future<void> reopenFailure(String id) async => _write('reopen $id');

  @override
  Future<void> addManual(ManualEntry entry) async {
    _write('manual');
    added.add(entry);
  }

  @override
  Future<Map<String, double>> budgets() async {
    await budgetGate?.future;
    if (budgetError != null) throw budgetError!;
    return _read({...limits});
  }

  @override
  Future<void> setBudget(String categoryId, double amount) async {
    await budgetGate?.future;
    _write('budget $categoryId $amount');
    limits[categoryId] = amount;
  }

  @override
  Future<void> removeBudget(String categoryId) async {
    _write('unbudget $categoryId');
    limits.remove(categoryId);
  }

  /// Batch impor ke- (mulai 1) yang gagal; 0 = tidak ada.
  int failImportBatch = 0;
  final importBatches = <List<ImportedTxn>>[];
  final deletedBatches = <List<String>>[];

  /// Menahan tulis impor.
  Completer<void>? importGate;

  @override
  Future<List<String>> insertImported(List<ImportedTxn> rows) async {
    await importGate?.future;
    if (importBatches.length + 1 == failImportBatch) throw StateError('jaringan palsu');
    _write('import ${rows.length}');
    importBatches.add(rows);
    final ids = <String>[];
    for (final (:row, :categoryId, :categorySource) in rows) {
      final id = 'impor-${items.length}';
      ids.add(id);
      items = [
        ...items,
        Txn(
          id: id,
          bank: row.bank,
          type: row.type,
          amount: row.amount,
          fee: row.fee,
          direction: row.direction,
          isInternal: row.isInternal,
          occurredAt: row.occurredAt,
          merchant: row.merchant,
          referenceNo: row.referenceNo,
          foreignAmount: row.foreignAmount,
          note: row.note,
          categoryId: categoryId,
          categorySource: categorySource,
          manual: true,
        ),
      ];
    }
    return ids;
  }

  @override
  Future<void> deleteImported(List<String> ids) async {
    _write('deleteImported ${ids.length}');
    deletedBatches.add(ids);
    final gone = ids.toSet();
    items = items.where((t) => !(t.manual && gone.contains(t.id))).toList();
  }

  @override
  Future<void> deleteManualTransaction(String id) async {
    _write('delete $id');
    items = items.where((t) => t.id != id).toList();
  }

  /// Tagihan tersimpan. [billError] dilempar hanya saat membaca tagihan.
  final billRows = <Bill>[];
  Object? billError;
  var _billIds = 0;

  @override
  Future<List<Bill>> bills() async {
    if (billError != null) throw billError!;
    return _read([...billRows]);
  }

  @override
  Future<String> saveBill(Bill bill) async {
    _write('bill ${bill.name} ${bill.ignored ? 'ignored' : 'on'}');
    final id = bill.id ?? 'bill-${_billIds++}';
    final at = billRows.indexWhere((b) => b.id == id);
    final row = bill.copyWith(id: id);
    at < 0 ? billRows.add(row) : billRows[at] = row;
    return id;
  }

  @override
  Future<void> deleteBill(String id) async {
    _write('unbill $id');
    billRows.removeWhere((b) => b.id == id);
  }
}
