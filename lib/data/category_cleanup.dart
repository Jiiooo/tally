/// "Rapikan kategori": nama merchant yang masih di "Lainnya", dikelompokkan agar
/// cukup dipilah sekali per nama. Semua fungsi pure.
library;

import '../parsers/bank_parser.dart';
import '../sync/category_rule.dart';
import 'categorizer.dart';
import 'models.dart';
import 'totals.dart';
import 'transaction_repository.dart' show MerchantRule;

class CleanupGroup {
  CleanupGroup(this.key, this.transactions)
      : name = transactions.first.merchant!.trim(),
        total = spendingTotal(transactions.map((t) => t.spending));

  /// Bentuk yang disimpan sebagai pola aturan.
  final String key;

  /// Ejaan terbaru.
  final String name;

  /// Terbaru dulu.
  final List<Txn> transactions;
  final double total;
  int get count => transactions.length;
}

typedef Cleanup = ({List<CleanupGroup> groups, int nameless});

/// Terbesar dulu, lalu nama.
int compareGroups(CleanupGroup a, CleanupGroup b) {
  final byTotal = b.total.compareTo(a.total);
  return byTotal != 0 ? byTotal : a.key.compareTo(b.key);
}

/// Baris yang belum punya kategori: "Lainnya" atau kosong, bukan pilihan user.
bool Function(Txn) _candidateIn(List<Category> categories) {
  final sorted = {
    for (final c in categories)
      if (!c.isFallback) c.id
  };
  return (t) =>
      t.categorySource == 'auto' &&
      !t.isInternal &&
      (t.direction == Direction.out || t.isRefund) &&
      !sorted.contains(t.categoryId);
}

/// [transactions] sudah dihitung top-up-nya.
Cleanup cleanupGroups(
    Iterable<Txn> transactions, List<Category> categories, List<MerchantRule> rules) {
  final candidate = _candidateIn(categories);
  final kept = {
    for (final c in categories)
      if (c.isFallback) c.id
  };
  final byName = <String, List<Txn>>{};
  var nameless = 0;
  for (final t in transactions) {
    if (!candidate(t)) continue;
    final key = ruleKey(t.merchant ?? '');
    if (key.isEmpty) {
      nameless++;
    } else {
      (byName[key] ??= []).add(t);
    }
  }
  // Dinormalkan sekali, bukan sekali per nama.
  final keepRules = [
    for (final r in rules)
      if (kept.contains(r.categoryId))
        (pattern: r.pattern, phrase: normalizePattern(r.pattern))
  ];
  // "Tetap Lainnya" menang hanya bila salah satu aturannya cocok; selain itu
  // aturan lain tidak perlu diperiksa.
  bool decided(String key) =>
      keepRules.any(
          (r) => key.contains(r.phrase) && normalizedRuleMatches(r.pattern, key)) &&
      kept.contains(winningRule(key, rules)?.categoryId);
  final groups = [
    for (final MapEntry(:key, value: rows) in byName.entries)
      // Aturan ke "Lainnya" = user sudah memutuskan "Tetap Lainnya".
      if (rows.any((t) => t.direction == Direction.out) && !decided(key))
        CleanupGroup(key, rows..sort((a, b) => b.occurredAt.compareTo(a.occurredAt)))
  ]..sort(compareGroups);
  return (groups: groups, nameless: nameless);
}

/// Aturan [rule] dipindah ke [categoryId]: ikut pindah baris `auto` yang memang
/// dipegangnya (di kategori lamanya dan pola ini yang menang), tidak pernah baris
/// pilihan user.
CategoryChange planRuleMove(
  MerchantRule rule,
  String categoryId, {
  required Iterable<Txn> transactions,
  required List<MerchantRule> rules,
}) => CategoryChange(
      pattern: rule.pattern,
      previousRule: rule.categoryId,
      categoryId: categoryId,
      rows: [
        for (final t in transactions)
          if (t.categorySource == 'auto' &&
              t.categoryId == rule.categoryId &&
              winningRule(t.merchant, rules)?.pattern == rule.pattern)
            (id: t.id, categoryId: t.categoryId, source: t.categorySource)
      ],
    );

/// Satu pilihan kategori untuk satu nama, lengkap dengan keadaan sebelumnya.
class CategoryChange {
  const CategoryChange({
    required this.pattern,
    required this.previousRule,
    required this.categoryId,
    required this.rows,
  });

  /// Pola aturan yang disimpan; null bila namanya terlalu pendek untuk aturan.
  final String? pattern;

  /// Kategori aturan lama untuk pola ini, null bila belum ada.
  final String? previousRule;
  final String categoryId;
  final List<({String id, String? categoryId, String source})> rows;

  /// Tanpa aturan, baris dikunci sebagai pilihan user.
  bool get manual => pattern == null;
}

/// Baris yang ikut berubah. Aturan cocok per kata, jadi "warung contoh" juga
/// memindahkan "warung contoh 87" sekarang, bukan diam-diam saat sinkron.
CategoryChange planAssignment(
  String key,
  String categoryId, {
  required Iterable<Txn> transactions,
  required List<Category> categories,
  required List<MerchantRule> rules,
}) {
  final byRule = canBeRule(key);
  final next = [
    for (final r in rules)
      if (r.pattern != key) r,
    (pattern: key, categoryId: categoryId),
  ];
  final candidate = _candidateIn(categories);
  return CategoryChange(
    pattern: byRule ? key : null,
    previousRule:
        byRule ? rules.where((r) => r.pattern == key).firstOrNull?.categoryId : null,
    categoryId: categoryId,
    rows: [
      for (final t in transactions)
        if (candidate(t) &&
            (ruleKey(t.merchant ?? '') == key ||
                (byRule && winningRule(t.merchant, next)?.pattern == key)))
          (id: t.id, categoryId: t.categoryId, source: t.categorySource)
    ],
  );
}
