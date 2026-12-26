import 'dart:convert';

import 'package:expense_tracker/core/category_style.dart';
import 'package:expense_tracker/core/language.dart';
import 'package:expense_tracker/core/update/update_info.dart';
import 'package:expense_tracker/data/budget.dart';
import 'package:expense_tracker/data/csv_export.dart';
import 'package:expense_tracker/data/csv_import.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/quick_entry/quick_services.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/quick_entry/amount_parser.dart';
import 'package:expense_tracker/quick_entry/quick_text_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_ledger.dart';

const other = Category(id: 'other', name: 'Lainnya', systemKey: 'other');
const renamed = Category(id: 'ent', name: 'Nonton', systemKey: 'entertainment');
const all = [food, shop, renamed, other];

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));
  tearDown(() => appLanguage = AppLanguage.id);

  group('label kategori', () {
    test('hanya kategori bawaan yang belum diganti namanya yang diterjemahkan', () {
      expect(categoryName(food), 'Makan & Minum');
      appLanguage = AppLanguage.en;
      expect(categoryName(food), 'Food & Drinks');
      expect(categoryName(shop), 'Shopping');
      expect(categoryName(other), 'Other');
      expect(categoryName(renamed), 'Nonton');
      expect(categoryName(null), 'No category');
    });

    test('nama kembar diperiksa terhadap nama tersimpan dan label Inggris', () async {
      final ledger = LedgerController(FakeLedger()..cats = all, now: () => fakeNow);
      await ledger.load();
      for (final language in AppLanguage.values) {
        appLanguage = language;
        expect(ledger.categoryNameError('food & drinks'), isNotNull);
        expect(ledger.categoryNameError('Makan & Minum'), isNotNull);
        expect(ledger.categoryNameError('Food & Drinks', exceptId: 'food'), isNull);
        // Kategori yang sudah diganti namanya tidak memegang label Inggrisnya.
        expect(ledger.categoryNameError('Entertainment'), isNull);
      }
    });
  });

  test('kategori buatan lama yang sama dengan label Inggris tetap bisa diubah dan diimpor', () async {
    const own = Category(id: 'own', name: 'Food & Drinks');
    final ledger = LedgerController(FakeLedger()..cats = const [food, own], now: () => fakeNow);
    await ledger.load();
    expect(ledger.categoryNameError('Food & Drinks', exceptId: 'own'), isNull);
    expect(matchCategory(ledger.categories, 'Food & Drinks')?.id, 'own');
    expect(matchCategory(ledger.categories, 'Makan & Minum')?.id, 'food');
  });

  test('penanda tanpa subjek ikut bahasa sesudah dibaca', () {
    final failure = ParseFailure.fromRow({'id': 'f', 'gmail_message_id': 'g'});
    appLanguage = AppLanguage.en;
    expect(failure.displaySubject, '(no subject)');
  });

  test('ekspor tidak mencampur kategori yang labelnya kembar', () {
    appLanguage = AppLanguage.en;
    const own = Category(id: 'own', name: 'Food & Drinks');
    final rows = sampleTransactions().take(1).toList();
    final parsed = parseCsv(buildCsv(rows, const [food, own]), fakeNow);
    expect(matchCategory(const [food, own], parsed.rows.single.categoryName!)?.id, 'food');
  });

  test('bilangan Inggris di nama, meter, setengah, dan "income tax"', () {
    double? amount(String s) => pickAmount(s, english: true)?.value;
    expect(amount('lunch at Hundred Acre 25000'), 25000);
    expect(amount('Million Coffee 25000'), 25000);
    expect(amount('cable 3 m 45000'), 45000);
    expect(amount('rent 2m'), 2000000);
    // "m" hanya juta bila menempel; kata "million" boleh berspasi.
    expect(amount('cable 5 m 20k gopay'), 20000);
    expect(amount('rent 1.5m'), 1500000);
    expect(amount('rent 5 million'), 5000000);
    expect(amount('a million and a half'), 1500000);
    expect(parseQuickText('income tax 500000', english: true).income, isFalse);
    expect(parseQuickText('income 500000', english: true).income, isTrue);
  });

  group('CSV dua bahasa', () {
    final rows = sampleTransactions().take(4).toList();

    for (final from in AppLanguage.values) {
      test('ekspor ${from.name}, impor di bahasa lain, lalu tidak ada yang baru', () {
        appLanguage = from;
        final bytes = buildCsv(rows, all);
        appLanguage = from == AppLanguage.id ? AppLanguage.en : AppLanguage.id;
        final parsed = parseCsv(bytes, fakeNow);
        expect((parsed.rows.length, parsed.unreadable), (rows.length, 0));

        final first = planImport(parsed, const [], all);
        expect(first.newCategories, isEmpty);
        expect(
          [for (final r in assignImportCategories(first.rows, all)) r.categoryId],
          [for (final t in rows) t.categoryId],
        );
        final second = planImport(parsed, rows, all);
        expect((second.rows.length, second.present), (0, rows.length));
      });
    }

    test('kata-kata berkas mengikuti bahasa', () {
      appLanguage = AppLanguage.en;
      final text = utf8.decode(buildCsv(rows, all));
      expect(text, startsWith('Date,Time,Source,Type,Direction,Name,Category,Amount,'));
      expect(text, contains(',Food & Drinks,'));
      expect(text, contains(',Out,'));
      expect(text, contains(',No,'));
      expect(ExportPeriod.all.fileName(fakeNow), 'tally-all.csv');
      appLanguage = AppLanguage.id;
      expect(ExportPeriod.all.fileName(fakeNow), 'tally-semua.csv');
    });

    test('label Inggris kategori bawaan yang sudah diganti nama tidak membuat baru', () {
      expect(matchCategory(all, 'Entertainment')?.id, 'ent');
      expect(matchCategory(all, 'Food & Drinks')?.id, 'food');
    });
  });

  group('input cepat bahasa Inggris', () {
    double? amount(String s) => pickAmount(s, english: true)?.value;

    test('sufiks dan bilangan yang diucapkan', () {
      expect(amount('coffee 20k'), 20000);
      expect(amount('coffee 20 thousand'), 20000);
      expect(amount('rent 2 million'), 2000000);
      expect(amount('rent 1.5m'), 1500000);
      expect(amount('twenty thousand'), 20000);
      expect(amount('one hundred and fifty thousand'), 150000);
      expect(amount('one point five million'), 1500000);
      expect(amount('half a million'), 500000);
      expect(amount('a hundred thousand'), 100000);
      expect(amount('one and a half million'), 1500000);
      expect(amount('fish and chips twenty five thousand'), 25000);
      // Bahasa Indonesia tetap dikenali.
      expect(amount('kopi dua puluh ribu'), 20000);
    });

    test('dalam bahasa Indonesia tidak ada yang berubah', () {
      expect(pickAmount('sewa 2m'), isNull);
      expect(pickAmount('twenty thousand'), isNull);
      expect(pickAmount('rent 2 million'), isNull);
      expect(parseQuickText('salary 5000000').income, isFalse);
      expect(parseQuickText('coffee 20k with gopay').merchant, 'Coffee with');
    });

    test('kata pemasukan dan kata sambung', () {
      final pay = parseQuickText('salary 5 million to mandiri', english: true);
      expect((pay.income, pay.amount, pay.merchant, pay.bank), (true, 5000000, 'Salary', Bank.mandiri));
      final coffee = parseQuickText('coffee twenty thousand with gopay', english: true);
      expect((coffee.merchant, coffee.amount, coffee.source), ('Coffee', 20000, PaySource.gopay));
      for (final word in ['income', 'received', 'bonus']) {
        expect(parseQuickText('$word 10k', english: true).income, isTrue);
      }
    });

    test('isian anggaran mengikuti bahasa', () {
      expect(parseBudgetAmount('1,5m'), isNull);
      appLanguage = AppLanguage.en;
      expect(parseBudgetAmount('1,5m'), 1500000);
      expect(parseBudgetAmount('500k'), 500000);
    });
  });

  test('suara: en_US, dengan tag huruf kecil bila HP juga berbahasa Inggris', () {
    expect(listenLocaleId('id-ID', english: true), 'en_US');
    expect(listenLocaleId('en-US', english: true), 'en_us');
    expect(listenLocaleId('id-ID'), 'id_id');
    expect(listenLocaleId('en-US'), 'id_ID');
  });

  group('catatan_en', () {
    UpdateInfo? read(Object? en) => parseUpdate(utf8.encode(jsonEncode({
          'build': 30,
          'versi': '1.12.0',
          'catatan': ['Panduan baru'],
          'catatan_en': ?en,
        })));

    test('dipakai dalam bahasa Inggris, dibersihkan sama seperti catatan', () {
      final info = read([' New\u202e guide ', '', 'b', 'c', 'd'])!;
      expect(info.localizedNotes, ['Panduan baru']);
      appLanguage = AppLanguage.en;
      expect(info.localizedNotes, ['New guide', 'b', 'c']);
    });

    test('tidak ada atau rusak: pakai catatan, berkas tidak ditolak', () {
      appLanguage = AppLanguage.en;
      for (final bad in [null, 'teks', [1, 2], <String>[], ['  ']]) {
        expect(read(bad)!.localizedNotes, ['Panduan baru'], reason: '$bad');
      }
    });
  });
}
