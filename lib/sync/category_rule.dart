import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../data/categorizer.dart';
import '../data/transaction_repository.dart';
import '../parsers/bank_parser.dart';

/// Aturan yang berlaku untuk [merchant]: pola terpanjang (seri: urut abjad).
MerchantRule? winningRule(String? merchant, Iterable<MerchantRule> rules) {
  if (merchant == null) return null;
  final name = normalizePattern(merchant);
  MerchantRule? best;
  for (final rule in rules) {
    // Bandingkan dulu: mencocokkan hanya bila bisa mengalahkan yang terbaik.
    if (best != null) {
      final longer = rule.pattern.length - best.pattern.length;
      if (longer < 0 || (longer == 0 && rule.pattern.compareTo(best.pattern) >= 0)) continue;
    }
    if (normalizedRuleMatches(rule.pattern, name)) best = rule;
  }
  return best;
}

/// Aturan user (terpanjang dulu), lalu kata kunci bawaan, lalu "Lainnya".
String? categoryFor(
  TxType type,
  String? merchant, {
  required bool isInternal,
  required List<MerchantRule> rules,
  required Map<String, String> categoryIds,
}) {
  return winningRule(merchant, rules)?.categoryId ??
      // Kategori bawaan yang sudah dihapus jatuh ke "Lainnya".
      categoryIds[defaultCategoryKey(type, merchant, isInternal: isInternal)] ??
      categoryIds[fallbackKey];
}

/// Isi ulang kategori baris yang masih "Lainnya" dan belum diubah user.
Future<void> recategorize(TransactionRepository repository) async {
  try {
    final ids = await repository.categoryIds();
    final fallback = ids[fallbackKey];
    if (fallback == null) return;
    final rules = await repository.merchantRules();
    final changes = <String, List<String>>{};
    for (final row in await repository.autoCategoryRows(fallback)) {
      final next = categoryFor(row.type, row.merchant,
          isInternal: row.isInternal, rules: rules, categoryIds: ids);
      if (next != null && next != fallback) changes.putIfAbsent(next, () => []).add(row.id);
    }
    for (final MapEntry(key: category, value: rows) in changes.entries) {
      await repository.setAutoCategory(rows, category);
    }
  } on PostgrestException catch (e) {
    // Kolom category_source belum ada (migrasi belum diterapkan): lewati.
    if (e.code != '42703') rethrow;
    debugPrint('backfill kategori dilewati: migrasi belum diterapkan');
  }
}
