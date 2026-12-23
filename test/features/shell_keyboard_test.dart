import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/floating_dock.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

const _height = 820.0;
const _keyboard = 350.0;

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  Widget app() {
    final repo = FakeRepo();
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
            create: (_) => LedgerController(FakeLedger(), now: () => fakeNow)),
        ChangeNotifierProvider(
          create: (_) => SyncController(
            repository: repo,
            userEmail: 'saya@example.com',
            service: SyncService(
              repository: repo,
              connect: ({bool interactive = true}) async => FakeGmail([]),
            ),
          ),
        ),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
    );
  }

  Future<void> open(WidgetTester tester, {double navBar = 0, double textScale = 1}) async {
    tester.view.physicalSize = const Size(360, _height);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(bottom: navBar);
    tester.view.viewPadding = FakeViewPadding(bottom: navBar);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
  }

  /// Seperti Android: papan ketik menutupi bilah navigasi, jadi padding bawah jadi 0.
  Future<void> raiseKeyboard(WidgetTester tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: _keyboard);
    tester.view.padding = FakeViewPadding.zero;
    await tester.pumpAndSettle();
  }

  Rect dock(WidgetTester tester) => tester.getRect(find.byType(FloatingDock));
  Rect fab(WidgetTester tester) => tester.getRect(find.byType(FloatingActionButton));

  Future<void> expectFits(WidgetTester tester, Finder field) async {
    await tester.tap(field);
    await raiseKeyboard(tester);
    final appBar = tester.getRect(find.byType(AppBar)).bottom;
    final list = tester.getRect(
        find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.vertical));
    expect(list.top, appBar);
    expect(list.bottom, _height - _keyboard);
    final text = tester.getRect(field);
    expect(text.top, greaterThanOrEqualTo(appBar));
    expect(text.bottom, lessThanOrEqualTo(_height - _keyboard));
    // Tanpa sisa ruang dok di antara FAB dan papan ketik.
    // FAB menyusut selama papan ketik terbuka; yang diukur tempatnya.
    final slot = find.ancestor(
        of: find.byType(FloatingActionButton), matching: find.byType(AnimatedScale));
    expect(tester.getRect(slot.last).bottom, _height - _keyboard - kFloatingActionButtonMargin);
    expect(tester.takeException(), isNull);
  }

  for (final (navBar, textScale) in [(0.0, 1.0), (0.0, 1.3), (48.0, 1.0), (48.0, 1.3)]) {
    final label = 'bilah navigasi $navBar, huruf $textScale';

    testWidgets('Ringkasan dengan papan ketik ($label)', (tester) async {
      await open(tester, navBar: navBar, textScale: textScale);
      final before = dock(tester);
      await expectFits(tester, find.byKey(const Key('quick-text')));
      // Dok tetap di dasar layar, di balik papan ketik.
      expect(dock(tester), before);
    });

    testWidgets('Transaksi dengan papan ketik ($label)', (tester) async {
      await open(tester, navBar: navBar, textScale: textScale);
      await tester.tap(find.byIcon(Icons.receipt_long_outlined));
      await tester.pumpAndSettle();
      await expectFits(tester, find.byType(TextField));
    });
  }

  for (final navBar in [0.0, 48.0]) {
    testWidgets('tanpa papan ketik posisi dok dan FAB tetap (bilah navigasi $navBar)',
        (tester) async {
      await open(tester, navBar: navBar);
      expect(dock(tester).bottom, _height - FloatingDock.bottomGap - navBar);
      expect(fab(tester).bottom,
          _height - kFloatingActionButtonMargin - FloatingDock.reserved - 2 * navBar);
    });
  }

  testWidgets('papan ketik setengah naik lalu ditutup: dok diam, ruang dok kembali',
      (tester) async {
    await open(tester, navBar: 48);
    final dockBefore = dock(tester);
    final fabBefore = fab(tester);
    double tabPadding() =>
        MediaQuery.paddingOf(tester.element(find.byType(DashboardScreen))).bottom;
    final paddingBefore = tabPadding();

    tester.view.viewInsets = const FakeViewPadding(bottom: 60);
    tester.view.padding = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tabPadding(), paddingBefore - 60);
    expect(dock(tester), dockBefore);

    tester.view.viewInsets = FakeViewPadding.zero;
    tester.view.padding = const FakeViewPadding(bottom: 48);
    await tester.pumpAndSettle();
    expect(tabPadding(), paddingBefore);
    expect(dock(tester), dockBefore);
    expect(fab(tester), fabBefore);
  });

  testWidgets('SnackBar tidak tertutup papan ketik', (tester) async {
    await open(tester);
    await raiseKeyboard(tester);
    ScaffoldMessenger.of(tester.element(find.byType(FloatingDock)))
        .showSnackBar(const SnackBar(content: Text('Tersimpan')));
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.ancestor(
        of: find.text('Tersimpan'), matching: find.byType(Material)).first);
    expect(bar.bottom, lessThanOrEqualTo(_height - _keyboard));
  });
}
