import 'package:expense_tracker/quick_entry/ocr_rows.dart';
import 'package:expense_tracker/quick_entry/receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// Baris mentah ML Kit (Latin) dari struk fiktif "MINIMARKET CONTOH JAYA", direkam di emulator
/// (kotak = left, top, right, bottom). Teks apa adanya, termasuk salah baca OCR.
OcrLine raw(String text, double l, double t, double b) => OcrLine(text, top: t, bottom: b, left: l);

void main() {
  // Gambar 1600 px (2x): "Roti Coklat" terbaca benar, "600ml" jadi "60Oml" (dibetulkan parser), label dan angka
  // jadi baris terpisah.
  final lines2x = [
    raw('MINIMARKET CONTOH JAYA', 82, 74, 132),
    raw('Jl. Mawar No . 12, Kota Rekaan', 114, 175, 239),
    raw('Telp 021-5550000', 80, 288, 348),
    raw('12/12/2026 14:35 Kasir: Ani', 88, 503, 561),
    raw('Roti Coklat', 84, 720, 772),
    raw('1 x 22.000', 120, 824, 882),
    raw('Susu UHT 1L', 84, 937, 987),
    raw('Air Mineral 60Oml', 105, 1038, 1102),
    raw('Sub Total', 84, 1259, 1311),
    raw('PPN 11%', 107, 1359, 1426),
    raw('TOTAL', 83, 1478, 1536),
    raw('Tunai', 81, 1581, 1637),
    raw('Kembali', 84, 1689, 1746),
    raw('Terima kasih', 80, 1906, 1960),
    raw('22.000', 900, 823, 883),
    raw('2 36.000', 741, 937, 988),
    raw('4.500', 900, 1046, 1096),
    raw('62.50', 862, 1261, 1311),
    raw('6.875', 944, 1367, 1421),
    raw('69.375', 1001, 1477, 1535),
    raw('100.000', 822, 1579, 1639),
    raw('30.625', 902, 1694, 1744),
  ];

  test('baris mentah 2x: label dan angka disatukan, struk terbaca utuh', () {
    final r = parseReceipt(rowsText(lines2x));
    expect(r.total, 69375);
    expect(r.merchant, 'MINIMARKET CONTOH JAYA');
    expect(r.at, DateTime(2026, 12, 12, 14, 35));
    expect(
      [for (final i in r.items) (i.name, i.qty, i.total)],
      [('Roti Coklat', 1, 22000.0), ('Susu UHT 1L', 2, 36000.0), ('Air Mineral 600ml', 1, 4500.0)],
    );
  });

  test('gambar 800 px: ML Kit sendiri membaca "Roti oklat"; teks diteruskan apa adanya', () {
    // Regresi atas pengamatan di emulator: "oklat" sudah ada pada keluaran mentah ML Kit,
    // bukan dibuang oleh penggabungan baris atau pembersihan nama. Perbaikannya ada di
    // sumber (gambar kecil diperbesar sebelum OCR), bukan di parser.
    final text = rowsText([
      raw('MINIMARKET CONTOH JAYA', 41, 37, 66),
      raw('12/12/ 2026 14:35 Kasir: Ani', 58, 249, 282),
      raw('Roti oklat', 42, 360, 386),
      raw('1 x 22.000', 44, 415, 440),
      raw('22.000', 450, 415, 440),
    ]);
    expect(text, contains('Roti oklat'));
    expect(text, contains('1 x 22.000  22.000'));
    final r = parseReceipt(text);
    expect(r.at, DateTime(2026, 12, 12, 14, 35), reason: 'tanggal dengan spasi dari OCR');
    expect(r.items.single.name, 'Roti oklat');
  });
}
