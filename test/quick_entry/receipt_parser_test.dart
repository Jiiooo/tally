import 'dart:io';

import 'package:expense_tracker/core/limits.dart';
import 'package:expense_tracker/quick_entry/quick_text_parser.dart';
import 'package:expense_tracker/quick_entry/receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ReceiptResult fixture(String name) =>
    parseReceipt(File('test/fixtures/receipts/$name.txt').readAsStringSync());

void main() {
  group('minimarket', () {
    final r = fixture('minimarket');
    test('total memilih TOTAL, bukan tunai atau kembali', () {
      expect(r.total, 69375);
      expect(r.totalIsGuess, isFalse);
    });
    test('merchant dari baris atas, bukan alamat', () {
      expect(r.merchant, 'MINIMARKET CONTOH JAYA');
    });
    test('tanggal dan jam', () {
      expect(r.at, DateTime(2026, 12, 12, 14, 35));
      expect(r.hasTime, isTrue);
    });
    test('barang: nama di baris terpisah, qty x harga, qty di ujung, qty 1', () {
      expect(
        [for (final i in r.items) (i.name, i.qty, i.total)],
        [
          ('Roti Coklat', 1, 22000.0),
          ('Susu UHT 1L', 2, 36000.0),
          ('Air Mineral 600ml', 1, 4500.0),
        ],
      );
      expect(r.items[1].unitPrice, 18000);
    });
  });

  group('resto', () {
    final r = fixture('resto');
    test('Grand Total menang atas Subtotal dan Debit', () => expect(r.total, 73500));
    test('tanggal bulan huruf dan jam titik', () {
      expect(r.at, DateTime(2026, 12, 3, 19, 7));
    });
    test('barang awalan "2x"', () {
      expect(
        [for (final i in r.items) (i.name, i.qty, i.total)],
        [('Nasi Goreng', 2, 50000.0), ('Es Teh Manis', 1, 8000.0), ('Teh Tarik', 1, 12000.0)],
      );
    });
    test('merchant', () => expect(r.merchant, 'Warung Makan Fiktif'));
  });

  group('label dan angka beda baris, ribuan koma', () {
    final r = fixture('total_split');
    test('TOTAL BAYAR diambil dari baris berikutnya; tunai dan kembali diabaikan', () {
      expect(r.total, 40000);
    });
    test('tanggal 2 digit tahun, tanpa jam di baris lain', () {
      expect(r.at, DateTime(2026, 12, 5, 8, 15));
    });
    test('barang ribuan koma', () {
      expect(r.items.map((i) => i.total), [18000, 22000]);
    });
  });

  group('tanpa baris total', () {
    final r = fixture('no_total');
    test('tebakan: angka terbesar bukan tunai/kembali, ditandai tebakan', () {
      expect(r.total, 15000);
      expect(r.totalIsGuess, isTrue);
      expect(r.toDraft().hint, isNotNull);
    });
    test('tanpa tanggal', () => expect(r.at, isNull));
  });

  test('teks kosong atau sampah tidak melempar', () {
    for (final t in ['', '   \n  ', '@@@ ### \n ~~~', 'abc']) {
      final r = parseReceipt(t);
      expect(r.total, isNull, reason: t);
      expect(r.items, isEmpty);
    }
  });

  test('"Total Item" dan "Subtotal" bukan total', () {
    final r = parseReceipt('Toko Contoh\nTotal Item 3\nSubtotal 90.000\nTOTAL 95.000');
    expect(r.total, 95000);
  });

  test('total terakhir menang di tier sama', () {
    final r = parseReceipt('Toko Contoh\nTOTAL 10.000\nTOTAL 12.000');
    expect(r.total, 12000);
  });

  test('OCR menyisipkan spasi di tanggal ("12/12/ 2026 14:35")', () {
    final r = parseReceipt('Toko Contoh\n12/12/ 2026 14:35 Kasir: Ani\nTOTAL 10.000');
    expect(r.at, DateTime(2026, 12, 12, 14, 35));
  });

  test('huruf O di antara angka ukuran dibetulkan ("60Oml" -> "600ml"), kata biasa tidak', () {
    final r = parseReceipt('Toko Contoh\nAir Mineral 60Oml 4.500\nOreo 5.000\nTOTAL 9.500');
    expect(r.items.map((i) => i.name), ['Air Mineral 600ml', 'Oreo']);
  });

  test('tanggal tidak valid ditolak', () {
    expect(parseReceipt('Toko Contoh\n31/02/2026\nTOTAL 10.000').at, isNull);
  });

  test('tanggal tidak dibaca sebagai jam', () {
    final r = parseReceipt('Toko Contoh\n12.12.2026\nTOTAL 10.000');
    expect(r.at, DateTime(2026, 12, 12));
    expect(r.hasTime, isFalse);
  });

  group('buildNote', () {
    const items = [
      DraftItem(name: 'Roti Coklat', qty: 1, total: 22000),
      DraftItem(name: 'Susu', qty: 2, total: 36000),
    ];
    test('format Item: nama qty×harga satuan', () {
      expect(buildNote(null, items), 'Item: Roti Coklat 1×22.000; Susu 2×18.000');
    });
    test('catatan user di depan', () {
      expect(buildNote('Belanja bulanan', items), startsWith('Belanja bulanan\nItem: '));
    });
    test('tanpa item hanya catatan user, kosong jadi null', () {
      expect(buildNote('  ', const []), isNull);
      expect(buildNote('halo', const []), 'halo');
    });
    test('dipotong per item utuh dan tidak melewati batas', () {
      final many = [
        for (var i = 0; i < 80; i++) DraftItem(name: 'Barang nomor $i', qty: 1, total: 12000),
      ];
      final n = buildNote('catatan', many)!;
      expect(n.runes.length, lessThanOrEqualTo(maxNote));
      expect(n, contains('lainnya'));
      expect(n, startsWith('catatan\nItem: Barang nomor 0 1×12.000'));
    });
    test('catatan user sangat panjang tetap dalam batas', () {
      expect(buildNote('x' * 900, items)!.runes.length, lessThanOrEqualTo(maxNote));
    });
  });
}
