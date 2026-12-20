/// Menyusun baris hasil OCR menjadi baris struk: label di kiri dan angka di kanan
/// yang dikenali sebagai dua "baris" oleh ML Kit disatukan lagi. Pure Dart.
library;

class OcrLine {
  const OcrLine(this.text, {required this.top, required this.bottom, required this.left});

  final String text;
  final double top;
  final double bottom;
  final double left;

  double get centerY => (top + bottom) / 2;
  double get height => bottom - top;
}

/// Baris dengan pusat vertikal berdekatan (dalam setengah tinggi baris) digabung,
/// diurut dari kiri ke kanan; hasilnya diurut dari atas ke bawah.
String rowsText(List<OcrLine> lines) {
  final sorted = [...lines]..sort((a, b) => a.centerY.compareTo(b.centerY));
  final rows = <List<OcrLine>>[];
  for (final l in sorted) {
    if (rows.isNotEmpty) {
      final row = rows.last;
      final ref = row.first;
      final tolerance = (ref.height < l.height ? ref.height : l.height) / 2;
      if ((l.centerY - ref.centerY).abs() <= tolerance) {
        row.add(l);
        continue;
      }
    }
    rows.add([l]);
  }
  return [
    for (final row in rows)
      (row..sort((a, b) => a.left.compareTo(b.left))).map((l) => l.text.trim()).join('  '),
  ].join('\n');
}
