import 'package:expense_tracker/quick_entry/ocr_rows.dart';
import 'package:flutter_test/flutter_test.dart';

OcrLine l(String t, double y, double x) => OcrLine(t, top: y, bottom: y + 20, left: x);

void main() {
  test('label kiri dan angka kanan di baris yang sama disatukan', () {
    final text = rowsText([
      l('22.000', 100, 300),
      l('Roti Coklat', 102, 10),
      l('TOTAL', 140, 10),
      l('22.000', 141, 300),
    ]);
    expect(text, 'Roti Coklat  22.000\nTOTAL  22.000');
  });

  test('baris berbeda tetap terpisah dan terurut dari atas', () {
    expect(rowsText([l('b', 60, 0), l('a', 0, 0)]), 'a\nb');
  });

  test('kosong', () => expect(rowsText(const []), ''));
}
