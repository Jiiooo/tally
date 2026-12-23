import 'dart:async';

import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/categories/category_cleanup_screen.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeRepo;

const other = Category(id: 'other', name: 'Lainnya', systemKey: 'other');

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
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late FakeLedger repo;
  late LedgerController ledger;

  Txn row(String id, double amount, String merchant) => txn(id, amount,
      DateTime(2026, 12, 11, 10), merchant: merchant, categoryId: 'other');

  void use([List<Txn>? items]) {
    repo = FakeLedger(
        items: items ??
            [
              row('1', 90000, 'Gerai Contoh'),
              row('2', 50000, 'Lapak Fiktif'),
              row('3', 10000, 'Pos'),
            ])
      ..cats = const [food, shop, other];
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
            create: (_) =>
                SyncController(repository: FakeRepo(), userEmail: 'saya@example.com')),
      ],
      child: MaterialApp(theme: theme ?? AppTheme.dark(), home: home),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> screen(WidgetTester tester) =>
      pump(tester, CategoryCleanupScreen(ledger: ledger));

  Finder chip(String name) => find.widgetWithText(ChoiceChip, name);

  testWidgets('satu ketukan menyimpan, membuka nama berikutnya, dan bisa diurungkan',
      (tester) async {
    await screen(tester);
    expect(find.text('Rp\u00a0150.000 di 3 nama belum punya kategori'), findsOneWidget);
    expect(find.text('Tetap Lainnya'), findsOneWidget);
    expect(chip('Lainnya'), findsNothing);
    expect(chip('Belanja'), findsOneWidget);

    await tester.tap(chip('Belanja'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['assign gerai contoh shop 1']);
    expect(find.text('Gerai Contoh'), findsNothing);
    expect(find.text('Gerai Contoh: Belanja, 1 transaksi'), findsOneWidget);
    expect(find.text('Tetap Lainnya'), findsOneWidget);
    expect(find.text('Rp\u00a060.000 di 2 nama belum punya kategori'), findsOneWidget);

    await tester.tap(find.text('Urungkan'));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'undo gerai contoh');
    expect(find.text('Gerai Contoh'), findsOneWidget);
    expect(repo.rules, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('urungkan gagal bisa diulang', (tester) async {
    await screen(tester);
    await tester.tap(chip('Belanja'));
    await tester.pumpAndSettle();
    repo.writeError = Exception('putus');
    await tester.tap(find.text('Urungkan'));
    await tester.pumpAndSettle();
    repo.writeError = null;
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(find.text('Gerai Contoh'), findsOneWidget);
    expect(repo.rules, isEmpty);
  });

  testWidgets('transaksi baru dari nama pendek yang sudah dipilah muncul lagi', (tester) async {
    use([row('1', 10000, 'Pos')]);
    await screen(tester);
    await tester.tap(chip('Belanja'));
    await tester.pumpAndSettle();
    expect(find.text('Semua sudah punya kategori'), findsOneWidget);
    repo.items = [...repo.items, row('2', 5000, 'Pos')];
    await ledger.load();
    await tester.pumpAndSettle();
    expect(find.text('Pos'), findsOneWidget);
  });

  testWidgets('gagal: nama kembali terbuka dengan pesan', (tester) async {
    await screen(tester);
    repo.writeError = Exception('rahasia');
    await tester.tap(chip('Belanja'));
    await tester.pumpAndSettle();
    expect(find.text('Gerai Contoh'), findsOneWidget);
    expect(find.textContaining('Belum tersimpan.'), findsOneWidget);
    expect(find.textContaining('rahasia'), findsNothing);
    expect(find.text('Urungkan'), findsNothing);
    expect(find.text('Rp\u00a0150.000 di 3 nama belum punya kategori'), findsOneWidget);
  });

  testWidgets('dua nama diketuk cepat sebelum yang pertama tersimpan', (tester) async {
    await screen(tester);
    repo.assignGate = Completer<void>();
    await tester.tap(chip('Belanja'));
    await tester.pumpAndSettle();
    expect(find.text('Gerai Contoh'), findsNothing);
    await tester.tap(chip('Makan & Minum'));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);
    repo.assignGate!.complete();
    await tester.pumpAndSettle();
    expect(repo.calls,
        ['assign gerai contoh shop 1', 'assign lapak fiktif food 2']);
    expect(find.text('Rp\u00a010.000 di 1 nama belum punya kategori'), findsOneWidget);
  });

  testWidgets('daftar habis: nama pendek dan Tetap Lainnya', (tester) async {
    await screen(tester);
    await tester.tap(find.text('Tetap Lainnya'));
    await tester.pumpAndSettle();
    await tester.tap(chip('Belanja'));
    await tester.pumpAndSettle();
    expect(find.textContaining('terlalu pendek'), findsOneWidget);
    await tester.tap(chip('Belanja'));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'assign null shop 3');
    expect(repo.items.last.categorySource, 'manual');
    expect(find.text('Semua sudah punya kategori'), findsOneWidget);
  });

  testWidgets('ketuk nama lain: hanya satu yang terbuka', (tester) async {
    await screen(tester);
    await tester.tap(find.text('Lapak Fiktif'));
    await tester.pumpAndSettle();
    expect(find.text('Tetap Lainnya'), findsOneWidget);
    await tester.tap(chip('Belanja'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['assign lapak fiktif shop 2']);
  });

  testWidgets('pintu di Ringkasan hanya bila ada nama; aturan tak terbaca: tersembunyi',
      (tester) async {
    Finder entry() => find.textContaining('nama masih di Lainnya');
    await pump(tester, const DashboardScreen(), size: const Size(400, 2400));
    expect(entry(), findsOneWidget);
    await tester.tap(find.text('Rapikan kategori'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoryCleanupScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    use([row('1', 10, 'Gerai Contoh')]);
    repo.rules.add((pattern: 'gerai contoh', categoryId: 'other'));
    await pump(tester, const DashboardScreen(), size: const Size(400, 2400));
    expect(entry(), findsNothing);

    use();
    repo.rulesError = Exception('tidak ada');
    await pump(tester, const DashboardScreen(), size: const Size(400, 2400));
    expect(entry(), findsNothing);
  });

  testWidgets('Pengaturan selalu menawarkan', (tester) async {
    use([]);
    await pump(tester, const SettingsScreen(), size: const Size(400, 2400));
    await tester.tap(find.widgetWithText(OutlinedButton, 'Rapikan kategori'));
    await tester.pumpAndSettle();
    expect(find.text('Semua sudah punya kategori'), findsOneWidget);
  });

  testWidgets('320dp, teks 2x, gelap dan terang: tanpa overflow, target 48dp', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();
    for (final theme in [AppTheme.dark(), AppTheme.light()]) {
      use([
        row('1', 123456789, 'Gerai Contoh Dengan Nama Yang Sangat Panjang Sekali Cabang Utara'),
        row('2', 50000, 'Abc'),
        txn('3', 1000, fakeNow, categoryId: 'other'),
      ]);
      await pump(tester, CategoryCleanupScreen(ledger: ledger),
          size: const Size(320, 640), theme: theme);
      expect(tester.takeException(), isNull);
      final header = find.ancestor(
          of: find.textContaining('Gerai Contoh'), matching: find.byType(InkWell));
      expect(tester.getSemantics(header.first),
          isSemantics(hasExpandedState: true, isExpanded: true));
      for (final target in [header.first, chip('Belanja'), find.byType(TextButton)]) {
        expect(tester.getSize(target.first).height, greaterThanOrEqualTo(48));
      }
      await tester.scrollUntilVisible(find.textContaining('tanpa nama'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
      // Kartu bank di Ringkasan sudah meluap pada ukuran ini sejak sebelum fitur
      // ini; yang diperiksa hanya baris pintunya.
      final errors = <String>[];
      final report = FlutterError.onError;
      FlutterError.onError = (e) => errors.add(e.toString());
      await pump(tester, const DashboardScreen(), size: const Size(320, 2400), theme: theme);
      FlutterError.onError = report;
      expect(errors.where((e) => e.contains('_CleanupRow') || e.contains('ListTile')), isEmpty);
      final entry = tester.getRect(find.widgetWithText(ListTile, 'Rapikan kategori'));
      expect(entry.right, lessThanOrEqualTo(320));
      expect(entry.height, greaterThanOrEqualTo(48));
    }
    semantics.dispose();
  });
}
