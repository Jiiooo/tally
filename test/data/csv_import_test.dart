import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:expense_tracker/data/csv_export.dart';
import 'package:expense_tracker/data/csv_import.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_ledger.dart';

/// Semua data fiktif.
final now = DateTime(2026, 12, 15, 20);
const other = Category(id: 'other', name: 'Lainnya', systemKey: 'other');
const cats = [food, shop, other];

Uint8List bytes(String text) => utf8.encode(text);

/// Satu baris berkas; [set] mengganti kolom menurut judulnya.
String line([Map<String, String> set = const {}]) {
  final cells = {
    'Tanggal': '2026-12-01',
    'Jam': '08:30',
    'Sumber': 'Mandiri',
    'Jenis': 'QRIS',
    'Arah': 'Keluar',
    'Nama': 'Warung Contoh',
    'Kategori': 'Belanja',
    'Nominal': '15000',
    'Biaya': '0',
    'Dihitung': '15000',
    'Transfer internal': 'Tidak',
    'Mata uang asing': '',
    'No referensi': '',
    'Catatan': '',
    'Asal': 'Email',
    ...set,
  };
  return [for (final h in csvHeader) cells[h]].join(',');
}

String file(List<String> lines, {String eol = '\r\n', bool bom = true}) =>
    '${bom ? '\uFEFF' : ''}${[csvHeader.join(','), ...lines].join(eol)}$eol';

ParsedCsv parse(List<String> lines) => parseCsv(bytes(file(lines)), now);

Matcher rejects(String message) =>
    throwsA(isA<CsvImportError>().having((e) => e.message, 'message', message));

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  group('berkas', () {
    test('BOM atau tidak, CRLF atau LF', () {
      for (final bom in [true, false]) {
        for (final eol in ['\r\n', '\n']) {
          final r = parseCsv(bytes(file([line(), line()], eol: eol, bom: bom)), now);
          expect((r.rows.length, r.unreadable), (2, 0), reason: '$bom $eol');
          expect(r.rows.first.merchant, 'Warung Contoh');
        }
      }
    });

    test('bukan berkas Tally: satu kalimat yang sama', () {
      for (final text in [
        '',
        'a,b,c\r\n1,2,3\r\n',
        file([line()]).replaceFirst('Tanggal', 'Date'),
        file([line()]).replaceAll(',', ';'),
        file(['"tidak ditutup']),
        file(['"a"b,c']),
      ]) {
        expect(() => parseCsv(bytes(text), now), rejects(notTallyFileMessage), reason: text);
      }
      expect(
        () => parseCsv(Uint8List.fromList([0xff, 0xfe, 0x41]), now),
        rejects(notTallyFileMessage),
      );
    });

    test('kosong, terlalu besar, terlalu panjang', () {
      expect(() => parse([]), rejects(emptyFileMessage));
      expect(
        () => parseCsv(Uint8List(maxImportBytes + 1), now),
        rejects(fileTooLargeMessage),
      );
      expect(
        () => parse(List.filled(maxImportRows + 1, line())),
        rejects(tooManyRowsMessage),
      );
      expect(parse(List.filled(maxImportRows, line())).rows, hasLength(maxImportRows));
    });
  });

  test('sel raksasa dan banyak baris kosong tidak membekukan atau memotong berkas', () {
    final watch = Stopwatch()..start();
    final r = parseCsv(bytes(file([line({'Nama': '"${'\n' * 1000000}"'})])), now);
    expect(r.rows.single.merchant!.length, lessThanOrEqualTo(200));
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    final blanks = [...List.filled(maxImportRows + 50, ''), line()];
    expect(parse(blanks).rows, hasLength(1));
  });

  group('baris', () {
    test('tiap cabang pemeriksaan: baris dilewati dan dihitung', () {
      final bad = <Map<String, String>>[
        {'Tanggal': '1/12/2026'},
        {'Tanggal': '2026-02-30'},
        {'Tanggal': '2026-13-01'},
        {'Tanggal': '1999-12-31'},
        {'Tanggal': '2026-12-17'},
        {'Jam': '24:00'},
        {'Jam': '8:30'},
        {'Sumber': 'Lainnya'},
        {'Sumber': 'LinkAja'},
        {'Jenis': 'Tunai'},
        {'Arah': 'Naik'},
        {'Arah': 'Masuk'},
        {'Jenis': 'Refund'},
        {'Transfer internal': 'ya'},
        {'Nominal': '-1'},
        {'Nominal': '1.000,50'},
        {'Nominal': '1e5'},
        {'Nominal': ''},
        {'Nominal': '1000000000000'},
        {'Biaya': '1.234'},
      ];
      for (final set in bad) {
        final r = parse([line(set), line()]);
        expect((r.rows.length, r.unreadable), (1, 1), reason: '$set');
      }
      final short = parse(['2026-12-01,08:30', line()]);
      expect(short.unreadable, 1);
    });

    test('batas yang sah: besok, 2000, nominal terbesar, refund masuk', () {
      final r = parse([
        line({'Tanggal': '2026-12-16'}),
        line({'Tanggal': '2000-01-01'}),
        line({'Nominal': '999999999999.99', 'Biaya': '2500.5'}),
        line({'Jenis': 'Refund', 'Arah': 'Masuk', 'Sumber': 'GoPay'}),
      ]);
      expect((r.rows.length, r.unreadable), (4, 0));
      expect(r.rows[2].fee, 2500.5);
      expect(r.rows[3].direction, Direction.inbound);
    });

    test('teks dipotong ke batas, NUL dibuang, Dihitung dan Asal diabaikan', () {
      final r = parse([
        line({'Nama': 'a' * 300, 'Catatan': 'x\u0000y', 'Dihitung': 'entah', 'Asal': '?'}),
      ]).rows.single;
      expect(r.merchant, hasLength(200));
      expect(r.note, 'xy');
    });
  });

  test('ekspor lalu impor memberi nilai yang sama untuk teks yang rumit', () {
    const pieces = [
      '=', '+', '-', '@', '＝', "'", '"', ';', ',', '\t', '\r', '\n', ' ', 'a', 'é', '😀',
    ];
    final random = Random(7);
    final texts = [
      "=1+1", "'=1+1", "''=x", "'biasa", "a;=x", "a;'=x", '\t=x', "'\tx", "' =x", '  -5',
      for (var i = 0; i < 3000; i++)
        List.generate(1 + random.nextInt(8), (_) => pieces[random.nextInt(pieces.length)]).join(),
    ];
    for (final text in texts) {
      expect(unguardFormula(guardFormula(text)), text, reason: jsonEncode(text));
    }
    final rows = [
      for (var i = 0; i < texts.length; i++)
        Txn(
          id: '$i',
          bank: Bank.blu,
          type: TxType.card,
          amount: 12.5,
          fee: 1,
          occurredAt: DateTime.utc(2026, 12, 1, 9, 5),
          merchant: texts[i],
          note: texts[i],
          referenceNo: texts[i],
          foreignAmount: 'USD 1',
          categoryId: 'food',
          isInternal: true,
        ),
    ];
    final r = parseCsv(buildCsv(rows, cats), now);
    expect(r.unreadable, 0);
    for (var i = 0; i < texts.length; i++) {
      final got = r.rows[i];
      expect((got.merchant, got.note), (texts[i], texts[i]), reason: jsonEncode(texts[i]));
      expect(got.categoryName, food.name);
      expect((got.amount, got.fee, got.isInternal), (12.5, 1, true));
      expect(got.occurredAt, DateTime.utc(2026, 12, 1, 9, 5));
    }
  });

  test('ekspor lalu impor mengenal BRI, BCA, dan SeaBank', () {
    const banks = [Bank.bri, Bank.bca, Bank.seabank];
    final r = parseCsv(
        buildCsv([
          for (final b in banks)
            Txn(id: b.name, bank: b, type: TxType.qris, amount: 1000,
                occurredAt: DateTime.utc(2026, 12, 1, 9)),
        ], cats),
        now);
    expect(r.unreadable, 0);
    expect(r.rows.map((e) => e.bank), banks);
  });

  group('duplikat', () {
    final at = DateTime.utc(2026, 12, 1, 8, 30, 45);
    Txn have(String id, {String? ref, double amount = 15000, String categoryId = 'shop'}) => Txn(
      id: id,
      bank: Bank.mandiri,
      type: TxType.qris,
      amount: amount,
      occurredAt: at,
      referenceNo: ref,
      categoryId: categoryId,
    );
    ImportPlan plan(List<Map<String, String>> rows, List<Txn> existing) =>
        planImport(parse([for (final r in rows) line(r)]), existing, cats);

    test('dua belanja sama di menit yang sama dihitung dua', () {
      expect(plan([{}, {}], []).rows, hasLength(2));
      final one = plan([{}, {}], [have('a')]);
      expect((one.rows.length, one.present), (1, 1));
      expect(plan([{}, {}], [have('a'), have('b')]).rows, isEmpty);
    });

    test('nomor referensi didahulukan, meski menit dan jenisnya beda', () {
      final r = plan(
        [
          {'No referensi': 'REF1', 'Jam': '10:00', 'Jenis': 'Transfer'},
          {},
        ],
        [have('a', ref: 'REF1')],
      );
      // Satu transaksi hanya membatalkan satu baris.
      expect((r.rows.length, r.present), (1, 1));
      expect(r.rows.single.referenceNo, isNull);
      // Referensi sama tetapi nominal beda: bukan transaksi yang sama.
      expect(
        plan([{'No referensi': 'REF1', 'Jam': '10:00'}], [have('a', ref: 'REF1', amount: 1)]).rows,
        hasLength(1),
      );
    });

    test('bank, arah, jenis, nominal, atau menit beda = baris baru', () {
      for (final set in <Map<String, String>>[
        {'Sumber': 'BNI'},
        {'Jenis': 'Kartu'},
        {'Jenis': 'Refund', 'Arah': 'Masuk'},
        {'Nominal': '15000.01'},
        {'Jam': '08:31'},
      ]) {
        expect(plan([set], [have('a')]).rows, hasLength(1), reason: '$set');
      }
    });

    test('kategori sudah diubah di aplikasi: tetap dianggap ada', () {
      expect(plan([{'Kategori': 'Belanja'}], [have('a', categoryId: 'food')]).rows, isEmpty);
    });

    test('berkas ekspor yang sama dua kali menambah 0', () {
      final existing = sampleTransactions();
      final r = planImport(parseCsv(buildCsv(existing, cats), now), existing, cats);
      expect((r.rows.length, r.present), (0, existing.length));
      expect(r.newCategories, isEmpty);
    });
  });

  group('kategori', () {
    test('cocok tanpa beda huruf; baru dibuat sekali; dipotong; kosong ke Lainnya', () {
      final long = 'Keperluan rumah tangga yang panjang sekali';
      final p = planImport(
        parse([
          line({'Kategori': '  belanja '}),
          line({'Kategori': 'Hobi'}),
          line({'Kategori': 'HOBI'}),
          line({'Kategori': long}),
          line({'Kategori': ''}),
        ]),
        [],
        cats,
      );
      expect(p.newCategories, ['Hobi', newCategoryName(long)]);
      expect(p.newCategories.last.length, lessThanOrEqualTo(30));
      final all = [
        ...cats,
        for (final n in p.newCategories) Category(id: n, name: n),
      ];
      final assigned = assignImportCategories(p.rows, all);
      expect([for (final a in assigned) a.categoryId], [
        'shop',
        'Hobi',
        'Hobi',
        newCategoryName(long),
        'other',
      ]);
      expect([for (final a in assigned) a.categorySource], [
        'manual',
        'manual',
        'manual',
        'manual',
        'auto',
      ]);
    });

    test('batas 100 kategori: sisanya ke Lainnya', () {
      final many = [...cats, for (var i = 0; i < 96; i++) Category(id: '$i', name: 'K$i')];
      final p = planImport(parse([line({'Kategori': 'A'}), line({'Kategori': 'B'})]), [], many);
      expect(p.newCategories, ['A']);
      expect(p.categoriesFull, isTrue);
    });
  });
}
