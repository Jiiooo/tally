import '../../core/formatters.dart';
import '../../data/trends.dart';
import '../../core/language.dart';

String monthName(DateTime month) => month.monthLabel.split(' ').first;

/// "12% lebih tinggi dibanding rata-rata 3 bulan sampai tanggal 23". Netral:
/// belanja lebih banyak tidak disebut buruk.
String comparisonText(Comparison c, int day) {
  final versus = c.onlyMonth == null
      ? tr('rata-rata ${c.months} bulan', 'the ${c.months}-month average')
      : monthName(c.onlyMonth!);
  final until = tr('sampai tanggal $day', 'by the ${ordinal(day)}');
  if (c.same) {
    return tr('kurang lebih sama dibanding $versus $until', 'about the same as $versus $until');
  }
  final percent = c.percent;
  if (percent == null) {
    if (c.current <= 0) return tr('belum ada $until', 'nothing yet $until');
    return c.neverBefore
        ? tr('baru bulan ini', 'new this month')
        : tr('belum ada di $versus $until', 'nothing in $versus $until');
  }
  final way = percent > 0 ? tr('lebih tinggi', 'higher than') : tr('lebih rendah', 'lower than');
  return tr('${percent.abs()}% $way dibanding $versus $until',
      '${percent.abs()}% $way $versus $until');
}

/// Satu kalimat untuk Ringkasan dan layar Tren.
String trendSentence(Trends trends, [({String? id})? category]) {
  final amount = Fmt.rupiahShort(trends.running?.amountOf(category) ?? 0);
  final c = trends.compare(category);
  return c == null
      ? tr('Bulan ini $amount. Belum ada bulan penuh untuk dibandingkan.',
          'This month $amount. No full month to compare yet.')
      : tr('Bulan ini $amount, ${comparisonText(c, trends.day)}.',
          'This month $amount, ${comparisonText(c, trends.day)}.');
}

/// "data sebagian", "masih berjalan", atau null.
String? monthNote(TrendMonth m, int day) => [
      if (m.partial) tr('data sebagian', 'partial data'),
      if (m.running)
        tr('masih berjalan, sampai tanggal $day', 'still going, up to the ${ordinal(day)}'),
    ].join(', ').emptyToNull;

extension on String {
  String? get emptyToNull => isEmpty ? null : this;
}
