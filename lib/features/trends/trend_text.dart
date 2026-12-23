import '../../core/formatters.dart';
import '../../data/trends.dart';

String monthName(DateTime month) => month.monthLabel.split(' ').first;

/// "12% lebih tinggi dibanding rata-rata 3 bulan sampai tanggal 23". Netral:
/// belanja lebih banyak tidak disebut buruk.
String comparisonText(Comparison c, int day) {
  final versus = c.onlyMonth == null ? 'rata-rata ${c.months} bulan' : monthName(c.onlyMonth!);
  final until = 'sampai tanggal $day';
  if (c.same) return 'kurang lebih sama dibanding $versus $until';
  final percent = c.percent;
  if (percent == null) {
    if (c.current <= 0) return 'belum ada $until';
    return c.neverBefore ? 'baru bulan ini' : 'belum ada di $versus $until';
  }
  final way = percent > 0 ? 'lebih tinggi' : 'lebih rendah';
  return '${percent.abs()}% $way dibanding $versus $until';
}

/// Satu kalimat untuk Ringkasan dan layar Tren.
String trendSentence(Trends trends, [({String? id})? category]) {
  final amount = Fmt.rupiahShort(trends.running?.amountOf(category) ?? 0);
  final c = trends.compare(category);
  return c == null
      ? 'Bulan ini $amount. Belum ada bulan penuh untuk dibandingkan.'
      : 'Bulan ini $amount, ${comparisonText(c, trends.day)}.';
}

/// "data sebagian", "masih berjalan", atau null.
String? monthNote(TrendMonth m, int day) => [
      if (m.partial) 'data sebagian',
      if (m.running) 'masih berjalan, sampai tanggal $day',
    ].join(', ').emptyToNull;

extension on String {
  String? get emptyToNull => isEmpty ? null : this;
}
