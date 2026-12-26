import 'dart:convert';

import 'package:expense_tracker/core/language.dart';
import 'package:expense_tracker/data/csv_export.dart';
import 'package:expense_tracker/data/csv_import.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/categories/category_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_ledger.dart';

const own = Category(id: 'own', name: ' shopping ');

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));
  setUp(() => appLanguage = AppLanguage.en);
  tearDown(() => appLanguage = AppLanguage.id);

  Future<(FakeLedger, LedgerController)> loaded(List<Category> cats) async {
    final fake = FakeLedger()..cats = cats;
    final ledger = LedgerController(fake, now: () => fakeNow);
    await ledger.load();
    return (fake, ledger);
  }

  test('hanya bawaan yang kembar diberi "(built-in)", dalam bahasa Inggris', () async {
    final (_, ledger) = await loaded(const [food, shop, own]);
    expect([for (final c in ledger.categories) c.label], [
      'Food & Drinks',
      'Shopping (built-in)',
      ' shopping ',
    ]);
    appLanguage = AppLanguage.id;
    expect(ledger.category('shop')!.label, 'Belanja');
  });

  test('dihitung ulang sesudah membuat dan menghapus, juga bila muat ulang gagal', () async {
    final (fake, ledger) = await loaded(const [food, shop]);
    expect(ledger.category('shop')!.label, 'Shopping');
    fake.readError = Exception('putus');
    final (:error, :id) =
        await ledger.createCategory(name: 'Lain', icon: 'more_horiz', color: '#8E5BA8');
    expect((error, id != null), (null, true));
    expect(ledger.category('shop')!.label, 'Shopping');

    fake
      ..readError = null
      ..cats = const [food, shop, own];
    await ledger.load();
    fake.readError = Exception('putus');
    expect(ledger.category('shop')!.label, 'Shopping (built-in)');
    await ledger.deleteCategory('own', 'shop');
    expect(ledger.category('shop')!.label, 'Shopping');
  });

  test('CSV menulis nama tersimpan dan impor mengembalikannya', () async {
    final rows = sampleTransactions().skip(2).take(2).toList(); // kategori 'shop'
    final (_, ledger) = await loaded(const [food, shop, own]);
    final bytes = buildCsv(rows, ledger.categories);
    final text = utf8.decode(bytes);
    expect(text, isNot(contains('built-in')));
    expect(text, contains(',Belanja,'));
    final parsed = parseCsv(bytes, fakeNow);
    expect(
      [for (final r in assignImportCategories(parsed.rows, ledger.categories)) r.categoryId],
      ['shop', 'shop'],
    );
  });

  testWidgets('form ubah terisi "Shopping"; disimpan tanpa diubah tidak mengganti nama',
      (tester) async {
    final (fake, ledger) = await loaded(const [food, shop, own]);
    final saved = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CategoryForm(
              ledger: ledger, category: ledger.category('shop'), onSaved: saved.add),
        ),
      ),
    ));
    final field = tester.widget<TextField>(find.byKey(const Key('category-name')));
    expect(field.controller!.text, 'Shopping');
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(saved, ['shop']);
    expect(fake.calls.single, contains('Belanja'));
    expect(find.textContaining('already uses'), findsNothing);
  });
}
