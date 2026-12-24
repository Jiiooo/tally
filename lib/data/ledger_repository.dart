import 'package:supabase_flutter/supabase_flutter.dart';

import '../parsers/bank_parser.dart';
import '../core/wib.dart';
import 'bills.dart';
import 'categorizer.dart';
import 'category_cleanup.dart';
import 'csv_import.dart';
import 'models.dart';
import 'transaction_repository.dart';

const importBatch = 200;
/// Id ikut di alamat permintaan, jadi batasnya lebih kecil.
const deleteBatch = 100;

/// Baca/tulis yang dipakai layar. Widget tidak memanggil Supabase langsung.
abstract class LedgerRepository {
  Future<List<Txn>> transactions();
  Future<List<Category>> categories();
  Future<List<ParseFailure>> parseFailures();
  /// [categoryChanged] mengunci kategori dari kategorisasi otomatis.
  Future<void> updateTransaction(String id,
      {required String? categoryId, required String? note, required bool categoryChanged});
  /// Mengembalikan kategori beserta asalnya (untuk "Urungkan").
  Future<void> restoreCategory(String id, {required String? categoryId, required String source});
  Future<void> setInternal(String id, bool value);
  Future<void> addMerchantRule(String pattern, String categoryId);
  Future<List<MerchantRule>> merchantRules();
  /// Menyimpan aturan saja, tanpa mengubah transaksi (untuk "Urungkan").
  Future<void> saveRule(String pattern, String categoryId);
  /// Transaksi yang ada tidak diubah.
  Future<void> deleteRule(String pattern);
  /// Mengembalikan id kategori baru.
  Future<String> createCategory(
      {required String name, required String icon, required String color});
  Future<void> updateCategory(String id,
      {required String name, required String icon, required String color});
  /// Transaksi dan aturannya pindah ke [moveTo]; anggarannya ikut terhapus.
  Future<void> deleteCategory(String id, String moveTo);
  /// Aturan disimpan dulu: bila barisnya gagal, sinkron berikutnya menyusulkan.
  Future<void> assignCategory(CategoryChange change);
  /// Hanya baris yang kategorinya masih seperti yang dipasang [assignCategory].
  Future<void> undoCategory(CategoryChange change);
  Future<void> resolveFailure(String id);
  Future<void> reopenFailure(String id);
  Future<void> addManual(ManualEntry entry);
  /// Hanya catatan manual; melempar bila tidak ada baris yang terhapus.
  Future<void> deleteManualTransaction(String id);
  /// Satu permintaan (paling banyak [importBatch] baris); id baris barunya.
  Future<List<String>> insertImported(List<ImportedTxn> rows);
  /// Hanya catatan manual milik sendiri; paling banyak [deleteBatch] id.
  Future<void> deleteImported(List<String> ids);
  /// Nominal anggaran bulanan per id kategori.
  Future<Map<String, double>> budgets();
  Future<void> setBudget(String categoryId, double amount);
  Future<void> removeBudget(String categoryId);
  /// Semua baris tagihan, termasuk yang ditolak.
  Future<List<Bill>> bills();
  /// Tanpa id: baris baru, mengembalikan id-nya. Dengan id: ditimpa, atau dibuat
  /// lagi dengan id itu (untuk "Urungkan").
  Future<String> saveBill(Bill bill);
  Future<void> deleteBill(String id);
}

class SupabaseLedgerRepository implements LedgerRepository {
  SupabaseLedgerRepository(this._db, this.userId)
      : _sync = TransactionRepository(_db, userId);

  final SupabaseClient _db;
  final String userId;
  final TransactionRepository _sync;

  // semua transaksi dimuat sekaligus (ratusan per tahun); pindah ke
  // query per bulan bila sudah puluhan ribu.
  @override
  Future<List<Txn>> transactions() async {
    const page = 1000;
    final out = <Txn>[];
    while (true) {
      final rows = await _db
          .from('transactions')
          .select('id, bank, type, amount, fee, direction, is_internal, merchant, occurred_at, '
              'reference_no, foreign_amount, category_id, note, source, category_source')
          .eq('user_id', userId)
          // `order` di Supabase default-nya menurun: terbaru dulu.
          .order('occurred_at')
          .order('id')
          .range(out.length, out.length + page - 1);
      if (rows.isEmpty) return out;
      out.addAll(rows.map(Txn.fromRow));
    }
  }

  @override
  Future<List<Category>> categories() async {
    final rows = await _db
        .from('categories')
        .select('id, name, icon, color, system_key')
        .eq('user_id', userId)
        .order('created_at', ascending: true)
        .order('name', ascending: true);
    return rows.map(Category.fromRow).toList();
  }

  @override
  Future<List<ParseFailure>> parseFailures() async {
    final rows = await _db
        .from('parse_failures')
        .select('id, gmail_message_id, sender, subject, received_at')
        .eq('user_id', userId)
        .eq('resolved', false)
        .order('received_at', ascending: false);
    return rows.map(ParseFailure.fromRow).toList();
  }

  @override
  Future<void> updateTransaction(String id,
          {required String? categoryId,
          required String? note,
          required bool categoryChanged}) =>
      _db
          .from('transactions')
          .update({
            'category_id': categoryId,
            'note': note,
            if (categoryChanged) 'category_source': 'manual',
          })
          .eq('id', id)
          .eq('user_id', userId);

  @override
  Future<void> restoreCategory(String id, {required String? categoryId, required String source}) =>
      _db
          .from('transactions')
          .update({'category_id': categoryId, 'category_source': source})
          .eq('id', id)
          .eq('user_id', userId);

  @override
  Future<void> setInternal(String id, bool value) => _sync.setInternal(id, value);

  /// Satu aturan per pola, juga diterapkan ke transaksi lama dengan merchant
  /// yang sama selama kategorinya belum dipilih user.
  @override
  Future<void> addMerchantRule(String pattern, String categoryId) async {
    final key = ruleKey(pattern);
    await saveRule(key, categoryId);
    await _sync.setAutoCategory([
      for (final t in await _autoMerchants())
        if (ruleKey(t.merchant) == key) t.id
    ], categoryId);
  }

  @override
  Future<void> saveRule(String pattern, String categoryId) => _db.from('merchant_rules').upsert(
      {'user_id': userId, 'pattern': pattern, 'category_id': categoryId},
      onConflict: 'user_id,pattern');

  @override
  Future<List<MerchantRule>> merchantRules() => _sync.merchantRules();

  @override
  Future<void> deleteRule(String pattern) =>
      _db.from('merchant_rules').delete().eq('user_id', userId).eq('pattern', pattern);

  @override
  Future<String> createCategory(
      {required String name, required String icon, required String color}) async {
    final row = await _db
        .from('categories')
        .insert({'user_id': userId, 'name': name, 'icon': icon, 'color': color})
        .select('id')
        .single();
    return row['id'] as String;
  }

  @override
  Future<void> updateCategory(String id,
          {required String name, required String icon, required String color}) =>
      _db
          .from('categories')
          .update({'name': name, 'icon': icon, 'color': color})
          .eq('id', id)
          .eq('user_id', userId);

  @override
  Future<void> deleteCategory(String id, String moveTo) =>
      _db.rpc('delete_category', params: {'category': id, 'move_to': moveTo});

  @override
  Future<void> assignCategory(CategoryChange change) async {
    final pattern = change.pattern;
    if (pattern != null) await saveRule(pattern, change.categoryId);
    final ids = [for (final r in change.rows) r.id];
    for (var i = 0; i < ids.length; i += 100) {
      await _db
          .from('transactions')
          .update({
            'category_id': change.categoryId,
            if (change.manual) 'category_source': 'manual',
          })
          .eq('user_id', userId)
          .eq('category_source', 'auto')
          .inFilter('id', ids.skip(i).take(100).toList());
    }
  }

  @override
  Future<void> undoCategory(CategoryChange change) async {
    if (change.pattern case final pattern?) {
      if (change.previousRule case final previous?) {
        await saveRule(pattern, previous);
      } else {
        await deleteRule(pattern);
      }
    }
    final before = <(String?, String), List<String>>{};
    for (final r in change.rows) {
      (before[(r.categoryId, r.source)] ??= []).add(r.id);
    }
    for (final MapEntry(key: (category, source), value: ids) in before.entries) {
      for (var i = 0; i < ids.length; i += 100) {
        await _db
            .from('transactions')
            .update({'category_id': category, 'category_source': source})
            .eq('user_id', userId)
            .eq('category_id', change.categoryId)
            .eq('category_source', change.manual ? 'manual' : 'auto')
            .inFilter('id', ids.skip(i).take(100).toList());
      }
    }
  }

  Future<List<({String id, String merchant})>> _autoMerchants() async {
    const page = 1000;
    final out = <({String id, String merchant})>[];
    while (true) {
      final rows = await _db
          .from('transactions')
          .select('id, merchant')
          .eq('user_id', userId)
          .eq('category_source', 'auto')
          .order('id')
          .range(out.length, out.length + page - 1);
      if (rows.isEmpty) return out;
      out.addAll([
        for (final r in rows) (id: r['id'] as String, merchant: r['merchant'] as String? ?? '')
      ]);
    }
  }

  @override
  Future<void> resolveFailure(String id) => _setResolved(id, true);

  @override
  Future<void> reopenFailure(String id) => _setResolved(id, false);

  Future<void> _setResolved(String id, bool value) => _db
      .from('parse_failures')
      .update({'resolved': value})
      .eq('id', id)
      .eq('user_id', userId);

  @override
  Future<void> addManual(ManualEntry e) => _db.from('transactions').upsert({
        'user_id': userId,
        'bank': e.bank.name,
        'type': e.type.name,
        'amount': e.amount,
        'direction': (e.type == TxType.refund ? Direction.inbound : Direction.out).db,
        'merchant': e.merchant,
        'occurred_at': fromWib(e.occurredAt).toIso8601String(),
        'category_id': e.categoryId,
        if (e.categoryId != null) 'category_source': 'manual',
        'note': e.note,
        'source': 'manual',
        'gmail_message_id': e.gmailMessageId,
      }, onConflict: 'user_id,gmail_message_id', ignoreDuplicates: true);

  @override
  Future<void> deleteManualTransaction(String id) async {
    final rows = await _db
        .from('transactions')
        .delete()
        .eq('id', id)
        .eq('user_id', userId)
        .eq('source', 'manual')
        .select('id');
    if (rows.isEmpty) throw StateError('tidak ada transaksi manual yang terhapus');
  }

  @override
  Future<List<String>> insertImported(List<ImportedTxn> rows) async {
    final inserted = await _db
        .from('transactions')
        .insert([
          for (final (:row, :categoryId, :categorySource) in rows)
            {
              'user_id': userId,
              'bank': row.bank.name,
              'type': row.type.name,
              'amount': row.amount,
              'fee': row.fee,
              'direction': row.direction.db,
              'merchant': row.merchant,
              'occurred_at': fromWib(row.occurredAt).toIso8601String(),
              'reference_no': row.referenceNo,
              'foreign_amount': row.foreignAmount,
              'note': row.note,
              'category_id': categoryId,
              'category_source': categorySource,
              'is_internal': row.isInternal,
              'internal_source': 'manual',
              'source': 'manual',
              'gmail_message_id': null,
            }
        ])
        .select('id');
    return [for (final r in inserted) r['id'] as String];
  }

  @override
  Future<void> deleteImported(List<String> ids) => _db
      .from('transactions')
      .delete()
      .eq('user_id', userId)
      .eq('source', 'manual')
      .inFilter('id', ids);

  @override
  Future<Map<String, double>> budgets() async {
    final rows =
        await _db.from('budgets').select('category_id, amount').eq('user_id', userId);
    return {
      for (final r in rows) r['category_id'] as String: (r['amount'] as num).toDouble()
    };
  }

  @override
  Future<void> setBudget(String categoryId, double amount) => _db.from('budgets').upsert({
        'user_id': userId,
        'category_id': categoryId,
        'amount': amount,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id,category_id');

  @override
  Future<void> removeBudget(String categoryId) =>
      _db.from('budgets').delete().eq('user_id', userId).eq('category_id', categoryId);

  @override
  Future<List<Bill>> bills() async {
    final rows = await _db
        .from('bills')
        .select('id, name, pattern, amount, due_day, status, last_paid_on, created_at')
        .eq('user_id', userId)
        .order('created_at', ascending: true);
    return [
      for (final r in rows)
        Bill.fromRow(r, createdOn: toWib(DateTime.parse(r['created_at'] as String)))
    ];
  }

  @override
  Future<String> saveBill(Bill bill) async {
    String? date(DateTime? d) => d?.toIso8601String().substring(0, 10);
    final row = await _db
        .from('bills')
        .upsert({
          'id': ?bill.id,
          'user_id': userId,
          'name': bill.name,
          'pattern': bill.pattern,
          'amount': bill.amount,
          'due_day': bill.dueDay,
          'status': bill.ignored ? 'ignored' : 'on',
          'last_paid_on': date(bill.lastPaidOn),
          // Jam 12 WIB di hari itu, agar tanggalnya sama sesudah dibaca lagi.
          'created_at': '${date(bill.createdOn)}T05:00:00Z',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .select('id')
        .single();
    return row['id'] as String;
  }

  @override
  Future<void> deleteBill(String id) =>
      _db.from('bills').delete().eq('user_id', userId).eq('id', id);
}
