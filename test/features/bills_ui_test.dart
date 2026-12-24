import 'package:expense_tracker/background/background_controller.dart';
import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/bills.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/bills/bill_section.dart';
import 'package:expense_tracker/features/bills/bill_sheet.dart';
import 'package:expense_tracker/features/bills/bills_screen.dart';
import 'package:expense_tracker/features/budget/budget_section.dart';
import 'package:expense_tracker/features/dashboard/daily_bars.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_background.dart';
import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

/// Semua data fiktif. "Sekarang" = 15 Des 2026.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    for (final (family, file) in [
      ('Bricolage Grotesque', 'BricolageGrotesque'),
      ('Plus Jakarta Sans', 'PlusJakartaSans'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
  });

  late LedgerController ledger;
  late FakeLedger fake;

  List<Txn> history() => [
    ...sampleTransactions(),
    txn('9', 90000, DateTime(2026, 11, 1)),
    for (var m = 9; m <= 11; m++)
      txn('p$m', 272000.0 + m * 1000, DateTime(2026, m, 20), merchant: 'PLN POSTPAID'),
  ];

  Bill manual(String name, int day, {double amount = 1854000, DateTime? paid}) => Bill(
    id: name,
    name: name,
    amount: amount,
    dueDay: day,
    lastPaidOn: paid,
    createdOn: billDay(DateTime(2026, 12, 1)),
  );

  /// Lewat, hari ini, menunggu, dan sudah dibayar.
  List<Bill> bills() => [
    manual('Sewa Kos Contoh Panjang Sekali', 13),
    manual('Air Contoh', 15),
    manual('Internet Contoh', 18),
    manual('Iuran Contoh', 14, paid: billDay(DateTime(2026, 12, 14))),
    manual('Kelima Contoh', 25),
  ];

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(360, 820),
    double textScale = 1,
    double statusBar = 32,
    double navBar = 0,
    List<Txn>? items,
    List<Bill> rows = const [],
    Map<String, double>? limits,
    Object? billError,
    BackgroundController? background,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: statusBar, bottom: navBar);
    tester.view.viewPadding = FakeViewPadding(top: statusBar, bottom: navBar);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = FakeRepo();
    fake = FakeLedger(items: items ?? history(), limits: limits)
      ..billRows.addAll(rows)
      ..billError = billError;
    ledger = LedgerController(fake, now: () => fakeNow);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ledger),
          if (background != null) ChangeNotifierProvider.value(value: background),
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
        child: MaterialApp(
          theme: theme ?? AppTheme.light(),
          locale: const Locale('id', 'ID'),
          supportedLocales: const [Locale('id', 'ID')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: home,
        ),
      ),
    );
    if (ledger.loaded == false) await ledger.load();
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
  }

  /// Bukan judulnya: Pengaturan di belakang tab punya judul yang sama.
  Finder heading() => find.byType(BillSection, skipOffstage: false);
  const tall = Size(400, 1600);

  testWidgets('tanpa tagihan dan saran: tidak ada apa-apa', (tester) async {
    await pump(tester, const AppShell(), size: tall, items: sampleTransactions());
    expect(heading(), findsNothing);
  });

  testWidgets('tabel belum ada: tidak ada di Ringkasan maupun Pengaturan', (tester) async {
    await pump(tester, const AppShell(), size: tall, billError: StateError('x'));
    expect(heading(), findsNothing);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Kelola tagihan rutin', skipOffstage: false), findsNothing);
  });

  testWidgets('empat baris berurutan dengan kata-kata, sebelum anggaran', (tester) async {
    await pump(tester, const AppShell(), size: tall, rows: bills(), limits: {'food': 200000});
    for (final text in [
      'Lewat 2 hari, belum tercatat',
      'Hari ini',
      '3 hari lagi',
      '10 hari lagi',
    ]) {
      expect(find.textContaining(text, findRichText: true), findsOneWidget, reason: text);
    }
    // Yang kelima (sudah dibayar) tidak muat.
    expect(find.textContaining('Iuran Contoh'), findsNothing);
    expect(find.text('Sekitar Rp\u00a07.416.000 lagi bulan ini'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(BillSection)).dy,
      lessThan(tester.getTopLeft(find.byType(BudgetPanel)).dy),
    );
    await tester.tap(find.text('Air Contoh'));
    await tester.pumpAndSettle();
    expect(find.byType(BillsScreen), findsOneWidget);
  });

  testWidgets('hanya di kartu Semua dan bulan berjalan', (tester) async {
    await pump(tester, const AppShell(), size: tall, rows: bills());
    await tester.tap(find.byKey(const ValueKey('tab-mandiri')));
    await tester.pumpAndSettle();
    expect(heading(), findsNothing);
    await tester.tap(find.byKey(const ValueKey('tab-semua')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Bulan sebelumnya'));
    await tester.pumpAndSettle();
    expect(heading(), findsNothing);
  });

  for (final (button, message) in [
    ('Ya, ingatkan', 'PLN POSTPAID akan diingatkan'),
    ('Bukan', 'PLN POSTPAID tidak disarankan lagi'),
  ]) {
    testWidgets('saran: $button, lalu Urungkan', (tester) async {
      await pump(tester, const AppShell(), size: tall);
      expect(find.text('PLN POSTPAID sepertinya tagihan bulanan'), findsOneWidget);
      expect(
        find.textContaining('Dibayar sekitar tanggal 20,'),
        findsOneWidget,
      );
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(find.textContaining('sepertinya tagihan'), findsNothing);
      expect(find.text(message), findsOneWidget);
      await tester.tap(find.text('Urungkan'));
      await tester.pumpAndSettle();
      expect(find.text('PLN POSTPAID sepertinya tagihan bulanan'), findsOneWidget);
      expect(fake.billRows, isEmpty);
    });
  }

  testWidgets('kelola: tambah tagihan dengan tiga isian', (tester) async {
    await pump(
      tester,
      Builder(builder: (c) => BillsScreen(ledger: c.read<LedgerController>())),
      items: sampleTransactions(),
    );
    expect(
      find.text('Belum ada tagihan. Tally menyarankannya sendiri sesudah tiga bulan dibayar.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Tambah tagihan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('bill-name')), 'Kos Contoh');
    await tester.enterText(find.byKey(const Key('bill-amount')), '800000');
    await tester.enterText(find.byKey(const Key('bill-day')), '32');
    await tester.pump();
    expect(find.text('Isi tanggal 1 sampai 31.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('bill-day')), '31');
    await tester.pump();
    expect(find.text('Di bulan yang lebih pendek, dipakai tanggal terakhir.'), findsOneWidget);
    await show(tester, find.text('Simpan'));
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.byType(BillSheet), findsNothing);
    expect(fake.billRows.single.dueDay, 31);
    expect(find.text('Kos Contoh'), findsOneWidget);
  });

  testWidgets('lembar: tandai, batalkan, hapus dengan Urungkan', (tester) async {
    await pump(
      tester,
      Builder(builder: (c) => BillsScreen(ledger: c.read<LedgerController>())),
      size: const Size(400, 900),
      rows: [manual('Air Contoh', 15)],
    );
    Future<void> open() async {
      await tester.tap(find.text('Air Contoh'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('Tidak menambah pengeluaran.'), findsOneWidget);
    await tester.tap(find.text('Tandai sudah dibayar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dibayar 15 Des'), findsOneWidget);
    await open();
    await tester.tap(find.text('Batalkan tanda dibayar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dibayar 15 Des'), findsNothing);
    await open();
    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();
    expect(fake.billRows, isEmpty);
    await tester.tap(find.text('Urungkan'));
    await tester.pumpAndSettle();
    expect(fake.billRows, hasLength(1));
  });

  testWidgets('lembar tagihan berpola: nominal dan tanggal tidak diisi', (tester) async {
    await pump(
      tester,
      Builder(builder: (c) => BillsScreen(ledger: c.read<LedgerController>())),
      rows: [
        Bill(id: 'p', name: 'PLN', pattern: 'pln postpaid', createdOn: billDay(fakeNow)),
      ],
    );
    await tester.tap(find.text('PLN'));
    await tester.pumpAndSettle();
    expect(find.text('Nominal dan tanggal mengikuti pembayaran terakhir.'), findsOneWidget);
    expect(find.byKey(const Key('bill-amount')), findsNothing);
    expect(find.byKey(const Key('bill-day')), findsNothing);
  });

  testWidgets('pengingat butuh sinkron: satu kalimat dan tombol ke sakelarnya', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final background = BackgroundController(
      userId: 'u1',
      notifier: FakeNotifier(),
      scheduler: FakeScheduler(),
    );
    await background.load();
    await pump(
      tester,
      Builder(
        builder: (c) => BillsScreen(ledger: c.read<LedgerController>(), background: background),
      ),
    );
    const line = 'Pengingat butuh sinkron otomatis dan notifikasinya menyala.';
    expect(find.text(line), findsOneWidget);
    await tester.tap(find.text('Buka pengaturan sinkron'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sinkron di latar belakang'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notifikasi'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(line), findsNothing);
  });

  group('tata letak', () {
    const budgets = {'food': 200000.0, 'shop': 300000.0};

    for (final (width, height, navBar) in [
      (360.0, 820.0, 0.0),
      (360.0, 820.0, 24.0),
      (360.0, 800.0, 24.0),
      (360.0, 800.0, 48.0),
      (393.0, 851.0, 24.0),
      (393.0, 851.0, 48.0),
      (412.0, 892.0, 24.0),
      (412.0, 915.0, 24.0),
      (412.0, 915.0, 48.0),
    ]) {
      for (final (name, rows) in [('tagihan', true), ('saran saja', false)]) {
        testWidgets('${width}x$height nav $navBar, $name: tombol tambah tidak menutupi', (
          tester,
        ) async {
          await pump(
            tester,
            const AppShell(),
            size: Size(width, height),
            navBar: navBar,
            rows: rows ? bills() : const [],
            limits: budgets,
          );
          expect(tester.takeException(), isNull);
          final fab = tester.getRect(find.byType(FloatingActionButton));
          final section = find.byType(BillSection);
          final inside = find.descendant(
            of: section,
            matching: find.byWidgetPredicate(
              (w) => w is RichText || w is ButtonStyleButton,
            ),
          );
          for (final element in [...inside.evaluate(), ...find.byType(DailyBars).evaluate()]) {
            final box = element.renderObject! as RenderBox;
            final rect = box.localToGlobal(Offset.zero) & box.size;
            expect(fab.overlaps(rect), isFalse,
                reason: '${element.widget} $rect, tombol tambah $fab');
          }
        });
      }
    }

    for (final scale in [1.0, 1.3, 2.0]) {
      for (final (name, theme) in [('terang', AppTheme.light), ('gelap', AppTheme.dark)]) {
        testWidgets('huruf $scale $name: tidak meluap', (tester) async {
          for (final rows in [bills(), <Bill>[]]) {
            await tester.pumpWidget(const SizedBox());
            await pump(tester, const AppShell(),
                size: const Size(360, 640), textScale: scale, rows: rows, theme: theme());
            await tester.scrollUntilVisible(heading(), 200,
                scrollable: find
                    .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
                    .first);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(const SizedBox());
          await pump(
            tester,
            Builder(builder: (c) => BillsScreen(ledger: c.read<LedgerController>())),
            size: const Size(360, 640),
            textScale: scale,
            rows: bills(),
            theme: theme(),
          );
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Air Contoh'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
