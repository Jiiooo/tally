import 'package:supabase_flutter/supabase_flutter.dart';

import '../parsers/bank_parser.dart';
import '../core/limits.dart';
import '../core/wib.dart';
import 'categorizer.dart';
import 'models.dart';
import 'transaction_repository.dart';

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
  Future<void> resolveFailure(String id);
  Future<void> reopenFailure(String id);
  Future<void> addManual(ManualEntry entry);
  /// Hanya catatan manual; melempar bila tidak ada baris yang terhapus.
  Future<void> deleteManualTransaction(String id);
  /// Nominal anggaran bulanan per id kategori.
  Future<Map<String, double>> budgets();
  Future<void> setBudget(String categoryId, double amount);
  Future<void> removeBudget(String categoryId);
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
        .select('id, name, icon, color')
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
    String keyOf(String s) => clip(normalizePattern(s), maxRulePattern)!.trim();
    final key = keyOf(pattern);
    await _db.from('merchant_rules').upsert(
        {'user_id': userId, 'pattern': key, 'category_id': categoryId},
        onConflict: 'user_id,pattern');
    final ids = [
      for (final t in await _autoMerchants())
        if (keyOf(t.merchant) == key) t.id
    ];
    for (var i = 0; i < ids.length; i += 100) {
      await _db
          .from('transactions')
          .update({'category_id': categoryId})
          .eq('user_id', userId)
          .eq('category_source', 'auto')
          .inFilter('id', ids.skip(i).take(100).toList());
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
}
