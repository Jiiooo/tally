/// Aturan anggaran bulanan per kategori. Murni: tanpa Flutter dan tanpa I/O.
///
/// Satu nominal per kategori, sama tiap bulan, mengulang per bulan kalender
/// (WIB). "Terpakai" hanya datang dari `MonthStats.categories`, jadi top-up
/// dompet, refund, biaya, dan transfer internal mengikuti aturan yang sudah ada;
/// transaksi tidak pernah dijumlah sendiri di sini. Hitungan dalam sen (int).
library;

import '../core/formatters.dart';
import '../core/limits.dart';
import '../quick_entry/amount_parser.dart';
import '../core/language.dart';

/// Angka per kategori dari `MonthStats.categories`.
typedef CategoryAmounts = List<({String? id, double amount})>;

/// "Hampir habis" mulai persen ini; "lewat" baru di atas 100%.
const nearlyPercent = 80;

/// Jatah harian dibulatkan ke bawah ke kelipatan ini (Rp 1.000, dalam sen).
const _allowanceStep = 100000;

int toCents(double value) => (value * 100).round();

enum BudgetState { normal, nearly, over }

BudgetState budgetState(int spent, int limit) => spent > limit
    ? BudgetState.over
    : spent * 100 >= limit * nearlyPercent
    ? BudgetState.nearly
    : BudgetState.normal;

class BudgetStatus {
  const BudgetStatus({required this.categoryId, required this.limit, required this.spent});

  final String categoryId;

  /// Sen; selalu lebih dari 0.
  final int limit;

  /// Sen; tidak pernah negatif.
  final int spent;

  /// Negatif bila lewat.
  int get left => limit - spent;
  double get ratio => spent / limit;

  /// Dibulatkan ke bawah: 79,99% tetap 79.
  int get percent => spent * 100 ~/ limit;
  BudgetState get state => budgetState(spent, limit);
}

/// Sen per kategori; kategori yang negatif atau habis direfund dihitung 0.
Map<String, int> spentCents(CategoryAmounts categories) => {
  for (final c in categories)
    if (c.id != null && c.amount > 0) c.id!: toCents(c.amount),
};

/// Semua anggaran, yang paling terpakai (persentase) lebih dulu. Kategori tanpa
/// belanja tetap ada dengan 0.
List<BudgetStatus> budgetStatuses(Map<String, double> budgets, CategoryAmounts categories) {
  final spent = spentCents(categories);
  return [
    for (final e in budgets.entries)
      if (toCents(e.value) > 0)
        BudgetStatus(categoryId: e.key, limit: toCents(e.value), spent: spent[e.key] ?? 0),
  ]..sort((a, b) {
    final byRatio = b.ratio.compareTo(a.ratio);
    if (byRatio != 0) return byRatio;
    final bySpent = b.spent.compareTo(a.spent);
    return bySpent != 0 ? bySpent : a.categoryId.compareTo(b.categoryId);
  });
}

/// Total semua anggaran; null bila kurang dari dua. Satu kategori satu anggaran,
/// jadi tidak ada yang terhitung dua kali.
({int spent, int limit})? budgetTotal(List<BudgetStatus> statuses) => statuses.length < 2
    ? null
    : (
        spent: statuses.fold(0, (sum, s) => sum + s.spent),
        limit: statuses.fold(0, (sum, s) => sum + s.limit),
      );

/// Sisa hari di bulan [today] (jam dinding WIB), hari ini ikut dihitung.
int daysLeft(DateTime today) => DateTime(today.year, today.month + 1, 0).day - today.day + 1;

/// Jatah per hari dalam sen; null bila anggaran habis atau jatahnya di bawah Rp 1.000.
int? dailyAllowance(int left, int days) {
  if (left <= 0) return null;
  final perDay = left ~/ days;
  final rounded = perDay - perDay % _allowanceStep;
  return rounded > 0 ? rounded : null;
}

String _money(int cents) => Fmt.rupiah(cents / 100);

/// Baris keterangan di bawah batang anggaran.
String budgetLine(BudgetStatus status, int days) {
  if (status.state == BudgetState.over) return tr('Lewat ${_money(-status.left)}', 'Over by ${_money(-status.left)}');
  final perDay = dailyAllowance(status.left, days);
  return [
    if (status.state == BudgetState.nearly) ...[
      tr('Hampir habis', 'Almost used up'),
      tr('sisa ${_money(status.left)}', '${_money(status.left)} left'),
    ] else
      tr('Sisa ${_money(status.left)}', '${_money(status.left)} left'),
    tr('$days hari lagi', '${plural(days, 'day')} to go'),
    if (perDay != null) tr('± ${_money(perDay)}/hari', '± ${_money(perDay)}/day'),
  ].join(' · ');
}

/// Ambang yang sedang tercapai: 0, 80, atau 100 (100 berarti sudah lewat).
int _level(BudgetState state) => switch (state) {
  BudgetState.normal => 0,
  BudgetState.nearly => nearlyPercent,
  BudgetState.over => 100,
};

typedef BudgetAlert = ({BudgetStatus status, int threshold});

/// Kunci "sudah diberitahukan" per bulan, kategori, dan ambang.
String budgetAlertKey(DateTime month, String categoryId, int threshold) =>
    '${budgetMonthKey(month)}|$categoryId|$threshold';

String budgetMonthKey(DateTime month) => '${month.year}-${month.month.toString().padLeft(2, '0')}';

/// Ambang yang baru dilewati karena pemakaian naik dari [before] ke [after].
///
/// Keduanya dibandingkan terhadap batas yang berlaku sekarang, jadi mengatur
/// atau mengubah anggaran saja tidak memicu apa pun. [shown] berisi kunci yang
/// sudah diberitahukan; `keys` pada hasil adalah tambahan yang harus disimpan.
({List<BudgetAlert> alerts, Set<String> keys}) newlyCrossed({
  required Map<String, int> before,
  required List<BudgetStatus> after,
  required DateTime month,
  Set<String> shown = const {},
}) {
  final alerts = <BudgetAlert>[];
  final keys = <String>{};
  for (final status in after) {
    final level = _level(status.state);
    if (level <= _level(budgetState(before[status.categoryId] ?? 0, status.limit))) continue;
    if (shown.contains(budgetAlertKey(month, status.categoryId, level))) continue;
    alerts.add((status: status, threshold: level));
    // Melompat langsung ke "lewat" juga menutup ambang 80%.
    for (final t in const [nearlyPercent, 100]) {
      if (t <= level) keys.add(budgetAlertKey(month, status.categoryId, t));
    }
  }
  return (alerts: alerts, keys: keys);
}

/// Satu kalimat pendek untuk semua ambang yang baru dilewati; [alerts] tidak kosong.
String budgetAlertMessage(List<BudgetAlert> alerts, String Function(String categoryId) name) {
  final first = alerts.first.status;
  final text = alerts.first.threshold == 100
      ? tr('${name(first.categoryId)} lewat anggaran ${_money(-first.left)}',
          '${name(first.categoryId)} is over budget by ${_money(-first.left)}')
      : tr('${name(first.categoryId)} sudah ${first.percent}% dari anggaran',
          '${name(first.categoryId)} is at ${first.percent}% of its budget');
  final more = alerts.length - 1;
  return more == 0
      ? text
      : '$text · +${tr('$more kategori lain', plural(more, 'more category', 'more categories'))}';
}

/// Isi kolom anggaran: seluruhnya harus satu nominal yang diterima pembaca
/// nominal aplikasi ("1.500.000", "1,5jt", "500rb", "dua juta").
double? parseBudgetAmount(String input) {
  final s = input.trim();
  for (final a in [
    ...digitAmounts(s, english: isEnglish),
    ...spokenAmounts(s, english: isEnglish),
  ]) {
    if (a.start != 0 || a.end != s.length) continue;
    final value = toCents(a.value) / 100;
    return value > 0 && value <= maxBudget ? value : null;
  }
  return null;
}
