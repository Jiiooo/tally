import 'package:flutter/services.dart';

/// Memberi pemisah ribuan selagi angka diketik; bagian sesudah koma desimal
/// dibiarkan. Hanya bertindak bila yang diubah angka pada teks yang sudah
/// terkelompok; titik yang diketik atau ditempel sendiri dibiarkan, sehingga
/// "1.5jt" tidak berubah menjadi "15jt".
class ThousandsFormatter extends TextInputFormatter {
  static final _grouped = RegExp(r'^(\d+|\d{1,3}(\.\d{3})+)?(,\d*)?$');
  static final _number = RegExp(r'^[\d.]*(,\d*)?$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    int dots(String s) => '.'.allMatches(s).length;
    // Teks yang ditempel membawa titiknya sendiri ("1.5"): jangan jadi "15".
    final old = oldValue.selection;
    if (old.isValid) {
      final end = text.length - (oldValue.text.length - old.end);
      if (end > old.start && text.substring(old.start, end).contains('.')) return newValue;
    }
    if (!_grouped.hasMatch(oldValue.text) ||
        !_number.hasMatch(text) ||
        dots(text) > dots(oldValue.text)) {
      return newValue;
    }
    final plain = text.replaceAll('.', '');
    final comma = plain.indexOf(',');
    final whole = comma < 0 ? plain : plain.substring(0, comma);
    // Angka berawalan 0 tidak dikelompokkan: "0.007" terbaca seperti pecahan.
    final grouped = (whole.startsWith('0')
            ? whole
            : whole.replaceAll(RegExp(r'\B(?=(\d{3})+(?!\d))'), '.')) +
        plain.substring(whole.length);
    // Kursor tetap sesudah angka yang sama.
    final cursor = newValue.selection.end.clamp(0, text.length);
    var before = text.substring(0, cursor).replaceAll('.', '').length;
    var at = 0;
    while (at < grouped.length && before > 0) {
      if (grouped[at] != '.') before--;
      at++;
    }
    return TextEditingValue(
      text: grouped,
      selection: TextSelection.collapsed(offset: at),
    );
  }
}
