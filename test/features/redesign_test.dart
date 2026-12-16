import 'dart:async';

import 'package:expense_tracker/core/motion.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/core/theme_controller.dart';
import 'package:expense_tracker/features/settings/theme_section.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/dashboard/card_stack.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/transactions/swipe_category.dart';
import 'package:expense_tracker/features/transactions/transactions_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  late FakeLedger repo;
  late LedgerController ledger;

  setUp(() {
    repo = FakeLedger();
    ledger = LedgerController(repo, now: () => fakeNow);
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sync = FakeRepo();
    unawaited(ledger.load());
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: ledger),
        ChangeNotifierProvider(
          create: (_) => SyncController(
            repository: sync,
            userEmail: 'saya@example.com',
            service: SyncService(
                repository: sync, connect: ({bool interactive = true}) async => FakeGmail([])),
          ),
        ),
      ],
      child: MaterialApp(theme: AppTheme.dark(), home: home),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('tumpukan kartu: geser mengganti total dan daftar, lalu kembali', (tester) async {
    await pump(tester, const DashboardScreen());
    expect(find.text('Rp 137.000'), findsOneWidget);

    // Semua -> Mandiri: hanya transaksi Mandiri.
    await tester.fling(find.byType(CardStack), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Rp 137.000'), findsNothing);
    expect(find.text('Warung Contoh'), findsOneWidget);
    expect(find.text('Toko Rekaan'), findsNothing);

    await tester.fling(find.byType(CardStack), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Rp 137.000'), findsOneWidget);
  });

  testWidgets('tumpukan kartu: chip bank sebagai alternatif tanpa geser', (tester) async {
    await pump(tester, const DashboardScreen());
    await tester.tap(find.byKey(const ValueKey('tab-blu')));
    await tester.pumpAndSettle();
    expect(find.text('blu BCA Digital'), findsOneWidget);
    expect(find.text('Toko Rekaan'), findsNWidgets(2));
    expect(find.text('Warung Contoh'), findsNothing);
  });

  testWidgets('count-up: naik dari 0 ke nilai akhir, lalu dari nilai lama', (tester) async {
    Widget app(double v) => MaterialApp(
        home: CountUp(value: v, builder: (_, shown) => Text('${shown.toInt()}')));
    int shown() => int.parse(tester.widget<Text>(find.byType(Text)).data!);

    await tester.pumpWidget(app(1000));
    expect(shown(), 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(shown(), inExclusiveRange(0, 1000));
    await tester.pumpAndSettle();
    expect(shown(), 1000);

    await tester.pumpWidget(app(2000));
    await tester.pump(const Duration(milliseconds: 100));
    expect(shown(), inExclusiveRange(1000, 2000));
    await tester.pumpAndSettle();
    expect(shown(), 2000);
  });

  for (final source in ['auto', 'manual']) {
    testWidgets('geser baris: urungkan mengembalikan kategori dan asalnya ($source)',
        (tester) async {
      repo.items = [
        txn('1', 37000, DateTime(2026, 12, 15, 19),
            merchant: 'Warung Contoh', categorySource: source),
      ];
      await pump(tester, const TransactionsScreen());
      await tester.drag(find.text('Warung Contoh'), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(find.text('Kategori untuk Warung Contoh'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Belanja'));
      await tester.pumpAndSettle();
      expect(repo.calls, ['update 1 shop null manual']);
      await tester.tap(find.text('Urungkan'));
      await tester.pumpAndSettle();
      expect(repo.calls.last, 'restore 1 food $source');
    });
  }

  testWidgets('geser baris: geseran pendek tidak melakukan apa-apa', (tester) async {
    await pump(tester, const TransactionsScreen());
    await tester.drag(find.text('Warung Contoh'), const Offset(SwipeAction.threshold / 2, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kategori untuk'), findsNothing);
  });

  testWidgets('tarik ke bawah menyinkronkan dan memuat ulang', (tester) async {
    await pump(tester, const TransactionsScreen());
    repo.items = [txn('baru', 5000, fakeNow, merchant: 'Kios Fiktif')];
    await tester.drag(find.text('Warung Contoh'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('Kios Fiktif'), findsOneWidget);
  });

  testWidgets('FAB menyusut saat gulir turun, muncul saat naik dan di ujung', (tester) async {
    repo.items = [
      for (var i = 0; i < 30; i++)
        txn('$i', 1000, DateTime(2026, 12, 15, 10), merchant: 'Toko Rekaan $i'),
    ];
    await pump(tester, const TransactionsScreen());
    tester.view.physicalSize = const Size(400, 700);
    await tester.pumpAndSettle();
    double scale() => tester
        .widgetList<AnimatedScale>(find.ancestor(
            of: find.byType(FloatingActionButton), matching: find.byType(AnimatedScale)))
        .last
        .scale;
    final list = find.byType(ListView);

    expect(scale(), 1);
    await tester.drag(list, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(scale(), 0);

    // Gestur naik yang berakhir dengan geseran 0 px tetap memunculkan tombol.
    final gesture = await tester.startGesture(tester.getCenter(list));
    await gesture.moveBy(const Offset(0, 40));
    await gesture.moveBy(const Offset(0, 60));
    await gesture.moveBy(Offset.zero);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scale(), 1);

    for (var i = 0; i < 2; i++) {
      await tester.drag(list, const Offset(0, -5000));
      await tester.pumpAndSettle();
    }
    expect(scale(), 1, reason: 'berhenti di ujung bawah');
    // Baris terakhir tidak tertutup tombol.
    expect(tester.getBottomLeft(find.text('Toko Rekaan 29')).dy,
        lessThan(tester.getTopLeft(find.byType(FloatingActionButton)).dy));
  });

  testWidgets('tema: default gelap, pilihan tersimpan di perangkat', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final theme = await ThemeController.load();
    expect(theme.mode, ThemeMode.dark);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListenableBuilder(
                listenable: theme, builder: (_, _) => ThemeSection(controller: theme)))));
    await tester.tap(find.text('Ikuti sistem'));
    await tester.pump();
    expect(theme.mode, ThemeMode.system);
    expect((await ThemeController.load()).mode, ThemeMode.system);
  });
}
