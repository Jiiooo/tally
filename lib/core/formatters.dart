import 'package:intl/intl.dart';

class Fmt {
  static final _idr = NumberFormat.decimalPattern('id_ID');

  /// 1234567 -> "Rp 1.234.567"; desimal hanya ditampilkan bila bukan ,00.
  static String rupiah(num v) {
    final hasFraction = v != v.truncate();
    final s = hasFraction
        ? NumberFormat('#,##0.00', 'id_ID').format(v)
        : _idr.format(v);
    return 'Rp $s';
  }

  /// "15 Des 2026"
  static String date(DateTime d) => DateFormat('d MMM yyyy', 'id_ID').format(d);
}

extension FmtDates on DateTime {
  /// "Desember 2026"
  String get monthLabel => DateFormat('MMMM yyyy', 'id_ID').format(this);

  /// "19:07"
  String get clock => DateFormat('HH:mm').format(this);
}

/// "Hari ini · Sel, 15 Des"
String dayHeader(DateTime day, DateTime now) {
  final diff = DateTime.utc(now.year, now.month, now.day)
      .difference(DateTime.utc(day.year, day.month, day.day))
      .inDays;
  final date = DateFormat(day.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM yyyy', 'id_ID')
      .format(day);
  return switch (diff) { 0 => 'Hari ini · $date', 1 => 'Kemarin · $date', _ => date };
}
