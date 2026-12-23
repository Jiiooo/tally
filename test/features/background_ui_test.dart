import 'dart:io';
import 'dart:ui' as ui;

import 'package:expense_tracker/background/background_controller.dart';
import 'package:expense_tracker/background/background_state.dart';
import 'package:expense_tracker/background/notices.dart';
import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/budget_watch.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/budget/budget_alerts.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_background.dart';
import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

const _card = 'Sinkron otomatis?';

void main() {
  // Berkas tersendiri: font asli mengubah ukuran teks untuk seluruh isolate tes.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id_ID');
    for (final (family, file) in const [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Bricolage Grotesque', 'assets/fonts/BricolageGrotesque.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
  });

  late FakeNotifier notifier;
  late FakeScheduler scheduler;
  late BackgroundController background;
  late FakeLedger repo;
  late LedgerController ledger;
  final boundary = GlobalKey();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    notifier = FakeNotifier();
    scheduler = FakeScheduler();
  });

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    ThemeData? theme,
    Size size = const Size(360, 800),
    double scale = 1,
    FakeLedger? items,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    background = BackgroundController(userId: 'u1', notifier: notifier, scheduler: scheduler);
    await background.load();
    repo = items ?? FakeLedger();
    ledger = LedgerController(repo, now: () => fakeNow);
    await ledger.load();
    final sync = FakeRepo();
    // Pohon kosong dulu, agar posisi gulir dan provider lama tidak terbawa.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ledger),
          ChangeNotifierProvider.value(value: background),
          ChangeNotifierProvider(
            create: (_) => SyncController(
              repository: sync,
              userEmail: 'saya@example.com',
              service: SyncService(
                repository: sync,
                connect: ({bool interactive = true}) async => FakeGmail([]),
              ),
            ),
          ),
        ],
        child: RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme ?? AppTheme.dark(),
            home: home,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 120, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
  }

  Finder switchFor(String title) => find.widgetWithText(SwitchListTile, title);
  bool value(WidgetTester tester, String title) =>
      tester.widget<SwitchListTile>(switchFor(title)).value;

  group('Pengaturan', () {
    const sync = 'Sinkron di latar belakang';

    testWidgets('bawaan mati: notifikasi terkunci, tidak ada izin yang diminta', (tester) async {
      await show(tester, const SettingsScreen());
      await reveal(tester, switchFor('Notifikasi'));
      expect((value(tester, sync), value(tester, 'Notifikasi')), (false, false));
      expect(tester.widget<SwitchListTile>(switchFor('Notifikasi')).onChanged, isNull);
      expect(find.text('Terakhir jalan di latar belakang: belum pernah'), findsOneWidget);
      expect(find.text('Buka info aplikasi'), findsNothing);
      expect(notifier.asked, 0);
    });

    testWidgets('dinyalakan: dijadwalkan; notifikasi baru meminta izin', (tester) async {
      await show(tester, const SettingsScreen());
      await reveal(tester, switchFor(sync));
      await tester.tap(switchFor(sync));
      await tester.pumpAndSettle();
      expect((value(tester, sync), scheduler.scheduled, notifier.asked), (true, true, 0));
      await reveal(tester, switchFor('Notifikasi'));
      await tester.tap(switchFor('Notifikasi'));
      await tester.pumpAndSettle();
      expect((value(tester, 'Notifikasi'), notifier.asked), (true, 1));
      await reveal(tester, find.text('Buka info aplikasi'));
      await tester.tap(find.text('Buka info aplikasi'));
      expect(notifier.opened, 1);
      await reveal(tester, find.text('Jalankan sekarang (debug)'));
      await tester.tap(find.text('Jalankan sekarang (debug)'));
      expect(scheduler.calls, contains('run'));
    });

    testWidgets('izin ditolak: sinkron tetap menyala dan cara mengizinkan dijelaskan', (
      tester,
    ) async {
      notifier
        ..allowed = false
        ..grant = false;
      await show(tester, const SettingsScreen());
      await reveal(tester, switchFor(sync));
      await tester.tap(switchFor(sync));
      await tester.pumpAndSettle();
      await reveal(tester, switchFor('Notifikasi'));
      await tester.tap(switchFor('Notifikasi'));
      await tester.pumpAndSettle();
      expect((value(tester, sync), value(tester, 'Notifikasi')), (true, false));
      expect(find.textContaining('belum mengizinkan notifikasi'), findsOneWidget);
      await reveal(tester, find.text('Izinkan notifikasi'));
      await tester.tap(find.text('Izinkan notifikasi'));
      expect(notifier.opened, 1);
    });

    testWidgets('hasil run terakhir tampil dengan waktunya', (tester) async {
      const state = BackgroundState();
      await state.bind('u1');
      await state.record(LastRun(DateTime.utc(2026, 12, 15, 12, 7), RunStatus.needsGmail));
      await show(tester, const SettingsScreen());
      await reveal(tester, find.text('Izin Gmail perlu diperbarui'));
      expect(find.textContaining('15 Des 2026'), findsOneWidget);
    });
  });

  group('kartu tawaran di Ringkasan', () {
    testWidgets('baru muncul setelah sinkron manual pertama, lalu tidak lagi', (tester) async {
      await show(tester, const AppShell());
      // Sync otomatis saat dibuka tidak memunculkan tawaran.
      expect(find.text(_card), findsNothing);
      await tester.tap(find.byTooltip('Sinkronkan Gmail'));
      await tester.pumpAndSettle();
      expect(find.text(_card), findsOneWidget);
      await tester.tap(find.text('Nanti saja'));
      await tester.pumpAndSettle();
      expect(find.text(_card), findsNothing);
      await tester.tap(find.byTooltip('Sinkronkan Gmail'));
      await tester.pumpAndSettle();
      expect(find.text(_card), findsNothing);
      expect((scheduler.scheduled, notifier.asked), (false, 0));
    });

    testWidgets('Nyalakan: sinkron dan notifikasi, juga saat belum ada transaksi', (tester) async {
      const state = BackgroundState();
      await state.bind('u1');
      await state.offerReady();
      await show(tester, const DashboardScreen(), items: FakeLedger(items: []));
      expect(find.text(_card), findsOneWidget);
      await tester.tap(find.text('Nyalakan'));
      await tester.pumpAndSettle();
      expect(find.text(_card), findsNothing);
      expect((scheduler.scheduled, background.notifications, notifier.asked), (true, true, 1));
    });
  });

  testWidgets('ketukan notifikasi membuka tabnya, juga saat aplikasi baru dibuka', (tester) async {
    notifier.launch = NoticeTarget.review;
    await show(tester, const AppShell());
    int tab() => tester.widget<IndexedStack>(find.byType(IndexedStack).first).index!;
    expect(tab(), 2);
    notifier.tap!(NoticeTarget.transactions);
    await tester.pumpAndSettle();
    expect(tab(), 1);
    showDialog<void>(
      context: tester.element(find.byType(AppShell)),
      builder: (_) => const AlertDialog(title: Text('Dialog')),
    );
    await tester.pumpAndSettle();
    notifier.tap!(NoticeTarget.settings);
    await tester.pumpAndSettle();
    expect((tab(), find.text('Dialog').evaluate().length), (3, 0));
  });

  testWidgets('aplikasi mati sesudah sinkron latar: ambang tetap diberitahukan saat dibuka', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      BudgetWatch.baselineKey('u1'),
      '{"month":"2026-12","spent":{"food":100000}}',
    );
    await show(
      tester,
      const BudgetAlerts(
        userId: 'u1',
        child: Scaffold(body: SizedBox.expand()),
      ),
      items: FakeLedger(
        items: [txn('a', 90000, DateTime(2026, 12, 15, 12))],
        limits: {'food': 100000},
      ),
    );
    expect(find.text('Makan & Minum sudah 90% dari anggaran'), findsOneWidget);
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('360dp, teks ${scale}x: tanpa overflow, target 48dp, gambar layar', (tester) async {
      Future<void> shot(String name) async {
        // Berkas terlacak hanya ditulis ulang atas permintaan.
        if (scale != 1.0 || Platform.environment['TALLY_SHOTS'] != '1') return;
        final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await render.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('docs/screenshots/background/$name.png');
          await file.create(recursive: true);
          await file.writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      for (final (mode, theme) in [('gelap', AppTheme.dark()), ('terang', AppTheme.light())]) {
        SharedPreferences.setMockInitialValues({});
        notifier = FakeNotifier();
        const state = BackgroundState();
        await state.bind('u1');
        await state.offerReady();
        await show(tester, const DashboardScreen(), theme: theme, scale: scale);
        for (final button in [
          find.widgetWithText(FilledButton, 'Nyalakan'),
          find.widgetWithText(TextButton, 'Nanti saja'),
        ]) {
          expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        }
        await shot('kartu-$mode');

        await state.setEnabled(true);
        await state.record(LastRun(DateTime.utc(2026, 12, 15, 12, 7), RunStatus.ok, count: 3));
        // Tinggi penuh agar seluruh panel terlihat dalam satu gambar.
        final tall = Size(360, scale == 1.0 ? 1100 : 1600);
        await show(tester, const SettingsScreen(), theme: theme, scale: scale, size: tall);
        await reveal(tester, find.text('Buka info aplikasi'));
        for (final target in [
          switchFor('Sinkron di latar belakang'),
          switchFor('Notifikasi'),
          find.widgetWithText(OutlinedButton, 'Buka info aplikasi'),
        ]) {
          expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
        }
        await shot('pengaturan-$mode');

        notifier.allowed = false;
        await state.setNotify(true);
        await state.record(LastRun(DateTime.utc(2026, 12, 15, 13, 7), RunStatus.needsGmail));
        await show(tester, const SettingsScreen(), theme: theme, scale: scale, size: tall);
        await reveal(tester, find.text('Izinkan notifikasi'));
        expect(tester.takeException(), isNull);
        await shot('pengaturan-ditolak-$mode');
      }
    });
  }
}
