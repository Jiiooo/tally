import 'dart:async';

import 'package:expense_tracker/background/background_controller.dart';
import 'package:expense_tracker/background/background_state.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_background.dart';
import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

const _killed = 'Sinkron otomatis berhenti';
const _failing = 'Sinkron otomatis gagal terus';
const _never = 'Belum pernah berhasil sejak dinyalakan.';

void main() {
  // Berkas tersendiri: font asli mengubah ukuran teks untuk seluruh isolate tes.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id_ID');
    for (final (family, file) in const [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Bricolage Grotesque', 'assets/fonts/BricolageGrotesque.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
  });

  const state = BackgroundState();
  final now = DateTime.utc(2026, 12, 20, 12);
  late FakeNotifier notifier;
  late BackgroundController background;
  late int connects;
  Completer<void>? hold;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    notifier = FakeNotifier();
    connects = 0;
    hold = null;
  });

  /// Sinkron menyala sejak 3 hari lalu, dengan run-run [runs].
  Future<void> enabled(List<LastRun> runs) async {
    await state.bind('u1');
    await state.setEnabled(true, now: now.subtract(const Duration(days: 3)));
    for (final run in runs) {
      await state.record(run);
    }
  }

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    double scale = 1,
    List<String>? items,
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    background = BackgroundController(
      userId: 'u1',
      notifier: notifier,
      scheduler: FakeScheduler(),
      now: () => now,
    );
    await background.load();
    final ledger = LedgerController(
      items == null ? FakeLedger() : FakeLedger(items: []),
      now: () => fakeNow,
    );
    await ledger.load();
    final repo = FakeRepo();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ledger),
          ChangeNotifierProvider.value(value: background),
          ChangeNotifierProvider(
            create: (_) => SyncController(
              repository: repo,
              userEmail: 'saya@example.com',
              service: SyncService(
                repository: repo,
                connect: ({bool interactive = true}) async {
                  if (interactive) connects++;
                  await hold?.future;
                  return FakeGmail([]);
                },
              ),
            ),
          ),
        ],
        child: MaterialApp(theme: AppTheme.dark(), home: home),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('berhenti: teks, tombol auto-start, dan "Nanti saja"', (tester) async {
    await enabled([LastRun(DateTime.utc(2026, 12, 18, 12, 7), RunStatus.ok)]);
    await show(tester, const DashboardScreen());
    expect(find.text(_killed), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'^Terakhir berhasil 18 Des 2026, .+\. HP ini kemungkinan')),
      findsOneWidget,
    );
    expect(find.text('Sinkron otomatis?'), findsNothing);
    await tester.tap(find.text('Buka pengaturan'));
    expect(notifier.autoStart, 1);
    await tester.tap(find.text('Nanti saja'));
    await tester.pumpAndSettle();
    expect(find.text(_killed), findsNothing);
  });

  testWidgets('belum pernah berhasil, juga saat belum ada transaksi', (tester) async {
    await enabled([]);
    await show(tester, const DashboardScreen(), items: const []);
    expect(find.textContaining('$_never HP ini'), findsOneWidget);
  });

  testWidgets('gagal terus: ringkasan run dan sinkron dengan tangan', (tester) async {
    await enabled([LastRun(now.subtract(const Duration(hours: 1)), RunStatus.needsGmail)]);
    await show(tester, const DashboardScreen());
    expect(find.text(_failing), findsOneWidget);
    expect(find.text('$_never Izin Gmail perlu diperbarui.'), findsOneWidget);
    hold = Completer<void>();
    final button = find.widgetWithText(FilledButton, 'Sinkronkan sekarang');
    await tester.tap(button);
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    hold!.complete();
    await tester.pumpAndSettle();
    expect(connects, 1);
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  });

  testWidgets('tidak macet: tidak ada kartu', (tester) async {
    await enabled([LastRun(now.subtract(const Duration(hours: 1)), RunStatus.ok)]);
    await show(tester, const DashboardScreen());
    expect(find.text(_killed), findsNothing);
    expect(find.text(_failing), findsNothing);
  });

  testWidgets('Pengaturan: baris macet tetap ada walau kartu ditunda', (tester) async {
    await enabled([]);
    await state.snooze(now.add(const Duration(days: 1)));
    await show(tester, const SettingsScreen());
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text(_never), 120, scrollable: list);
    final line = tester.widget<Text>(find.text(_never));
    expect(line.style!.color, AppTheme.dark().colorScheme.secondary);
    final autoStart = find.widgetWithText(OutlinedButton, 'Buka pengaturan auto-start');
    final info = find.widgetWithText(OutlinedButton, 'Buka info aplikasi');
    await tester.scrollUntilVisible(info, 120, scrollable: list);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(autoStart).dy, lessThan(tester.getTopLeft(info).dy));
    await tester.ensureVisible(autoStart);
    await tester.pumpAndSettle();
    await tester.tap(autoStart);
    expect((notifier.autoStart, notifier.opened), (1, 0));
  });

  for (final runs in ['berhenti', 'gagal']) {
    testWidgets('360dp, teks 2x, $runs: tanpa overflow, target 48dp', (tester) async {
      await enabled([
        if (runs == 'gagal') LastRun(now.subtract(const Duration(hours: 1)), RunStatus.needsOpen),
      ]);
      await show(tester, const DashboardScreen(), scale: 2, items: const []);
      final later = find.widgetWithText(TextButton, 'Nanti saja');
      await tester.ensureVisible(later);
      await tester.pumpAndSettle();
      expect(tester.getSize(later).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    });
  }
}
