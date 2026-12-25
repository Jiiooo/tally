import 'dart:async';
import 'dart:convert';

import 'package:expense_tracker/background/background_controller.dart';
import 'package:expense_tracker/background/background_state.dart';
import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/core/update/update_controller.dart';
import 'package:expense_tracker/core/update/update_info.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/dashboard/update_card.dart';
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

const _title = 'Tally 1.10.0 sudah ada';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    // Ukuran nyata untuk sapuan tata letak.
    for (final (family, file) in [
      ('Bricolage Grotesque', 'BricolageGrotesque'),
      ('Plus Jakarta Sans', 'PlusJakartaSans'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
  });

  late FakeLedger ledger;
  late UpdateController update;
  late BackgroundController background;
  var requests = 0;
  var fail = false;
  var openable = true;
  var build = 21;
  final opened = <String>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ledger = FakeLedger();
    requests = 0;
    fail = false;
    openable = true;
    build = 21;
    opened.clear();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    Widget home = const AppShell(),
    Size size = const Size(360, 820),
    double textScale = 1,
    double navBar = 0,
    ThemeData? theme,
    bool warning = false,
    bool offer = false,
    String? page = '${updateSite}unduh.html',
    List<String> notes = const ['Panduan untuk pengguna baru', 'Perbaikan kecil'],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: 24, bottom: navBar);
    tester.view.viewPadding = FakeViewPadding(top: 24, bottom: navBar);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = FakeRepo()..synced = fakeNow;
    update = UpdateController(
      fetch: () async {
        requests++;
        if (fail) throw const FormatException();
        return utf8.encode(jsonEncode(
            {'build': build, 'versi': '1.10.0', 'catatan': notes, 'halaman': ?page}));
      },
      version: () async => (build: 20, name: '1.9.1'),
      openWeb: (url) async {
        opened.add(url);
        return openable;
      },
    );
    background =
        BackgroundController(userId: 'u1', notifier: FakeNotifier(), scheduler: FakeScheduler());
    await background.load();
    background.offer = offer;
    if (warning) background.stuck = SyncStuck.killed;
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LedgerController(ledger, now: () => fakeNow)),
        ChangeNotifierProvider(
          create: (_) => SyncController(
            repository: repo,
            userEmail: 'saya@example.com',
            service: SyncService(
                repository: repo, connect: ({bool interactive = true}) async => FakeGmail([])),
          ),
        ),
        ChangeNotifierProvider.value(value: background),
        // Seperti di main.dart: baca yang tersimpan, tanpa jaringan.
        ChangeNotifierProvider.value(value: update..load()),
      ],
      child: MaterialApp(theme: theme ?? AppTheme.light(), home: home),
    ));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('tidak ada permintaan sebelum muat data pertama selesai', (tester) async {
    final gate = ledger.gate = Completer<void>();
    await pump(tester);
    expect(requests, 0);
    gate.complete();
    await settle(tester);
    expect(requests, 1);
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('muat pertama gagal: tidak meminta', (tester) async {
    ledger.readError = Exception('putus');
    await pump(tester);
    expect(requests, 0);
  });

  testWidgets('gagal memeriksa: tidak ada apa-apa di Ringkasan', (tester) async {
    fail = true;
    await pump(tester);
    expect(requests, 1);
    expect(find.byType(UpdateBody), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('kartu: catatan, buka halaman, Nanti saja', (tester) async {
    await pump(tester);
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Perbaikan kecil'), findsOneWidget);
    await tap(tester, find.text('Cara memperbarui'));
    expect(opened, ['${updateSite}unduh.html']);
    await tap(tester, find.text('Nanti saja'));
    expect(find.text(_title), findsNothing);
  });

  testWidgets('halaman tidak bisa dibuka: diberi tahu', (tester) async {
    openable = false;
    await pump(tester);
    await tap(tester, find.text('Cara memperbarui'));
    expect(find.text('Halamannya tidak bisa dibuka.'), findsOneWidget);
  });

  testWidgets('tanpa halaman: tanpa tombol buka', (tester) async {
    await pump(tester, page: null);
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Cara memperbarui'), findsNothing);
    expect(find.text('Nanti saja'), findsOneWidget);
  });

  testWidgets('prioritas: peringatan, lalu versi baru, lalu tawaran', (tester) async {
    await pump(tester, warning: true);
    expect(find.text('Sinkron otomatis berhenti'), findsOneWidget);
    expect(find.text(_title), findsNothing);
  });

  testWidgets('versi baru menggeser tawaran, yang kembali sesudah ditunda', (tester) async {
    await pump(tester, offer: true);
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Sinkron otomatis?'), findsNothing);
    await tap(tester, find.text('Nanti saja'));
    expect(find.text('Sinkron otomatis?'), findsOneWidget);
  });

  testWidgets('kartu juga tampil di Ringkasan yang kosong', (tester) async {
    ledger = FakeLedger(items: []);
    await pump(tester);
    expect(find.text(_title), findsOneWidget);
  });

  group('Tentang Tally', () {
    testWidgets('versi, privasi, dan panel paling bawah', (tester) async {
      await pump(tester, home: const SettingsScreen());
      await tester.scrollUntilVisible(find.text('Kebijakan privasi'), 300);
      expect(find.text('Versi 1.9.1'), findsOneWidget);
      await tap(tester, find.text('Kebijakan privasi'));
      expect(opened, [privacyUrl]);
      expect(requests, 0);
    });

    for (final (name, newBuild, broken, expected) in [
      ('ada versi baru', 21, false, _title),
      ('sudah terbaru', 20, false, 'Sudah versi terbaru'),
      ('gagal', 21, true, 'Belum bisa memeriksa. Periksa internetmu.'),
    ]) {
      testWidgets('periksa: $name', (tester) async {
        build = newBuild;
        fail = broken;
        await pump(tester, home: const SettingsScreen());
        await tester.scrollUntilVisible(find.text('Periksa versi baru'), 300);
        await tap(tester, find.text('Periksa versi baru'));
        expect(find.text(expected), findsOneWidget);
        // Di sini tidak ada yang perlu ditunda.
        expect(find.text('Nanti saja'), findsNothing);
      });
    }
  });

  group('tata letak', () {
    final long = List.filled(3, 'Catatan panjang sekali ' * 5);
    for (final height in [640.0, 820.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final dark in [false, true]) {
          for (final nav in [0.0, 48.0]) {
            testWidgets('360x$height huruf $scale gelap $dark bilah $nav', (tester) async {
              final theme = dark ? AppTheme.dark() : AppTheme.light();
              final size = Size(360, height);
              await pump(tester,
                  size: size, textScale: scale, navBar: nav, theme: theme, notes: long);
              expect(find.byType(DashboardScreen), findsOneWidget);
              await tester.scrollUntilVisible(find.text('Nanti saja'), 200,
                  scrollable: find.byType(Scrollable).first);
              expect(tester.takeException(), isNull);

              await pump(tester,
                  home: const SettingsScreen(),
                  size: size,
                  textScale: scale,
                  navBar: nav,
                  theme: theme,
                  notes: long);
              final list = find.byType(Scrollable).first;
              await tester.scrollUntilVisible(find.text('Periksa versi baru'), 300,
                  scrollable: list);
              await tap(tester, find.text('Periksa versi baru'));
              await tester.drag(list, const Offset(0, -3000));
              await settle(tester);
              // Ujung daftar tidak tersembunyi di balik bilah navigasi.
              expect(tester.getBottomLeft(find.text('Kebijakan privasi')).dy,
                  lessThanOrEqualTo(height - nav));
              expect(tester.takeException(), isNull);
            });
          }
        }
      }
    }
  });
}
