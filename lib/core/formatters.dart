import 'package:intl/intl.dart';

import 'language.dart';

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

  /// Ringkas untuk kalimat: "Rp 5,5 jt", "Rp 850 rb", "Rp 500". Bahasa Inggris:
  /// "Rp 5,5M", "Rp 850K" (pemisah angka tetap gaya Indonesia).
  static String rupiahShort(num v) {
    final abs = v.abs();
    if (abs < 1000) return rupiah(v.round());
    // 999.500 ke atas membulat ke "1 jt", bukan "1000 rb".
    final (unit, size) = abs < 999500 ? ('rb', 1000) : ('jt', 1000000);
    final s = NumberFormat(unit == 'rb' ? '#,##0' : '#,##0.#', 'id_ID').format(v / size);
    return tr('Rp $s $unit', 'Rp $s${unit == 'rb' ? 'K' : 'M'}');
  }

  /// "15 Des 2026"
  static String date(DateTime d) => DateFormat('d MMM yyyy', dateLocale).format(d);
}

extension FmtDates on DateTime {
  /// "Desember 2026"
  String get monthLabel => DateFormat('MMMM yyyy', dateLocale).format(this);

  /// "19:07"
  String get clock => DateFormat('HH:mm').format(this);
}

/// "Hari ini · Sel, 15 Des"
String dayHeader(DateTime day, DateTime now) {
  final diff = DateTime.utc(now.year, now.month, now.day)
      .difference(DateTime.utc(day.year, day.month, day.day))
      .inDays;
  final date = DateFormat(day.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM yyyy', dateLocale)
      .format(day);
  return switch (diff) {
    0 => '${tr('Hari ini', 'Today')} · $date',
    1 => '${tr('Kemarin', 'Yesterday')} · $date',
    _ => date,
  };
}
