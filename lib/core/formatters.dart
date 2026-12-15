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
