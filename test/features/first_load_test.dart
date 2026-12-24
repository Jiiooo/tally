import 'dart:async';

import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/empty_state.dart';
import 'package:expense_tracker/core/floating_dock.dart';
import 'package:expense_tracker/core/motion.dart';
import 'package:expense_tracker/core/state_views.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

const loading = 'Memuat data…';
const slow = 'Koneksinya lambat. Masih memuat…';
const stuck = 'Belum berhasil juga. Periksa internetmu.';

final card = find.byKey(const Key('first-load-card'));
/// Hanya garis tak tentu; meter anggaran Ringkasan punya nilai.
final bars = find.byWidgetPredicate((w) => w is LinearProgressIndicator && w.value == null);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    // Ukuran nyata: font bawaan test jauh lebih lebar.
    for (final (family, file) in [
      ('Bricolage Grotesque', 'BricolageGrotesque'),
      ('Plus Jakarta Sans', 'PlusJakartaSans'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  late FakeLedger fake;
  late LedgerController ledger;
  late SyncController sync;

  Future<void> pump(
    WidgetTester tester, {
    Widget? home,
    ValueNotifier<bool>? cover,
    Size size = const Size(360, 820),
    double textScale = 1,
    ThemeData? theme,
    Completer<void>? syncGate,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 24);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    fake = FakeLedger()..gate = Completer<void>();
    ledger = LedgerController(fake, now: () => fakeNow);
    final repo = FakeRepo();
    sync = SyncController(
      repository: repo,
      userEmail: 'saya@example.com',
      service: SyncService(
          repository: repo,
          connect: ({bool interactive = true}) async {
            await syncGate?.future;
            return FakeGmail([]);
          }),
    );
    unawaited(ledger.load());
    final screen = home ??
        Scaffold(
            appBar: AppBar(),
            body: ListenableBuilder(
                listenable: ledger,
                builder: (context, _) =>
                    LedgerBody(ledger: ledger, builder: (_) => const Text('isi'))));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: ledger),
        ChangeNotifierProvider.value(value: sync),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.dark(),
        locale: const Locale('id', 'ID'),
        supportedLocales: const [Locale('id', 'ID')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: cover == null ? screen : CoverScope(notifier: cover, child: screen),
      ),
    ));
  }

  /// Majukan waktu, lalu selesaikan pudar silang. pumpAndSettle tidak bisa: garisnya berulang.
  Future<void> wait(WidgetTester tester, int ms) async {
    await tester.pump(Duration(milliseconds: ms));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void expectPlain() {
    expect(bars, findsOneWidget);
    expect(card, findsNothing);
    expect(find.byType(WorkingTally), findsNothing);
    for (final text in [loading, slow, stuck, 'Coba lagi']) {
      expect(find.text(text), findsNothing);
    }
  }

  void expectStage(String message) {
    expect(bars, findsOneWidget);
    expect(card, findsOneWidget);
    expect(find.byType(WorkingTally), findsOneWidget);
    for (final text in [loading, slow, stuck]) {
      expect(find.text(text), text == message ? findsOneWidget : findsNothing);
    }
    expect(find.text('Coba lagi'), message == stuck ? findsOneWidget : findsNothing);
  }

  /// Dari 0 sampai tahap yang diminta.
  Future<void> toStage(WidgetTester tester, int stage) async {
    if (stage >= 1) await wait(tester, 900);
    if (stage >= 2) await wait(tester, 4200);
    if (stage >= 3) await wait(tester, 10000);
  }

  /// Lepaskan baca yang tertahan: batas waktu milik LedgerController ikut selesai.
  Future<void> release(WidgetTester tester) async {
    if (!fake.gate!.isCompleted) fake.gate!.complete();
    await tester.pump();
  }

  /// Tahapan tepat pada waktunya, dihitung dari saat ini.
  Future<void> checkTimeline(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 799));
    expectPlain();
    await wait(tester, 2); // 0,801 + 0,4 dtk pudar
    expectStage(loading);
    await tester.pump(const Duration(milliseconds: 3700)); // 4,901
    expectStage(loading);
    await wait(tester, 100); // 5,001
    expectStage(slow);
    await tester.pump(const Duration(milliseconds: 9500)); // 14,901
    expectStage(slow);
    await wait(tester, 100); // 15,001
    expectStage(stuck);
    await release(tester);
  }

  testWidgets('tahapan pada waktunya tanpa penutup', (tester) async {
    await pump(tester);
    expectPlain();
    await checkTimeline(tester);
  });

  testWidgets('dengan splash, waktu baru berjalan sesudah penutup hilang', (tester) async {
    final cover = ValueNotifier(true);
    addTearDown(cover.dispose);
    await pump(tester, cover: cover);
    await tester.pump(const Duration(seconds: 20));
    expectPlain();
    cover.value = false;
    await checkTimeline(tester);
  });

  for (var stage = 0; stage <= 3; stage++) {
    testWidgets('data datang di tahap $stage: semuanya hilang', (tester) async {
      await pump(tester);
      await toStage(tester, stage);
      fake.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('isi'), findsOneWidget);
      expect(bars, findsNothing);
      expect(card, findsNothing);
      expect(find.byType(SkeletonList), findsNothing);
      // Muat ulang dengan data di layar tidak menampilkan apa-apa.
      fake.gate = Completer<void>();
      unawaited(ledger.load());
      await wait(tester, 20000);
      expect(find.text('isi'), findsOneWidget);
      expect(bars, findsNothing);
      fake.gate!.complete();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('gagal memuat tetap ke halaman galat', (tester) async {
    await pump(tester);
    await toStage(tester, 2);
    fake.readError = Exception('putus');
    fake.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Data belum termuat'), findsOneWidget);
    expect(bars, findsNothing);
    expect(card, findsNothing);
  });

  testWidgets('Coba lagi memuat ulang dan mengulang tahapan', (tester) async {
    await pump(tester);
    final first = fake.gate!;
    await toStage(tester, 3);
    fake.gate = Completer<void>();
    await tester.tap(find.text('Coba lagi'));
    await wait(tester, 0);
    expectStage(loading);
    await wait(tester, 4600); // 5 dtk sejak diketuk
    expectStage(slow);
    await wait(tester, 10000);
    expectStage(stuck);
    fake.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('isi'), findsOneWidget);
    // Permintaan lama yang baru selesai sekarang diabaikan.
    first.complete();
    await tester.pumpAndSettle();
    expect(find.text('isi'), findsOneWidget);
  });

  testWidgets('pembaca layar: satu label, sebagai live region', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(find.bySemanticsLabel('Memuat data'), findsOneWidget);
    await toStage(tester, 1);
    expect(find.bySemanticsLabel('Memuat data'), findsNothing);
    expect(find.bySemanticsLabel('Sedang memuat'), findsNothing);
    expect(find.bySemanticsLabel(loading), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel(loading)), isSemantics(isLiveRegion: true));
    await release(tester);
    handle.dispose();
  });

  testWidgets('Ringkasan: hanya satu garis selagi sinkron', (tester) async {
    final gate = Completer<void>();
    await pump(tester, home: DashboardScreen(onSeeAll: () {}), syncGate: gate);
    unawaited(sync.sync(interactive: true));
    await tester.pump();
    expect(sync.busy, isTrue);
    expect(bars, findsOneWidget);
    fake.gate!.complete();
    await wait(tester, 100);
    // Data sudah ada, sinkron masih jalan: garis sinkron di AppBar.
    expect(sync.busy, isTrue);
    expect(find.descendant(of: find.byType(AppBar), matching: bars), findsOneWidget);
    expect(bars, findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('tidak ada timer tersisa sesudah layar dibuang', (tester) async {
    for (var stage = 0; stage <= 3; stage++) {
      await pump(tester);
      await toStage(tester, stage);
      // Kerangka test gagal sendiri bila masih ada timer tertunda.
      await tester.pumpWidget(const SizedBox());
      // Sisa timer sesudah ini berarti milik layarnya.
      await release(tester);
    }
    final cover = ValueNotifier(true);
    addTearDown(cover.dispose);
    await pump(tester, cover: cover);
    await tester.pumpWidget(const SizedBox());
    cover.value = false;
    await release(tester);
  });

  for (final (name, theme) in [('gelap', AppTheme.dark()), ('terang', AppTheme.light())]) {
    for (final height in [640.0, 820.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('tidak meluap: $name, 360x${height.toInt()}, huruf $scale', (tester) async {
          await pump(tester,
              home: const AppShell(),
              theme: theme,
              size: Size(360, height),
              textScale: scale);
          await toStage(tester, 3);
          expect(tester.takeException(), isNull);
          expect(find.text(stuck), findsOneWidget);
          final box = tester.getRect(card);
          final fab = tester.getRect(find.byType(FloatingActionButton));
          final dock = tester.getRect(find.byType(FloatingDock));
          if (scale <= 1.3) {
            expect(box.bottom, lessThan(fab.top));
            expect(box.bottom, lessThan(dock.top));
          }
          await tester.ensureVisible(find.text('Coba lagi'));
          await tester.pump();
          expect(tester.getSize(find.byType(FilledButton)).height, greaterThanOrEqualTo(48));
          expect(find.text('Coba lagi').hitTestable(), findsOneWidget);
          fake.gate!.complete();
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }
}
