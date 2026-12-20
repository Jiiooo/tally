import 'package:expense_tracker/quick_entry/amount_parser.dart';
import 'package:flutter_test/flutter_test.dart';

double? amount(String s) => parseSpokenOrTypedAmount(s);

void main() {
  group('angka', () {
    for (final (input, want) in <(String, double)>[
      ('20rb', 20000),
      ('20 rb', 20000),
      ('20 ribu', 20000),
      ('20k', 20000),
      ('20K', 20000),
      ('1,5jt', 1500000),
      ('1.5 juta', 1500000),
      ('1,5 JT', 1500000),
      ('2jt', 2000000),
      ('20.000', 20000),
      ('20000', 20000),
      ('Rp20.000', 20000),
      ('Rp. 1.250.000', 1250000),
      ('1.250.000,50', 1250000.5),
      ('22,000', 22000),
      ('22.000,00', 22000),
      ('22,000.00', 22000),
      ('1.500rb', 1500000),
      ('kopi 20rb gopay', 20000),
      ('Rp 5', 5),
    ]) {
      test('"$input" -> $want', () => expect(amount(input), want));
    }

    test('angka kecil polos bukan nominal (porsi, jam, tanggal)', () {
      expect(amount('bakso 2 porsi'), isNull);
      expect(amount('jam 14.30'), isNull);
      expect(amount('3 kopi'), isNull);
      expect(amount('20 kopi'), isNull, reason: '"k" harus berdiri sendiri');
    });

    test('pilih nominal bertanda dulu, bukan angka polos terbesar', () {
      expect(amount('bakso 2 porsi 30rb'), 30000);
      expect(amount('kopi 20rb dan roti 15rb'), 20000);
      expect(amount('nomor 123456 kopi 20rb'), 20000);
    });

    test('tanpa tanda, ambil yang terbesar', () {
      expect(amount('kopi 5000 roti 12000'), 12000);
    });

    test('nol, negatif tak berarti, dan terlalu besar ditolak', () {
      expect(amount('0'), isNull);
      expect(amount('0rb'), isNull);
      expect(amount('999999999999999'), isNull);
    });

    test('ribuan salah format ditolak', () {
      expect(amount('1.23.456'), isNull);
    });

    test('span menunjuk posisi di teks asal', () {
      final s = pickAmount('Kopi 20rb gopay')!;
      expect('Kopi 20rb gopay'.substring(s.start, s.end), '20rb');
    });
  });

  group('angka terucap', () {
    for (final (input, want) in <(String, double)>[
      ('dua puluh ribu', 20000),
      ('seribu', 1000),
      ('sejuta', 1000000),
      ('sepuluh ribu', 10000),
      ('sebelas ribu', 11000),
      ('lima belas ribu', 15000),
      ('seratus ribu', 100000),
      ('dua ratus lima puluh ribu', 250000),
      ('dua juta lima ratus ribu', 2500000),
      ('satu setengah juta', 1500000),
      ('dua puluh lima ribu rupiah', 25000),
      ('seratus lima puluh', 150),
      ('tiga juta', 3000000),
      ('seribu lima ratus', 1500),
      ('dua ribu lima ratus', 2500),
      ('satu miliar', 1e9),
    ]) {
      test('"$input" -> $want', () => expect(amount(input), want));
    }

    test('di dalam kalimat', () {
      final s = pickAmount('beli kopi dua puluh ribu pakai gopay')!;
      expect(s.value, 20000);
      expect('beli kopi dua puluh ribu pakai gopay'.substring(s.start, s.end), 'dua puluh ribu');
    });

    test('"rupiah" ikut terbuang dari span', () {
      const t = 'bakso lima belas ribu rupiah';
      final s = pickAmount(t)!;
      expect(t.substring(s.end).trim(), isEmpty);
    });

    test('kata tunggal kecil bukan nominal', () {
      expect(amount('beli satu kopi'), isNull);
      expect(amount('dua porsi bakso'), isNull);
    });

    test('ekor yang tak menutup bilangan dibuang', () {
      expect(amount('dua puluh ribu koma'), 20000);
    });

    test('urutan salah ditolak', () {
      expect(spokenNumber(['puluh', 'dua']), isNull);
      expect(spokenNumber(['belas']), isNull);
      expect(spokenNumber([]), isNull);
    });

    test('dua bilangan terpisah kata lain tidak digabung', () {
      expect(spokenAmounts('seratus ribu untuk dua ratus ribu').map((s) => s.value), [
        100000,
        200000,
      ]);
    });
  });
}
