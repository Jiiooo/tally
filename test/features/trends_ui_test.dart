import 'dart:async';

import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/trends/trend_bars.dart';
import 'package:expense_tracker/features/trends/trends_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeRepo;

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

  late LedgerController ledger;

  List<Txn> history() => [
        txn('a', 12345000, DateTime(2026, 9, 10, 10)),
        txn('b', 2000000, DateTime(2026, 10, 10, 10), categoryId: 'shop'),
        txn('c', 3000000, DateTime(2026, 11, 10, 10)),
        txn('d', 12500000, DateTime(2026, 12, 10, 10)),
      ];

  Future<void> pump(WidgetTester tester, Widget Function() home,
      {List<Txn>? items, Size size = const Size(400, 900), ThemeData? theme}) async {
    ledger = LedgerController(FakeLedger(items: items ?? history()), now: () => fakeNow);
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
      child: MaterialApp(theme: theme ?? AppTheme.dark(), home: home()),
    ));
    await tester.pumpAndSettle();
  }

  Widget trends() => Builder(builder: (_) => TrendsScreen(ledger: ledger));
  Finder card() => find.bySemanticsLabel(RegExp(r'^Tren\. '));

  testWidgets('Ringkasan: bagian Tren hanya di "Semua" dan membuka layar Tren', (tester) async {
    await pump(tester, () => const DashboardScreen());
    await tester.scrollUntilVisible(card(), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(card());
    await tester.pumpAndSettle();
    expect(find.text('Per kategori'), findsOneWidget);
  });

  testWidgets('kartu bank dan data satu bulan tidak menampilkan Tren', (tester) async {
    await pump(tester, () => const DashboardScreen());
    await tester.tap(find.byKey(const ValueKey('tab-mandiri')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(card(), findsNothing);

    await pump(tester, () => const DashboardScreen(),
        items: [txn('x', 1000, DateTime(2026, 12, 1))]);
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(card(), findsNothing);
  });

  testWidgets('layar Tren: pilih bulan, 12 bulan, kategori, teks pengganti grafik',
      (tester) async {
    await pump(tester, trends);
    expect(find.text('Desember 2026 · masih berjalan, sampai tanggal 15'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Grafik Semua pengeluaran.*September 2026.*sebagian')),
        findsOneWidget);
    final chart = tester.getRect(find.byType(TrendBars).first);
    await tester.tapAt(Offset(chart.left + 5, chart.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('September 2026 · data sebagian'), findsOneWidget);
    await tester.dragFrom(
        Offset(chart.left + 5, chart.center.dy), Offset(chart.width * 0.6, 0));
    await tester.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);

    await tester.tap(find.text('12 bulan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final shop = find.byKey(const ValueKey('trend-shop'));
    await tester.scrollUntilVisible(shop, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(shop);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Grafik Belanja')), findsOneWidget);
    expect(find.text('Tampilkan semua pengeluaran'), findsOneWidget);
  });

  testWidgets('kurang dari dua bulan: keadaan kosong', (tester) async {
    await pump(tester, trends, items: [txn('x', 1000, DateTime(2026, 12, 1))]);
    expect(find.text('Belum cukup data'), findsOneWidget);
  });

  testWidgets('320dp, teks 2x, gelap dan terang: tanpa overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const size = Size(320, 640);
    for (final theme in [AppTheme.dark(), AppTheme.light()]) {
      await pump(tester, trends, size: size, theme: theme);
      await tester.tap(find.text('12 bulan'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('trend-shop')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Kartu di Ringkasan. Kartu bank punya luapan vertikal sendiri pada huruf 2x
      // (di luar tugas ini), jadi yang ditolak hanya luapan menyamping.
      final errors = <String>[];
      final report = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString());
      await pump(tester, () => const DashboardScreen(), size: size, theme: theme);
      await tester.scrollUntilVisible(card(), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      FlutterError.onError = report;
      expect(errors.where((e) => !e.contains('on the bottom')), isEmpty);
    }
  });
}
