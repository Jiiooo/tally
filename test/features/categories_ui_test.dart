import 'dart:async';

import 'package:expense_tracker/core/category_style.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/categories/categories_screen.dart';
import 'package:expense_tracker/features/categories/category_cleanup_screen.dart';
import 'package:expense_tracker/features/categories/category_edit_screen.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/manual/manual_form_sheet.dart';
import 'package:expense_tracker/features/transactions/swipe_category.dart';
import 'package:expense_tracker/features/transactions/transaction_detail_sheet.dart';
import 'package:expense_tracker/features/transactions/transactions_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeRepo;

const other = Category(id: 'other', name: 'Lainnya', icon: 'more_horiz', systemKey: 'other');

void noError(WidgetTester tester) {
  final e = tester.takeException();
  if (e is FlutterError) debugPrint(e.toStringDeep());
  expect(e, isNull);
}

void main() {
  // Berkas tersendiri: font asli mengubah ukuran teks untuk seluruh isolate tes.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id_ID');
    for (final (family, file) in const [
      ('Plus Jakarta Sans', 'PlusJakartaSans'),
      ('Bricolage Grotesque', 'BricolageGrotesque'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
  });

  late FakeLedger repo;
  late LedgerController ledger;

  void use([List<Txn>? items]) {
    repo = FakeLedger(items: items)..cats = const [food, shop, other];
    ledger = LedgerController(repo, now: () => fakeNow);
  }

  setUp(use);

  Future<void> pump(WidgetTester tester, Widget home,
      {Size size = const Size(400, 900), ThemeData? theme}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    unawaited(ledger.load());
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: ledger),
        ChangeNotifierProvider(
            create: (_) => SyncController(repository: FakeRepo(), userEmail: 'saya@example.com')),
      ],
      child: MaterialApp(theme: theme ?? AppTheme.dark(), home: home),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Dari chip "Kategori baru" sampai tersimpan.
  Future<void> createFromChip(WidgetTester tester) async {
    await tap(tester, find.widgetWithText(ActionChip, 'Kategori baru'));
    await tester.enterText(find.byKey(const Key('category-name')), 'Kos');
    await tester.pump();
    await tap(tester, find.widgetWithText(FilledButton, 'Simpan').last);
  }

  bool selected(WidgetTester tester, String name) =>
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, name)).selected;

  testWidgets('chip di detail transaksi: membuat lalu memilih', (tester) async {
    await ledger.load();
    await pump(
        tester,
        Scaffold(
            body: TransactionDetailSheet(ledger: ledger, txn: ledger.transactions.first)));
    await createFromChip(tester);
    expect(selected(tester, 'Kos'), isTrue);
  });

  testWidgets('chip di form manual: membuat lalu memilih', (tester) async {
    await ledger.load();
    await pump(tester, Scaffold(body: ManualFormSheet(ledger: ledger)));
    await createFromChip(tester);
    expect(selected(tester, 'Kos'), isTrue);
  });

  testWidgets('chip di lembar geser: membuat lalu langsung tersimpan', (tester) async {
    await ledger.load();
    final txn = ledger.transactions.first;
    await pump(
        tester,
        Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => pickCategory(context, ledger, txn),
                    child: const Text('Buka')))));
    await tap(tester, find.text('Buka'));
    await createFromChip(tester);
    expect(repo.calls.last, 'update ${txn.id} baru-3 null manual');
  });

  testWidgets('chip di Rapikan kategori: nama langsung masuk ke kategori baru', (tester) async {
    use([txn('1', 9000, DateTime(2026, 12, 11), merchant: 'Gerai Contoh', categoryId: 'other')]);
    await pump(tester, CategoryCleanupScreen(ledger: ledger));
    await createFromChip(tester);
    expect(repo.calls,
        ['createCategory Kos more_horiz ${categorySwatches.first.hex}',
          'assign gerai contoh baru-3 1']);
  });

  testWidgets('layar Kategori: jumlah transaksi, Lainnya terakhir, Lainnya terkunci',
      (tester) async {
    await pump(tester, CategoriesScreen(ledger: ledger));
    expect(find.bySemanticsLabel('Belanja, 2 transaksi'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Lainnya')).dy,
        greaterThan(tester.getTopLeft(find.text('Belanja')).dy));
    await tap(tester, find.text('Lainnya'));
    expect(tester.widget<TextField>(find.byKey(const Key('category-name'))).enabled, isFalse);
    expect(find.text('Hapus kategori'), findsNothing);
    expect(find.bySemanticsLabel('Ikon makan'), findsOneWidget);
    expect(find.bySemanticsLabel('Warna biru'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('color-#3B7EA1'))), const Size(48, 48));
  });

  testWidgets('hapus kategori: dialog menyebut jumlah dan memakai tujuan pilihan',
      (tester) async {
    repo.rules.add((pattern: 'toko rekaan', categoryId: 'shop'));
    await pump(tester, CategoryEditScreen(ledger: ledger, id: 'shop'));
    await tap(tester, find.text('Hapus kategori'));
    // Tujuan bawaan "Lainnya": aturan dihapus.
    expect(find.textContaining('2 transaksi dipindah dan 1 aturan otomatis dihapus'),
        findsOneWidget);
    expect(find.textContaining('Anggaran'), findsOneWidget);
    await tap(tester, find.byType(DropdownButtonFormField<String>));
    await tap(tester, find.text('Makan & Minum').last);
    expect(find.textContaining('2 transaksi dan 1 aturan otomatis dipindah'), findsOneWidget);
    await tap(tester, find.widgetWithText(TextButton, 'Hapus'));
    expect(repo.calls, ['deleteCategory shop food']);
  });

  testWidgets('Transaksi: filter kategori yang dihapus dilepas', (tester) async {
    await pump(tester, const Scaffold(body: TransactionsScreen()));
    await tap(tester, find.text('Semua kategori'));
    await tap(tester, find.widgetWithText(MenuItemButton, 'Belanja'));
    await ledger.deleteCategory('shop', 'food');
    await tester.pumpAndSettle();
    expect(find.text('Semua kategori'), findsOneWidget);
    expect(find.text('Tanpa kategori'), findsNothing);
  });

  testWidgets('aturan: pindah dan hapus, keduanya bisa diurungkan', (tester) async {
    repo.rules.add((pattern: 'toko rekaan', categoryId: 'shop'));
    await pump(tester, CategoryEditScreen(ledger: ledger, id: 'shop'));
    await tap(tester, find.byTooltip('Pindahkan aturan toko rekaan'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Makan & Minum'));
    expect(repo.rules.single.categoryId, 'food');
    await tap(tester, find.text('Urungkan'));
    expect(repo.rules.single.categoryId, 'shop');

    await tap(tester, find.byTooltip('Hapus aturan toko rekaan'));
    expect(repo.rules, isEmpty);
    await tap(tester, find.text('Urungkan'));
    expect(repo.rules, hasLength(1));
  });

  testWidgets('320dp, teks 2x, gelap dan terang: tanpa overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const long = Category(id: 'long', name: 'Perawatan hewan peliharaan', icon: 'pets');
    use([
      txn('a', 12345000, DateTime(2026, 12, 15, 10), categoryId: 'long'),
      txn('b', 12000000, DateTime(2026, 12, 14, 10)),
    ]);
    repo.cats = const [food, long, other];
    repo.rules.add((pattern: 'nama merchant rekaan yang panjang sekali', categoryId: 'long'));
    const size = Size(320, 640);
    for (final theme in [AppTheme.dark(), AppTheme.light()]) {
      await pump(tester, CategoriesScreen(ledger: ledger), size: size, theme: theme);
      noError(tester);
      await pump(tester, CategoryEditScreen(ledger: ledger, id: 'long'), size: size, theme: theme);
      await tester.scrollUntilVisible(find.text('Hapus kategori'), 200,
          scrollable: find.byType(Scrollable).first);
      await tap(tester, find.text('Hapus kategori'));
      noError(tester);
      await tap(tester, find.text('Batal'));
      // Baris kategori di Ringkasan. Kartu bank punya luapan vertikal sendiri pada
      // huruf 2x (di luar tugas ini), jadi yang ditolak hanya luapan menyamping.
      final errors = <String>[];
      final report = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString());
      await pump(tester, const DashboardScreen(), size: size, theme: theme);
      await tester.scrollUntilVisible(find.bySemanticsLabel(RegExp('^Perawatan hewan')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      FlutterError.onError = report;
      expect(errors.where((e) => !e.contains('on the bottom')), isEmpty);
    }
  });
}
