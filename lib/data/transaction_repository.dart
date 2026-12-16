import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/limits.dart';
import '../parsers/bank_parser.dart';

typedef MerchantRule = ({String pattern, String categoryId});
typedef CategoryRow = ({String id, TxType type, String? merchant, bool isInternal});
typedef TransferRow = ({String id, TxType type, String? merchant, bool isInternal});

/// Akses tabel milik user (RLS). Semua tulis dari sync bersifat
/// ignore-duplicates: edit user tidak pernah ditimpa.
class TransactionRepository {
  TransactionRepository(this._db, this.userId);

  final SupabaseClient _db;
  final String userId;

  /// false bila email ini sudah pernah disimpan.
  Future<bool> insertTransaction(
    ParsedTransaction t, {
    required String gmailMessageId,
    required String? categoryId,
    required bool isInternal,
  }) async {
    final rows = await _db.from('transactions').upsert({
      'user_id': userId,
      'bank': t.bank.name,
      'type': t.type.name,
      'amount': t.amount,
      'fee': t.fee,
      'direction': t.direction.db,
      'is_internal': isInternal,
      'merchant': clip(t.merchant, maxMerchant),
      'occurred_at': t.occurredAt.toIso8601String(),
      'reference_no': clip(t.referenceNo, maxReferenceNo),
      'foreign_amount': clip(t.foreignAmount, maxForeignAmount),
      'category_id': categoryId,
      'source': 'email',
      'gmail_message_id': gmailMessageId,
    }, onConflict: 'user_id,gmail_message_id', ignoreDuplicates: true).select('id');
    return rows.isNotEmpty;
  }

  /// Hanya metadata, tanpa isi email.
  Future<void> insertParseFailure({
    required String gmailMessageId,
    required String sender,
    required String subject,
    DateTime? receivedAt,
  }) =>
      _db.from('parse_failures').upsert({
        'user_id': userId,
        'gmail_message_id': gmailMessageId,
        'sender': clip(sender, maxSender),
        'subject': clip(subject, maxSubject),
        'received_at': receivedAt?.toUtc().toIso8601String(),
      }, onConflict: 'user_id,gmail_message_id', ignoreDuplicates: true);

  Future<DateTime?> lastSyncedAt() async {
    final row = await _db
        .from('sync_state')
        .select('last_synced_at')
        .eq('user_id', userId)
        .maybeSingle();
    final value = row?['last_synced_at'] as String?;
    return value == null ? null : DateTime.parse(value).toUtc();
  }

  Future<void> saveLastSyncedAt(DateTime at) => _db.from('sync_state').upsert(
      {'user_id': userId, 'last_synced_at': at.toUtc().toIso8601String()},
      onConflict: 'user_id');

  Future<List<MerchantRule>> merchantRules() async {
    final rows = await _db.from('merchant_rules').select('pattern, category_id').eq('user_id', userId);
    return [
      for (final r in rows)
        (pattern: r['pattern'] as String, categoryId: r['category_id'] as String)
    ];
  }

  /// Nama kategori -> id.
  Future<Map<String, String>> categoryIds() async {
    final rows = await _db.from('categories').select('id, name').eq('user_id', userId);
    return {for (final r in rows) r['name'] as String: r['id'] as String};
  }

  /// Baris berkategori [categoryId] yang kategorinya belum diubah user.
  Future<List<CategoryRow>> autoCategoryRows(String categoryId) async {
    const page = 1000;
    final out = <CategoryRow>[];
    while (true) {
      final rows = await _db
          .from('transactions')
          .select('id, type, merchant, is_internal')
          .eq('user_id', userId)
          .eq('category_source', 'auto')
          .eq('category_id', categoryId)
          .order('id')
          .range(out.length, out.length + page - 1);
      if (rows.isEmpty) return out;
      out.addAll([
        for (final r in rows)
          (
            id: r['id'] as String,
            type: TxType.values.byName(r['type'] as String),
            merchant: r['merchant'] as String?,
            isInternal: r['is_internal'] as bool,
          )
      ]);
    }
  }

  /// Tidak menyentuh baris yang kategorinya dipilih user.
  Future<void> setAutoCategory(List<String> ids, String categoryId) async {
    for (var i = 0; i < ids.length; i += 100) {
      await _db
          .from('transactions')
          .update({'category_id': categoryId})
          .eq('user_id', userId)
          .eq('category_source', 'auto')
          .inFilter('id', ids.skip(i).take(100).toList());
    }
  }

  Future<List<String>> aliases() async {
    final rows = await _db.from('own_aliases').select('alias').eq('user_id', userId).order('alias');
    return [for (final r in rows) r['alias'] as String];
  }

  Future<void> addAlias(String alias) => _db.from('own_aliases').upsert(
      {'user_id': userId, 'alias': alias},
      onConflict: 'user_id,alias', ignoreDuplicates: true);

  Future<void> removeAlias(String alias) =>
      _db.from('own_aliases').delete().eq('user_id', userId).eq('alias', alias);

  /// Koreksi user per transaksi (dipakai layar transaksi di M5).
  Future<void> setInternal(String transactionId, bool value) => _db
      .from('transactions')
      .update({'is_internal': value, 'internal_source': 'manual'})
      .eq('id', transactionId)
      .eq('user_id', userId);

  /// Semua transfer/BI-FAST/top-up yang belum dikoreksi user.
  Future<List<TransferRow>> autoTransferRows() async {
    // PostgREST membatasi jumlah baris per permintaan, jadi dibaca per halaman.
    const page = 1000;
    final out = <TransferRow>[];
    while (true) {
      final rows = await _db
          .from('transactions')
          .select('id, type, merchant, is_internal')
          .eq('user_id', userId)
          .eq('internal_source', 'auto')
          .inFilter('type', [TxType.transfer.name, TxType.bifast.name, TxType.topup.name])
          .order('id')
          .range(out.length, out.length + page - 1);
      if (rows.isEmpty) return out;
      out.addAll([
        for (final r in rows)
          (
            id: r['id'] as String,
            type: TxType.values.byName(r['type'] as String),
            merchant: r['merchant'] as String?,
            isInternal: r['is_internal'] as bool,
          )
      ]);
    }
  }

  /// Tidak menyentuh baris `manual`, juga bila user mengoreksi di tengah jalan.
  Future<void> setAutoInternal(List<String> ids, bool value) async {
    for (var i = 0; i < ids.length; i += 100) {
      await _db
          .from('transactions')
          .update({'is_internal': value})
          .eq('user_id', userId)
          .eq('internal_source', 'auto')
          .inFilter('id', ids.skip(i).take(100).toList());
    }
  }
}
