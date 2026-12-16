import 'package:supabase_flutter/supabase_flutter.dart';

import '../parsers/bank_parser.dart';
import 'models.dart';
import 'transaction_repository.dart';

/// Baca/tulis yang dipakai layar. Widget tidak memanggil Supabase langsung.
abstract class LedgerRepository {
  Future<List<Txn>> transactions();
  Future<List<Category>> categories();
  Future<List<ParseFailure>> parseFailures();
  Future<void> updateTransaction(String id, {required String? categoryId, required String? note});
  Future<void> setInternal(String id, bool value);
  Future<void> addMerchantRule(String pattern, String categoryId);
  Future<void> resolveFailure(String id);
  Future<void> addManual(ManualEntry entry);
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
              'reference_no, foreign_amount, category_id, note, source')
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
          {required String? categoryId, required String? note}) =>
      _db
          .from('transactions')
          .update({'category_id': categoryId, 'note': note})
          .eq('id', id)
          .eq('user_id', userId);

  @override
  Future<void> setInternal(String id, bool value) => _sync.setInternal(id, value);

  /// Satu aturan per pola: aturan lama untuk pola yang sama diganti.
  @override
  Future<void> addMerchantRule(String pattern, String categoryId) async {
    await _db.from('merchant_rules').delete().eq('user_id', userId).eq('pattern', pattern);
    await _db
        .from('merchant_rules')
        .insert({'user_id': userId, 'pattern': pattern, 'category_id': categoryId});
  }

  @override
  Future<void> resolveFailure(String id) => _db
      .from('parse_failures')
      .update({'resolved': true})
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
        'occurred_at': e.occurredAt.toUtc().toIso8601String(),
        'category_id': e.categoryId,
        'note': e.note,
        'source': 'manual',
        'gmail_message_id': e.gmailMessageId,
      }, onConflict: 'user_id,gmail_message_id', ignoreDuplicates: true);
}
