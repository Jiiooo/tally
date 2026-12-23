/// Tren antarbulan. Murni: tanpa Flutter dan tanpa I/O.
///
/// Angka per bulan memakai aturan yang sama dengan `MonthStats`: top-up dompet
/// dihitung di dalam bulan (atau jendela) itu, refund mengurangi, transfer
/// internal tidak dihitung.
library;

import 'dart:math';

import 'dashboard_stats.dart';
import 'models.dart';
import 'top_up.dart';

/// Riwayat yang mulai sesudah tanggal ini membuat bulan pertamanya "data sebagian".
const partialAfterDay = 3;

/// [month] adalah bulan pertama riwayat ([first] = transaksi terawal dari semua
/// sumber) dan datanya baru mulai di tengah: tidak layak jadi pembanding.
bool partialFirstMonth(DateTime month, DateTime first) =>
    sameMonth(month, first) && first.day > partialAfterDay;

/// Selisih di bawah persen ini disebut "kurang lebih sama".
const sameWithinPercent = 5;

class TrendMonth {
  const TrendMonth(this.month, this.total, this.categories,
      {required this.partial, required this.running});

  final DateTime month;
  final double total;

  /// Hanya yang bernilai positif, sama dengan `MonthStats.categories`.
  final Map<String?, double> categories;

  /// Bulan pertama data yang tidak penuh: tampil, tetapi tidak ikut rata-rata.
  final bool partial;

  /// Bulan berjalan.
  final bool running;

  bool get complete => !partial && !running;

  /// Nilai untuk satu kategori, atau total bila [category] null.
  double amountOf(({String? id})? category) =>
      category == null ? total : categories[category.id] ?? 0;
}

/// Bulan berjalan dibanding rata-rata bulan penuh sampai tanggal yang sama.
class Comparison {
  const Comparison(
      {required this.current,
      required this.average,
      required this.months,
      required this.onlyMonth,
      required this.neverBefore});

  final double current;
  final double average;

  /// Banyaknya bulan pembanding.
  final int months;

  /// Terisi bila pembandingnya satu bulan.
  final DateTime? onlyMonth;

  /// true bila di bulan-bulan pembanding (penuh) tidak ada sama sekali.
  final bool neverBefore;

  /// null bila rata-ratanya tidak positif.
  int? get percent => average <= 0 ? null : ((current - average) / average * 100).round();

  bool get same {
    final p = average <= 0 ? null : (current - average) / average * 100;
    return p != null && p.abs() < sameWithinPercent;
  }
}

class Trends {
  Trends._(this.months, this.dataMonths, this.day, this._toDate);

  /// Terlama dulu, berakhir di bulan berjalan. Bulan sebelum data pertama tidak
  /// ada; bulan kosong di tengah bernilai 0.
  final List<TrendMonth> months;

  /// Banyaknya bulan yang punya transaksi (dari seluruh riwayat).
  final int dataMonths;

  /// Tanggal hari ini.
  final int day;

  /// Bulan penuh di jendela, dihitung hanya sampai tanggal [day].
  final List<TrendMonth> _toDate;

  factory Trends.of(Iterable<Txn> all, DateTime now, int count) {
    int index(DateTime d) => d.year * 12 + d.month - 1;
    final current = index(now);
    // Sekali jalan: transaksi dikelompokkan per bulan.
    final byMonth = <int, List<Txn>>{};
    DateTime? first;
    for (final t in all) {
      final m = index(t.occurredAt);
      if (m > current) continue;
      (byMonth[m] ??= []).add(t);
      if (first == null || t.occurredAt.isBefore(first)) first = t.occurredAt;
    }
    if (first == null) return Trends._(const [], 0, now.day, const []);

    TrendMonth summarize(int m, List<Txn> rows,
        {required bool partial, required bool running}) {
      final counted = applyTopUps(rows);
      final byCategory = <String?, List<Txn>>{};
      for (final t in counted) {
        (byCategory[t.categoryId] ??= []).add(t);
      }
      return TrendMonth(
        DateTime(m ~/ 12, m % 12 + 1),
        netTotal(counted),
        {
          for (final e in byCategory.entries)
            if (netTotal(e.value) case final amount when amount > 0) e.key: amount
        },
        partial: partial,
        running: running,
      );
    }

    final months = <TrendMonth>[];
    final toDate = <TrendMonth>[];
    final firstMonth = index(first);
    for (var m = max(firstMonth, current - count + 1); m <= current; m++) {
      final rows = byMonth[m] ?? const <Txn>[];
      final partial = partialFirstMonth(DateTime(m ~/ 12, m % 12 + 1), first);
      final month = summarize(m, rows, partial: partial, running: m == current);
      months.add(month);
      if (month.complete) {
        toDate.add(summarize(m, [
          for (final t in rows)
            if (t.occurredAt.day <= now.day) t
        ], partial: false, running: false));
      }
    }
    return Trends._(months, byMonth.length, now.day, toDate);
  }

  bool get enough => dataMonths >= 2;

  TrendMonth? get running => months.lastOrNull;

  /// Rata-rata bulan penuh sebelum bulan berjalan (garis di grafik); null bila
  /// belum ada bulan penuh.
  double? average([({String? id})? category]) {
    final complete = [
      for (final m in months)
        if (m.complete) m.amountOf(category)
    ];
    return complete.isEmpty ? null : _mean(complete);
  }

  /// null bila belum ada bulan penuh untuk dibandingkan.
  Comparison? compare([({String? id})? category]) {
    final now = running;
    if (now == null || _toDate.isEmpty) return null;
    return Comparison(
      current: now.amountOf(category),
      average: _mean([for (final m in _toDate) m.amountOf(category)]),
      months: _toDate.length,
      onlyMonth: _toDate.length == 1 ? _toDate.single.month : null,
      neverBefore: (average(category) ?? 0) <= 0,
    );
  }

  /// Kategori yang muncul di jendela: terbesar di bulan berjalan, lalu rata-rata.
  List<String?> get categoryIds {
    final ids = {for (final m in months) ...m.categories.keys};
    double now(String? id) => running?.categories[id] ?? 0;
    double mean(String? id) => average((id: id)) ?? 0;
    return ids.toList()
      ..sort((a, b) {
        final byNow = now(b).compareTo(now(a));
        if (byNow != 0) return byNow;
        final byMean = mean(b).compareTo(mean(a));
        return byMean != 0 ? byMean : (a ?? '').compareTo(b ?? '');
      });
  }

  static double _mean(List<double> values) =>
      values.fold(0, (sum, v) => sum + (v * 100).round()) / values.length / 100;
}
