import 'package:expense_tracker/auth/auth_provider.dart';
import 'package:expense_tracker/background/background_controller.dart';
import 'package:expense_tracker/core/splash/splash_overlay.dart';
import 'package:expense_tracker/core/splash/splash_painter.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;
import 'fake_background.dart';
import 'fake_ledger.dart';

/// Layar masuk hanya membaca kabar dan status memuat.
class IdleAuth extends ChangeNotifier implements AuthProvider {
  @override
  String? get notice => null;
  @override
  bool get isLoading => false;
  @override
  Future<bool> checkAccount() async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final splashFinder = find.byKey(const Key('splash'));

SplashScene sceneOf(WidgetTester tester) =>
    (tester.widget<CustomPaint>(splashFinder).painter! as SplashPainter).scene;

/// Aplikasi dengan data palsu di bawah splash, seperti di `main.dart`.
/// Frame pertama sudah tampil; waktu splash belum berjalan.
Future<void> pumpSplash(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(360, 820),
  ThemeData? theme,
  FakeNotifier? notifier,
  Key? boundary,
  FakeLedger? data,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final background = BackgroundController(
    userId: 'u1',
    notifier: notifier ?? FakeNotifier(),
    scheduler: FakeScheduler(),
  );
  await background.load();
  final ledger = LedgerController(data ?? FakeLedger(), now: () => fakeNow);
  await ledger.load();
  final repo = FakeRepo();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(create: (_) => IdleAuth()),
        ChangeNotifierProvider.value(value: ledger),
        ChangeNotifierProvider.value(value: background),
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
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme ?? AppTheme.dark(),
          home: SplashOverlay(child: child),
        ),
      ),
    ),
  );
}

/// Majukan [ms] milidetik, frame demi frame seperti di HP.
Future<void> run(WidgetTester tester, int ms) async {
  for (var left = ms; left > 0; left -= 16) {
    await tester.pump(Duration(milliseconds: left < 16 ? left : 16));
  }
}
