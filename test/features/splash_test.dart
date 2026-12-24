import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:expense_tracker/auth/login_screen.dart';
import 'package:expense_tracker/background/notices.dart';
import 'package:expense_tracker/core/empty_state.dart';
import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/motion.dart';
import 'package:expense_tracker/core/splash/splash_painter.dart';
import 'package:expense_tracker/core/splash/splash_physics.dart';
import 'package:expense_tracker/core/splash/splash_target.dart';
import 'package:expense_tracker/core/tally_logo.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/budget.dart';
import 'package:expense_tracker/features/budget/budget_alerts.dart';
import 'package:expense_tracker/features/dashboard/daily_bars.dart';
import 'package:expense_tracker/features/trends/trend_bars.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_background.dart';
import '../support/fake_ledger.dart';
import '../support/splash_harness.dart';

const _res = 'android/app/src/main/res';

void main() {
  late int haptics;

  setUpAll(() async => initializeDateFormatting('id_ID'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    haptics = 0;
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics++;
        return null;
      },
    );
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  /// Milidetik sampai splash hilang (paling lama [limit]).
  Future<int> untilGone(WidgetTester tester, {int limit = 5000}) async {
    var ms = 0;
    while (splashFinder.evaluate().isNotEmpty && ms < limit) {
      await tester.pump(const Duration(milliseconds: 16));
      ms += 16;
    }
    return ms;
  }

  Finder realLogo() =>
      find.descendant(of: find.byType(SplashTarget), matching: find.byType(TallyLogo));

  group('native', () {
    test('vektor splash sama dengan garis tegak TallyMarkPainter', () {
      final xml = File('$_res/drawable/splash_strings.xml').readAsStringSync();
      expect(xml, contains('android:width="288dp"'));
      expect(xml, contains('android:viewportWidth="288"'));
      final lines = [
        for (final m in RegExp(r'pathData="M(\d+),(\d+)L(\d+),(\d+)"').allMatches(xml))
          (
            Offset(double.parse(m[1]!), double.parse(m[2]!)),
            Offset(double.parse(m[3]!), double.parse(m[4]!)),
          ),
      ];
      Offset at(Offset u) => const Offset(144, 144) + (u - const Offset(50, 50)) * SplashPhysics.unit;
      expect(lines, [for (final (a, b) in TallyMarkPainter.strokes.take(4)) (at(a), at(b))]);
      expect('android:strokeWidth="15"'.allMatches(xml), hasLength(4));
      expect('android:strokeColor="#2C2F36"'.allMatches(xml), hasLength(4));
      expect(splashDim, const Color(0xFF2C2F36));
    });

    test('sebelum dan sesudah Android 12 memakai vektor dan warna yang sama', () {
      for (final folder in ['drawable', 'drawable-v21']) {
        final xml = File('$_res/$folder/launch_background.xml').readAsStringSync();
        expect(xml, contains('@drawable/splash_strings'));
        expect(xml, contains('android:width="288dp"'));
        expect(xml, contains('android:gravity="center"'));
      }
      for (final folder in ['values-v31', 'values-night-v31']) {
        final xml = File('$_res/$folder/styles.xml').readAsStringSync();
        expect(xml, contains('windowSplashScreenBackground">@color/launch_background'));
        expect(xml, contains('windowSplashScreenAnimatedIcon">@drawable/splash_strings'));
      }
      expect(File('$_res/values/colors.xml').readAsStringSync(), contains('#101114'));
      expect(splashBackground, const Color(0xFF101114));
    });

    test('main: di atas gerbang saja', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('child: const SplashOverlay(child: _Gate())'));
      expect('SplashOverlay('.allMatches(main), hasLength(1));
    });
  });

  testWidgets('frame pertama: empat senar redup di tengah', (tester) async {
    await pumpSplash(tester, const AppShell(), theme: AppTheme.light());
    final dim = paints..rect(color: splashBackground);
    for (var i = 0; i < 4; i++) {
      dim.path(color: splashDim, strokeWidth: 15);
    }
    expect(splashFinder, dim);
    final physics = sceneOf(tester).physics;
    expect(physics.strings[0].a, const Offset(138, 360));
    expect(physics.strings[3].b, const Offset(222, 460));
    await tester.pumpAndSettle();
  });

  testWidgets('tanpa sentuhan: hilang dalam 2,2 detik, tanpa getar, tanpa ticker tersisa', (
    tester,
  ) async {
    await pumpSplash(tester, const AppShell());
    final ms = await untilGone(tester);
    expect(ms, inInclusiveRange(1850, 2200));
    expect(haptics, 0);
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('jari menempel menahan; keluar 0,7 detik sesudah diangkat', (tester) async {
    await pumpSplash(tester, const AppShell());
    final finger = await tester.startGesture(const Offset(40, 100));
    await run(tester, 6000);
    expect(splashFinder, findsOneWidget);
    expect(sceneOf(tester).exiting, isFalse);
    await finger.up();
    await run(tester, 650);
    expect(sceneOf(tester).exiting, isFalse);
    expect(await untilGone(tester), lessThan(700));
    await tester.pumpAndSettle();
  });

  testWidgets('gesekan cepat memetik keempat senar, satu getar tiap petikan', (tester) async {
    await pumpSplash(tester, const AppShell());
    await run(tester, 100);
    // Di atas ujung garis miring: hanya keempat garis tegak yang terlewati.
    final finger = await tester.startGesture(const Offset(60, 370));
    await finger.moveTo(const Offset(300, 370));
    final strings = sceneOf(tester).physics.strings;
    expect([for (final s in strings.take(4)) s.amplitude.abs()], everyElement(28));
    expect(strings[4].amplitude, 0);
    expect(haptics, 4);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('tarikan pelan menekuk senar, lalu lepas saat lewat 28 dp', (tester) async {
    await pumpSplash(tester, const AppShell());
    await run(tester, 100);
    final finger = await tester.startGesture(const Offset(120, 410));
    await finger.moveTo(const Offset(150, 410));
    final s = sceneOf(tester).physics.strings[0];
    expect(s.holder, isNotNull);
    expect(s.offset(s.grabAt, 0).abs(), closeTo(12, 0.1));
    expect(haptics, 0);
    expect((s.offset(0, 0), s.offset(1, 0)), (0, 0));
    await finger.moveTo(const Offset(168, 410));
    expect((s.holder, s.amplitude.abs()), (null, 28));
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('dua jari sekaligus; ketukan mengirim riak; garis miring bisa dimainkan', (
    tester,
  ) async {
    await pumpSplash(tester, const AppShell());
    await run(tester, 1100);
    final first = await tester.startGesture(const Offset(60, 385), pointer: 1);
    final second = await tester.startGesture(const Offset(100, 700), pointer: 2);
    expect(sceneOf(tester).physics.fingers, hasLength(2));
    final rings = sceneOf(tester).physics.rings.length;
    await second.up();
    expect(sceneOf(tester).physics.rings.length, rings + 1);
    // Garis miring dari (114,442) ke (246,378): gesekan turun memotong ujung kanannya.
    await first.moveTo(const Offset(235, 355));
    await first.moveTo(const Offset(235, 470));
    expect(sceneOf(tester).physics.strings[4].amplitude.abs(), 28);
    await first.up();
    await tester.pumpAndSettle();
  });

  testWidgets('selagi keluar, sentuhan tidak menghentikan dan tidak sampai ke aplikasi', (
    tester,
  ) async {
    await pumpSplash(tester, const AppShell());
    await run(tester, 1600);
    expect(sceneOf(tester).exiting, isTrue);
    await tester.tapAt(tester.getCenter(find.text('Ringkasan', skipOffstage: false).first));
    final settings = find.byIcon(Icons.settings_outlined);
    await tester.tapAt(tester.getCenter(settings));
    expect(await untilGone(tester), lessThan(500));
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack).first).index, 0);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack).first).index, 3);
  });

  for (final size in const [Size(360, 640), Size(360, 820), Size(412, 915), Size(820, 360)]) {
    for (final (name, screen) in [('Ringkasan', const AppShell()), ('masuk', const LoginScreen())]) {
      testWidgets('$size: kotak mendarat tepat di logo layar $name', (tester) async {
        await pumpSplash(tester, screen, size: size);
        await run(tester, 100);
        final scene = sceneOf(tester);
        double opacity() => tester
            .widget<Opacity>(find.ancestor(of: realLogo(), matching: find.byType(Opacity)).first)
            .opacity;
        expect(opacity(), 0);
        while (!scene.done) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(splashFinder, findsOneWidget);
        expect(scene.tile, tester.getRect(realLogo()));
        await tester.pump(const Duration(milliseconds: 16));
        expect(splashFinder, findsNothing);
        expect(opacity(), 1);
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets('logo masuk yang dituju tampil utuh, tidak digambar ulang', (tester) async {
    await pumpSplash(tester, const LoginScreen());
    await untilGone(tester);
    expect(tester.widget<TallyLogo>(realLogo()).progress, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('angka masih menghitung naik sesudah penutup hilang', (tester) async {
    await pumpSplash(tester, const AppShell());
    double shown() {
      final text = tester.widget<Text>(
        find.descendant(of: find.byType(CountUp).first, matching: find.byType(Text)),
      );
      return double.parse(text.data!.replaceAll(RegExp(r'[^0-9]'), ''));
    }

    await run(tester, 1500);
    expect(shown(), 0);
    await untilGone(tester);
    final start = shown();
    await run(tester, 120);
    final middle = shown();
    await tester.pumpAndSettle();
    final end = shown();
    expect(end, greaterThan(0));
    expect(start, lessThan(end * 0.2));
    expect(middle, allOf(greaterThan(start), lessThan(end)));
  });

  testWidgets('animasi masuk lain menunggu di nol, lalu jalan sesudah terbuka', (tester) async {
    // Riwayat beberapa bulan agar kartu Tren muncul.
    await pumpSplash(
      tester,
      const AppShell(),
      // Cukup tinggi agar kartu di bawah daftar ikut dibangun.
      size: const Size(360, 2400),
      data: FakeLedger(
        limits: {'food': 40000},
        items: [
          ...sampleTransactions(),
          for (var m = 7; m <= 10; m++) txn('r$m', 90000, DateTime(2026, m, 10, 12)),
        ],
      ),
    );
    List<double> ends() => [
      for (final w in tester.widgetList<TweenAnimationBuilder<double>>(
        find.byType(TweenAnimationBuilder<double>, skipOffstage: false),
      ))
        w.tween.end!,
    ];
    double grow(Type chart) {
      final paint = find.descendant(
        of: find.byType(chart, skipOffstage: false).first,
        matching: find.byType(CustomPaint, skipOffstage: false),
        skipOffstage: false,
      );
      // ignore: avoid_dynamic_calls
      return (tester.widget<CustomPaint>(paint.first).painter as dynamic).grow.value as double;
    }

    double entrance() => tester
        .widget<FadeTransition>(
          find
              .descendant(
                of: find.byType(Entrance, skipOffstage: false).first,
                matching: find.byType(FadeTransition, skipOffstage: false),
                skipOffstage: false,
              )
              .first,
        )
        .opacity
        .value;

    await run(tester, 1500);
    expect(ends(), isNotEmpty);
    expect(ends(), everyElement(0));
    expect((entrance(), grow(DailyBars), grow(TrendBars)), (0, 0, 0));
    await untilGone(tester);
    await run(tester, 200);
    expect(ends(), contains(greaterThan(0)));
    expect(entrance(), greaterThan(0));
    expect(grow(DailyBars), allOf(greaterThan(0), lessThan(1)));
    expect(grow(TrendBars), allOf(greaterThan(0), lessThan(1)));
    await tester.pumpAndSettle();
  });

  testWidgets('layar kosong dan kartu contoh layar masuk juga menunggu', (tester) async {
    await pumpSplash(
      tester,
      const Column(
        children: [
          Expanded(child: LoginScreen()),
          Material(child: EmptyState(icon: Icons.inbox, title: 'Kosong', message: 'Belum ada.')),
        ],
      ),
      size: const Size(412, 1400),
    );
    List<double> ends() => [
      for (final w in tester.widgetList<TweenAnimationBuilder<double>>(
        find.byType(TweenAnimationBuilder<double>),
      ))
        w.tween.end!,
    ];
    double drawn() => tester
        .widget<TallyLogo>(
          find.descendant(of: find.byType(EmptyState), matching: find.byType(TallyLogo)),
        )
        .progress;

    await run(tester, 1500);
    expect(ends(), [0, 0]);
    expect(drawn(), 0);
    await untilGone(tester);
    await run(tester, 200);
    expect(ends(), [1, 1]);
    expect(drawn(), greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('pemberitahuan anggaran menunggu penutup hilang, baru dicatat', (tester) async {
    SharedPreferences.setMockInitialValues({
      'budget_baseline_u1': jsonEncode({
        'month': budgetMonthKey(DateTime(fakeNow.year, fakeNow.month)),
        'spent': <String, int>{},
      }),
    });
    await pumpSplash(
      tester,
      const BudgetAlerts(userId: 'u1', child: AppShell()),
      data: FakeLedger(limits: {'food': 1000}),
    );
    final finger = await tester.startGesture(const Offset(40, 100));
    await run(tester, 6000);
    final prefs = await SharedPreferences.getInstance();
    expect(find.byType(SnackBar), findsNothing);
    expect(prefs.getStringList('budget_alerts_u1'), isNull);
    await finger.up();
    await untilGone(tester);
    await run(tester, 500);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(prefs.getStringList('budget_alerts_u1'), isNotEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('frame panjang menjeda, tidak melompati satu fase pun', (tester) async {
    for (final before in [64, 700]) {
      await tester.pumpWidget(const SizedBox());
      await pumpSplash(tester, const AppShell());
      await run(tester, before);
      final scene = sceneOf(tester);
      final lighting = <int>{}, sweeping = <bool>{}, word = <bool>{}, leaving = <bool>{};
      var previous = scene.clock;
      var gapped = false;
      while (splashFinder.evaluate().isNotEmpty) {
        // Satu frame 700 ms tepat sesudah [before].
        await tester.pump(Duration(milliseconds: gapped ? 16 : 700));
        gapped = true;
        expect(scene.clock - previous, lessThanOrEqualTo(0.0401));
        previous = scene.clock;
        for (var i = 0; i < 4; i++) {
          // Terlihat dari awal: belum sampai ujung bawah.
          if (scene.lit(i) > 0 && scene.lit(i) < 0.7) lighting.add(i);
        }
        if (scene.slash > 0 && scene.slash < 1) sweeping.add(true);
        if (scene.clock > 0.8 && scene.clock < 1.2) word.add(true);
        if (scene.exit > 0 && scene.exit < 1) leaving.add(true);
      }
      // Gap di awal datang sesudah senar pertama mulai menyala.
      expect(lighting, containsAll(before == 64 ? [1, 2, 3] : <int>[]));
      for (final phase in [sweeping, word, leaving]) {
        expect(phase, isNotEmpty, reason: 'gap sesudah $before ms');
      }
      await tester.pumpAndSettle();
    }
  });

  testWidgets('10 fps tanpa sentuhan: hilang sekitar 5 detik', (tester) async {
    await pumpSplash(tester, const AppShell());
    // Dua frame pemanasan sebelum jam berjalan.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    var ms = 0;
    while (splashFinder.evaluate().isNotEmpty && ms < 10000) {
      await tester.pump(const Duration(milliseconds: 100));
      ms += 100;
    }
    expect(ms, inInclusiveRange(3500, 5200));
    await tester.pumpAndSettle();
  });

  testWidgets('HP sangat lambat: tanpa sentuhan keluar sesudah 3,5 detik nyata', (tester) async {
    for (final touched in [false, true]) {
      await tester.pumpWidget(const SizedBox());
      await pumpSplash(tester, const AppShell());
      await tester.pump();
      await tester.pump();
      if (touched) await tester.tapAt(const Offset(40, 100));
      final scene = sceneOf(tester);
      for (var ms = 0; ms <= 3600; ms += 400) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(scene.exiting, !touched);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('tidak diputar ulang oleh rebuild, keluar akun, atau ganti layar', (tester) async {
    await pumpSplash(tester, const AppShell());
    await tester.pumpAndSettle();
    expect(splashFinder, findsNothing);
    await pumpSplash(tester, const LoginScreen(), theme: AppTheme.light());
    expect(splashFinder, findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('dibuka dari notifikasi ke tab lain: memudar di tengah, tabnya terbuka', (
    tester,
  ) async {
    await pumpSplash(
      tester,
      const AppShell(),
      notifier: FakeNotifier()..launch = NoticeTarget.review,
    );
    await run(tester, 1600);
    expect(sceneOf(tester).target, isNull);
    await untilGone(tester);
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack).first).index, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tombol Kembali selama splash tidak merusak apa pun', (tester) async {
    await pumpSplash(tester, const AppShell());
    await run(tester, 300);
    await tester.binding.handlePopRoute();
    expect(await untilGone(tester), lessThan(2000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('galat saat menggambar: splash dibuang, aplikasi tetap bisa dipakai', (tester) async {
    await pumpSplash(tester, const AppShell());
    await run(tester, 100);
    // Warna jejak di luar daftar membuat painter melempar.
    final physics = sceneOf(tester).physics;
    physics.trail.add(SplashTrail(const Offset(180, 410), physics.time, 9));
    await run(tester, 100);
    expect(splashFinder, findsNothing);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('splash tidak dibacakan; aplikasi di bawahnya terjangkau', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSplash(tester, const AppShell());
    await run(tester, 200);
    expect(find.bySemanticsLabel(RegExp('^Tally\$')), findsWidgets);
    expect(find.ancestor(of: splashFinder, matching: find.byType(ExcludeSemantics)), findsWidgets);
    await tester.pumpAndSettle();
    handle.dispose();
  });

  test('fisika: dt dibatasi, petikan mereda, riak dibuang', () {
    final physics = SplashPhysics()..resize(const Size(360, 820));
    physics.pluck(0, 7);
    physics.ring(Offset.zero, sway: false);
    physics.step(10);
    expect(physics.time, SplashPhysics.maxDt);
    final s = physics.strings[0];
    var peak = 0.0;
    for (var i = 0; i < 100; i++) {
      peak = math.max(peak, s.offset(0.5, i / 1000).abs());
    }
    expect(peak, inInclusiveRange(5, 7));
    expect(s.envelope(0.7), lessThan(0.4));
    for (var i = 0; i < 40; i++) {
      physics.step(0.05);
    }
    expect(physics.rings, isEmpty);
  });
}
