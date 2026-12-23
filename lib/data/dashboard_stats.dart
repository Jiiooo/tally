import '../parsers/bank_parser.dart';
import 'models.dart';
import 'top_up.dart';
import 'totals.dart';
import 'trends.dart';

bool sameMonth(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;

/// Total pengeluaran bersih (lihat [spendingTotal]).
double netTotal(Iterable<Txn> items) => spendingTotal(items.map((t) => t.spending));

/// Angka-angka Ringkasan untuk satu bulan.
class MonthStats {
  MonthStats._(this.month, this.total, this.previousTotal, this.previousIncomplete,
      this.partial, this.categories, this.daily);

  /// Bila [month] adalah bulan [today], pembandingnya tanggal 1 s.d. tanggal hari
  /// ini di bulan lalu; bulan yang sudah lewat dibandingkan penuh.
  ///
  /// [all] berisi semua sumber; [bank] menyaring sesudah top-up dompet dihitung,
  /// yang berlaku di dalam tiap jendela yang dibandingkan.
  factory MonthStats.of(List<Txn> all, DateTime month, {DateTime? today, Bank? bank}) {
    final first = DateTime(month.year, month.month);
    final previous = DateTime(month.year, month.month - 1);
    List<Txn> window(bool Function(Txn) inWindow) => applyTopUps(all.where(inWindow))
        .where((t) => bank == null || t.bank == bank)
        .toList();
    final current = window((t) => sameMonth(t.occurredAt, first));

    final byCategory = <String?, List<Txn>>{};
    final byDay = <int, List<Txn>>{};
    for (final t in current) {
      byCategory.putIfAbsent(t.categoryId, () => []).add(t);
      byDay.putIfAbsent(t.occurredAt.day, () => []).add(t);
    }
    final categories = [
      for (final e in byCategory.entries) (id: e.key, amount: netTotal(e.value))
    ].where((c) => c.amount > 0).toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));
    final days = DateTime(month.year, month.month + 1, 0).day;
    final daily = [
      for (var d = 1; d <= days; d++) netTotal(byDay[d] ?? const []).clamp(0, double.infinity).toDouble()
    ];
    final partial = today != null && sameMonth(today, first);
    final before = window((t) =>
        sameMonth(t.occurredAt, previous) && (!partial || t.occurredAt.day <= today.day));
    // Dinilai dari seluruh riwayat, bukan per kartu.
    final oldest = all.fold<DateTime?>(
        null, (a, t) => a == null || t.occurredAt.isBefore(a) ? t.occurredAt : a);
    final incomplete = oldest != null && partialFirstMonth(previous, oldest);
    return MonthStats._(
        first,
        netTotal(current),
        incomplete || before.isEmpty ? null : netTotal(before),
        incomplete,
        partial,
        categories,
        daily);
  }

  final DateTime month;
  final double total;

  /// null bila bulan lalu tidak punya transaksi atau datanya belum lengkap.
  final double? previousTotal;

  /// Bulan lalu adalah awal riwayat yang mulai di tengah bulan.
  final bool previousIncomplete;

  /// true bila pembandingnya hanya sampai tanggal hari ini.
  final bool partial;

  /// Terbesar dulu; hanya yang bernilai positif.
  final List<({String? id, double amount})> categories;

  /// Indeks 0 = tanggal 1; tidak pernah negatif.
  final List<double> daily;

  /// Persen perubahan dari bulan lalu; null bila tidak bisa dibandingkan.
  int? get changePercent {
    final p = previousTotal;
    if (p == null || p <= 0) return null;
    return ((total - p) / p * 100).round();
  }
}
