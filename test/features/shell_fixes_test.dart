import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/category_style.dart';
import 'package:expense_tracker/core/floating_dock.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/core/theme_controller.dart';
import 'package:expense_tracker/core/thousands_formatter.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/budget/budget_screen.dart';
import 'package:expense_tracker/features/budget/budget_section.dart';
import 'package:expense_tracker/features/budget/budget_sheet.dart';
import 'package:expense_tracker/features/categories/category_edit_screen.dart';
import 'package:expense_tracker/features/categories/category_form.dart';
import 'package:expense_tracker/features/dashboard/card_stack.dart';
import 'package:expense_tracker/features/dashboard/daily_bars.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/manual/manual_form_sheet.dart';
import 'package:expense_tracker/features/review/review_screen.dart';
import 'package:expense_tracker/features/settings/delete_account_screen.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/features/settings/theme_section.dart';
import 'package:expense_tracker/features/transactions/swipe_category.dart';
import 'package:expense_tracker/features/transactions/transaction_detail_sheet.dart';
import 'package:expense_tracker/features/transactions/transactions_screen.dart';
import 'package:expense_tracker/quick_entry/quick_text_parser.dart';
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

/// Huruf 1.3 gaya Android 14+: teks kecil diperbesar penuh, ukuran besar hampir tidak.
class _NonlinearScaler extends TextScaler {
  const _NonlinearScaler();

  @override
  double scale(double fontSize) => fontSize <= 14
      ? fontSize * 1.3
      : fontSize >= 30
          ? fontSize
          : 18.2 + (fontSize - 14) * (30 - 18.2) / 16;

  @override
  double get textScaleFactor => 1.3;
}

/// Perbaikan hasil penelusuran di HP 360x820 dp.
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

  late LedgerController ledger;
  late FakeLedger fake;

  /// Desember berjalan dibanding November penuh: teks perbandingan dua baris.
  List<Txn> history() => [...sampleTransactions(), txn('9', 90000, DateTime(2026, 11, 1))];

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(360, 820),
    double textScale = 1,
    TextScaler? textScaler,
    double statusBar = 24,
    double navBar = 0,
    List<Txn>? items,
    Map<String, double>? limits,
    List<ParseFailure> failures = const [],
    ThemeController? themeController,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: statusBar, bottom: navBar);
    tester.view.viewPadding = FakeViewPadding(top: statusBar, bottom: navBar);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = FakeRepo();
    fake = FakeLedger(items: items ?? history(), limits: limits, failures: failures);
    ledger = LedgerController(fake, now: () => fakeNow);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: ledger),
        if (themeController != null) ChangeNotifierProvider.value(value: themeController),
        ChangeNotifierProvider(
          create: (_) => SyncController(
            repository: repo,
            userEmail: 'saya@example.com',
            service: SyncService(
                repository: repo, connect: ({bool interactive = true}) async => FakeGmail([])),
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale('id', 'ID'),
        supportedLocales: const [Locale('id', 'ID')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: home,
        builder: textScaler == null
            ? null
            : (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: textScaler), child: child!),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('tombol Kembali', () {
    /// Berapa kali aplikasi diminta keluar.
    List<MethodCall> watchExit(WidgetTester tester) {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        if (call.method == 'SystemNavigator.pop') calls.add(call);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      return calls;
    }

    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    int tab(WidgetTester tester) => tester.widget<IndexedStack>(find.byType(IndexedStack)).index!;

    testWidgets('menu filter, lalu tab, lalu keluar: satu langkah tiap kali', (tester) async {
      await pump(tester, const AppShell());
      final exits = watchExit(tester);
      await tester.tap(find.byIcon(Icons.receipt_long_outlined));
      await tester.pumpAndSettle();
      for (final chip in ['Desember 2026', 'Semua bank', 'Semua kategori']) {
        await tester.tap(find.text(chip));
        await tester.pumpAndSettle();
        expect(find.byType(MenuItemButton), findsWidgets);
        await back(tester);
        expect(find.byType(MenuItemButton), findsNothing, reason: chip);
        expect(tab(tester), 1);
        expect(exits, isEmpty);
      }
      await back(tester);
      expect(tab(tester), 0);
      expect(exits, isEmpty);
      await back(tester);
      expect(exits, hasLength(1));
    });

    testWidgets('dari Perlu dicek dan Pengaturan ke Ringkasan dulu', (tester) async {
      await pump(tester, const AppShell());
      final exits = watchExit(tester);
      for (final icon in [Icons.fact_check_outlined, Icons.settings_outlined]) {
        await tester.tap(find.byIcon(icon));
        await tester.pumpAndSettle();
        await back(tester);
        expect(tab(tester), 0);
      }
      expect(exits, isEmpty);
    });

    testWidgets('lembar di atas cangkang ditutup dulu, tab tetap', (tester) async {
      await pump(tester, const AppShell());
      final exits = watchExit(tester);
      await tester.tap(find.byIcon(Icons.receipt_long_outlined));
      await tester.pumpAndSettle();
      showManualForm(tester.element(find.byType(TransactionsScreen)), ledger);
      await tester.pumpAndSettle();
      await back(tester);
      expect(find.byType(ManualFormSheet), findsNothing);
      expect(tab(tester), 1);
      expect(exits, isEmpty);
    });

    testWidgets('di Ringkasan tanpa menu, Kembali tidak ditahan (predictive back)',
        (tester) async {
      await pump(tester, const AppShell());
      final route = ModalRoute.of(tester.element(find.byType(IndexedStack)))!;
      expect(route.popDisposition, isNot(RoutePopDisposition.doNotPop));
    });
  });

  group('bulan pembanding belum lengkap', () {
    testWidgets('kartu tidak memberi persentase', (tester) async {
      await pump(tester, const AppShell(), items: [
        ...sampleTransactions().where((t) => t.occurredAt.month == 12),
        txn('9', 90000, DateTime(2026, 11, 24)),
      ]);
      final text = find.text('Data November belum lengkap');
      expect(text, findsOneWidget);
      expect(tester.getSize(text).height, lessThan(20));
      expect(find.textContaining('%'), findsNothing);
    });
  });

  group('tombol tambah', () {
    Finder fabScale() => find.ancestor(
        of: find.byType(FloatingActionButton), matching: find.byType(AnimatedScale));

    for (final (name, icon) in [
      ('Ringkasan', Icons.space_dashboard_outlined),
      ('Transaksi', Icons.receipt_long_outlined),
    ]) {
      testWidgets('$name: tersembunyi selama papan ketik terbuka', (tester) async {
        await pump(tester, const AppShell());
        await tester.tap(find.byIcon(icon).first);
        await tester.pumpAndSettle();
        double scale() => tester.widget<AnimatedScale>(fabScale().last).scale;
        expect(scale(), 1);
        tester.view.viewInsets = const FakeViewPadding(bottom: 350);
        await tester.pumpAndSettle();
        expect(scale(), 0);
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(scale(), 1);
      });
    }

    testWidgets('360x820: grafik harian dan label tanggalnya di atas tombol', (tester) async {
      await pump(tester, const AppShell(), statusBar: 32);
      final chart = tester.getRect(find.byType(DailyBars));
      final fab = tester.getRect(find.byType(FloatingActionButton));
      expect(chart.bottom, lessThanOrEqualTo(fab.top - 8));
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('kartu muat di layar pendek (huruf $scale)', (tester) async {
        await pump(tester, const AppShell(), textScale: scale);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('layar tinggi tetap memakai ukuran lama', (tester) async {
      await pump(tester, const AppShell(), size: const Size(400, 900));
      // Grafik 128 + ringkasan dan label tanggal.
      expect(
          tester
              .getSize(find.descendant(
                  of: find.byType(DailyBars), matching: find.byType(CustomPaint)))
              .height,
          128);
    });
  });

  group('bilah navigasi HP', () {
    const budgets = {'food': 200000.0, 'shop': 300000.0};

    /// Nominal pertama: anggaran bila panelnya tampil, selain itu kategori.
    Finder firstAmount() {
      final row = find.byType(BudgetRow).evaluate().isNotEmpty
          ? find.byType(BudgetRow).first
          : find
              .ancestor(
                  of: find.byType(LinearProgressIndicator).first, matching: find.byType(Column))
              .first;
      return find
          .descendant(of: row, matching: find.textContaining('Rp', findRichText: true))
          .first;
    }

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
      for (final (name, limits, heading) in [
        ('tanpa anggaran', <String, double>{}, 'Kategori teratas'),
        ('dengan anggaran', budgets, 'Anggaran bulan ini'),
      ]) {
        testWidgets('${width}x$height nav $navBar, $name: tombol tambah tidak menutupi',
            (tester) async {
          await pump(tester, const AppShell(),
              size: Size(width, height), statusBar: 32, navBar: navBar, limits: limits);
          expect(tester.takeException(), isNull);
          final fab = tester.getRect(find.byType(FloatingActionButton));
          final rects = {
            'grafik': tester.getRect(find.byType(DailyBars)),
            'judul': tester.getRect(find.text(heading)),
            'nominal': tester.getRect(firstAmount()),
          };
          for (final MapEntry(:key, :value) in rects.entries) {
            expect(fab.overlaps(value), isFalse, reason: '$key $value, tombol tambah $fab');
          }
        });
      }
    }

    // Seluruh rentang ukuran rapat yang cukup tinggi, bukan hanya HP tertentu.
    for (var usable = 776.0; usable < 840; usable += 7) {
      for (final (name, limits, heading) in [
        ('tanpa anggaran', <String, double>{}, 'Kategori teratas'),
        ('dengan anggaran', budgets, 'Anggaran bulan ini'),
      ]) {
        testWidgets('tinggi pakai $usable, $name: tombol tambah tidak menutupi', (tester) async {
          await pump(tester, const AppShell(),
              size: Size(360, usable + 32 + 24), statusBar: 32, navBar: 24, limits: limits);
          expect(tester.takeException(), isNull);
          final fab = tester.getRect(find.byType(FloatingActionButton));
          for (final (key, finder) in [
            ('grafik', find.byType(DailyBars)),
            ('judul', find.text(heading)),
            ('nominal', firstAmount()),
          ]) {
            final rect = tester.getRect(finder);
            expect(fab.overlaps(rect), isFalse, reason: '$key $rect, tombol tambah $fab');
          }
        });
      }
    }

    for (final navBar in [0.0, 24.0, 48.0]) {
      testWidgets('nav $navBar: tombol tambah 16 dp di atas dok', (tester) async {
        await pump(tester, const AppShell(), statusBar: 32, navBar: navBar);
        for (final icon in [Icons.space_dashboard_outlined, Icons.receipt_long_outlined]) {
          await tester.tap(find.byIcon(icon).first);
          await tester.pumpAndSettle();
          expect(tester.getRect(find.byType(FloatingActionButton)).bottom,
              tester.getRect(find.byType(FloatingDock)).top - 16,
              reason: '$icon');
        }
      });
    }

    testWidgets('360x820 tanpa bilah navigasi: letak tidak berubah', (tester) async {
      await pump(tester, const AppShell(), statusBar: 32);
      // Diukur pada 86be8ee.
      for (final (finder, rect) in [
        (find.byType(DailyBars), const Rect.fromLTRB(16, 498, 344, 656)),
        (find.byType(CardStack), const Rect.fromLTRB(16, 208, 360, 392)),
        (find.text('Pengeluaran harian'), const Rect.fromLTRB(16, 464, 344, 494)),
        (find.byType(FloatingActionButton), const Rect.fromLTRB(288, 672, 344, 728)),
      ]) {
        expect(tester.getRect(finder), rect);
      }
      final heading = tester.getRect(find.text('Kategori teratas'));
      expect((heading.top, heading.bottom), (681, 711));
    });

    for (final (size, navBar, scale) in [
      (const Size(360, 780), 48.0, 1.0),
      (const Size(360, 640), 48.0, 1.0),
      (const Size(360, 800), 48.0, 1.3),
      (const Size(360, 800), 48.0, 2.0),
      (const Size(360, 640), 48.0, 2.0),
      (const Size(820, 360), 0.0, 1.0),
      (const Size(820, 360), 24.0, 1.0),
    ]) {
      testWidgets('$size nav $navBar huruf $scale: tidak meluap', (tester) async {
        for (final limits in [<String, double>{}, budgets]) {
          await tester.pumpWidget(const SizedBox());
          await pump(tester, const AppShell(),
              size: size, statusBar: 32, navBar: navBar, textScale: scale, limits: limits);
          expect(tester.takeException(), isNull);
        }
      });
    }
  });

  for (final size in [const Size(360, 820), const Size(412, 892)]) {
    testWidgets('kartu muat dengan huruf besar nonlinear ($size)', (tester) async {
      await pump(tester, const AppShell(),
          size: size, statusBar: 32, navBar: 24, textScaler: const _NonlinearScaler());
      expect(tester.takeException(), isNull);
    });
  }

  group('tombol anggaran di Ringkasan', () {
    /// Juga yang sudah dibangun tetapi masih di bawah layar.
    Finder button() => find.ancestor(
        of: find.byIcon(Icons.tune_rounded, skipOffstage: false),
        matching: find.bySubtype<TextButton>(skipOffstage: false));

    // Judul pertama di bawah grafik harian, di keempat tampilan.
    for (final (name, limits, heading, show) in [
      ('tanpa anggaran', <String, double>{}, 'Kategori teratas', null),
      ('dengan anggaran', {'food': 200000.0, 'shop': 300000.0}, 'Anggaran bulan ini', null),
      (
        'kartu satu bank',
        {'food': 200000.0},
        'Kategori teratas',
        find.byKey(const ValueKey('tab-mandiri'))
      ),
      ('bulan lalu', {'food': 200000.0}, 'Kategori teratas', find.byTooltip('Bulan sebelumnya')),
    ]) {
      testWidgets('$name: tombol tambah tidak menutupi apa pun', (tester) async {
        await pump(tester, const AppShell(), statusBar: 32, limits: limits);
        if (show != null) {
          await tester.tap(show);
          await tester.pumpAndSettle();
        }
        final fab = tester.getRect(find.byType(FloatingActionButton));
        // Baris pertama: anggaran bila panelnya tampil, selain itu kategori.
        final row = find.byType(BudgetRow).evaluate().isNotEmpty
            ? find.byType(BudgetRow).first
            : find
                .ancestor(
                    of: find.byType(LinearProgressIndicator).first, matching: find.byType(Column))
                .first;
        final amount =
            find.descendant(of: row, matching: find.textContaining('Rp', findRichText: true));
        final rects = {
          'grafik': tester.getRect(find.byType(DailyBars)),
          'judul': tester.getRect(find.text(heading)),
          if (button().evaluate().isNotEmpty) 'tombol': tester.getRect(button()),
          'nominal': tester.getRect(amount.first),
        };
        for (final MapEntry(:key, :value) in rects.entries) {
          expect(fab.overlaps(value), isFalse, reason: '$key $value, tombol tambah $fab');
        }
      });
    }

    for (final (name, limits) in [
      ('tanpa anggaran', <String, double>{}),
      ('dengan anggaran', {'food': 200000.0, 'shop': 300000.0}),
    ]) {
      testWidgets('$name: di ujung bagiannya, 48dp, membuka layar Anggaran', (tester) async {
        await pump(tester, const AppShell(), statusBar: 32, limits: limits);
        expect(button(), findsOneWidget);
        // Di bawah baris terakhir bagiannya, diukur sebelum digulir.
        final section = limits.isEmpty
            ? find.byType(LinearProgressIndicator, skipOffstage: false).last
            : find.byType(BudgetPanel, skipOffstage: false);
        expect(tester.getRect(button()).top,
            greaterThanOrEqualTo(tester.getRect(section).bottom));
        await tester.ensureVisible(button());
        await tester.pumpAndSettle();
        expect(find.text('Atur anggaran'), findsOneWidget);
        final size = tester.getSize(button());
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
        expect(tester.getCenter(button()).dx, 180);
        await tester.tap(button());
        await tester.pumpAndSettle();
        expect(find.byType(BudgetScreen), findsOneWidget);
      });

      testWidgets('$name: tidak ada untuk satu bank dan bulan lalu', (tester) async {
        await pump(tester, const AppShell(),
            size: const Size(360, 2400), limits: limits);
        expect(button(), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('tab-mandiri')));
        await tester.pumpAndSettle();
        expect(button(), findsNothing);
        await tester.tap(find.byKey(const ValueKey('tab-semua')));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Bulan sebelumnya'));
        await tester.pumpAndSettle();
        expect(button(), findsNothing);
      });

      testWidgets('$name: huruf 2.0 tidak meluap', (tester) async {
        await pump(tester, const AppShell(), textScale: 2, limits: limits);
        await tester.scrollUntilVisible(button(), 200,
            scrollable: find
                .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
                .first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('Input Manual: tanggal dan jam satu baris (huruf $scale)', (tester) async {
      // Tanggal terpanjang: "23 Des 2026".
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => ManualFormSheet(
                ledger: ledger,
                failure: ParseFailure(
                    id: 'f1',
                    gmailMessageId: 'g1',
                    sender: 'contoh@example.com',
                    subject: 'Contoh',
                    receivedAt: DateTime(2026, 12, 23, 19, 7))),
          ),
        ),
        textScale: scale,
      );
      for (final icon in [Icons.calendar_today_outlined, Icons.schedule]) {
        final button =
            find.ancestor(of: find.byIcon(icon), matching: find.bySubtype<OutlinedButton>());
        final label = find.descendant(of: button, matching: find.byType(Text));
        expect(tester.getSize(label).height, lessThan(24 * scale), reason: '$icon');
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Input Manual: pemisah ribuan selagi mengetik', (tester) async {
    await pump(tester, Scaffold(body: Builder(builder: (_) => ManualFormSheet(ledger: ledger))));
    final field = find.byKey(const Key('amount'));
    String shown() => tester.widget<TextField>(field).controller!.text;
    for (final (typed, expected) in [
      ('12345', '12.345'),
      ('417668,58', '417.668,58'),
      ('Rp 1.250.000', '1.250.000'),
      ('1.5', '1.5'),
      ('12345.67', '12345.67'),
    ]) {
      await tester.enterText(field, '');
      await tester.enterText(field, typed);
      await tester.pump();
      expect(shown(), expected, reason: typed);
    }
    expect(find.text('Titik hanya untuk ribuan; desimal pakai koma.'), findsOneWidget);
  });

  test('pemisah ribuan: ketik per huruf, koma, sisip, dan hapus melewati titik', () {
    final f = ThousandsFormatter();
    TextEditingValue value(String s, [int? at]) => TextEditingValue(
        text: s, selection: TextSelection.collapsed(offset: at ?? s.length));
    String type(String keys) {
      var v = value('');
      for (final k in keys.split('')) {
        v = f.formatEditUpdate(v, value('${v.text}$k'));
      }
      return v.text;
    }

    expect(type('417668,58'), '417.668,58');
    expect(parseAmount(type('417668,58')), 417668.58);
    expect(type('0,5'), '0,5');
    // Titik yang diketik sendiri tidak diubah menjadi angka lain.
    for (final bad in ['1.5', '12345.67']) {
      expect(parseAmount(type(bad)), isNull, reason: bad);
    }
    // Sisip di tengah angka berdesimal: kursor tetap sesudah angka yang disisipkan.
    final inserted = f.formatEditUpdate(value('1.234,5', 1), value('19.234,5', 2));
    expect((inserted.text, inserted.selection.end), ('19.234,5', 2));
    // Backspace tepat sesudah titik: titik kembali, kursor pindah ke depannya.
    final back = f.formatEditUpdate(value('1.234', 2), value('1234', 1));
    expect((back.text, back.selection.end), ('1.234', 1));
    expect(f.formatEditUpdate(back, value('.234', 0)).text, '234');
    expect(f.formatEditUpdate(value('1.000', 1), value('.000', 0)).text, '000');
  });

  testWidgets('Input Manual: isian awal dari catat cepat tetap bisa diubah', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (_) => ManualFormSheet(
              ledger: ledger,
              draft: const QuickDraft(amount: 417668.5, merchant: 'Toko Rekaan')),
        ),
      ),
    );
    final field = find.byKey(const Key('amount'));
    String shown() => tester.widget<TextField>(field).controller!.text;
    expect(shown(), '417.668,5');
    await tester.showKeyboard(field);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: '417.668,58', selection: TextSelection.collapsed(offset: 10)));
    await tester.pump();
    expect(shown(), '417.668,58');
    expect(parseAmount(shown()), 417668.58);
  });

  group('ujung daftar di atas dok', () {
    /// Seperti pengguna: geser sampai mentok.
    Future<void> toEnd(WidgetTester tester, Finder within) async {
      for (var i = 0; i < 8; i++) {
        await tester.drag(within, const Offset(0, -500));
        await tester.pumpAndSettle();
      }
    }

    for (final navBar in [0.0, 48.0]) {
      for (final height in [820.0, 640.0]) {
        for (final scale in [1.0, 1.3]) {
          final name = '360x$height nav $navBar huruf $scale';
          // Tempat diam dok; dok sendiri meluncur pergi saat digulir ke bawah.
          final dockTop = height - FloatingDock.reserved - navBar;

          testWidgets('$name: Ikuti sistem terlihat dan bisa dipilih', (tester) async {
            SharedPreferences.setMockInitialValues({});
            final theme = await ThemeController.load();
            await pump(tester, const AppShell(),
                size: Size(360, height), textScale: scale, navBar: navBar, themeController: theme);
            await tester.tap(find.byIcon(Icons.settings_outlined));
            await tester.pumpAndSettle();
            await toEnd(tester, find.byType(SettingsScreen));
            final tile = find.widgetWithText(RadioListTile<ThemeMode>, 'Ikuti sistem');
            final panel = find
                .ancestor(of: find.byType(ThemeSection), matching: find.byType(Container))
                .first;
            expect(tester.getRect(tile).bottom, lessThanOrEqualTo(dockTop));
            expect(tester.getRect(panel).bottom, lessThanOrEqualTo(dockTop));
            await tester.tap(tile);
            await tester.pumpAndSettle();
            expect(theme.mode, ThemeMode.system);
          });

          testWidgets('$name: kartu terakhir Perlu dicek terlihat', (tester) async {
            await pump(tester, const AppShell(),
                size: Size(360, height),
                textScale: scale,
                navBar: navBar,
                failures: [
                  for (var i = 0; i < 8; i++)
                    ParseFailure(
                        id: 'f$i',
                        gmailMessageId: 'g$i',
                        sender: 'contoh@example.com',
                        subject: 'Contoh $i'),
                ]);
            await tester.tap(find.byIcon(Icons.fact_check_outlined));
            await tester.pumpAndSettle();
            await toEnd(tester, find.byType(ReviewScreen));
            expect(tester.getRect(find.byKey(const ValueKey('f7'))).bottom,
                lessThanOrEqualTo(dockTop));
          });
        }
      }
    }
  });

  group('lembar dan layar lain di atas bilah navigasi', () {
    const size = Size(360, 640);

    /// Jarak kontrol terakhir ke tepi bawah layar setelah digulir sampai mentok:
    /// padding lama ditambah tinggi bilah navigasi.
    Future<void> expectGap(
        WidgetTester tester, Finder scrollable, Finder last, double gap) async {
      for (var i = 0; i < 6; i++) {
        await tester.drag(scrollable, const Offset(0, -500));
        await tester.pumpAndSettle();
      }
      expect(tester.view.physicalSize.height - tester.getRect(last).bottom, gap);
    }

    for (final navBar in [0.0, 48.0]) {
      Future<BuildContext> shell(WidgetTester tester) async {
        await pump(tester, const AppShell(), size: size, navBar: navBar);
        return tester.element(find.byType(DashboardScreen));
      }

      Finder button(String label) => find.widgetWithText(FilledButton, label);

      testWidgets('nav $navBar: Input Manual', (tester) async {
        showManualForm(await shell(tester), ledger);
        await tester.pumpAndSettle();
        await expectGap(
            tester, find.byType(ManualFormSheet), button('Simpan'), 24 + navBar);
      });

      testWidgets('nav $navBar: anggaran', (tester) async {
        showBudgetSheet(await shell(tester), ledger, food, current: 1000, previous: 2000);
        await tester.pumpAndSettle();
        await expectGap(tester, find.byType(BudgetSheet), button('Simpan'), 24 + navBar);
      });

      testWidgets('nav $navBar: rincian transaksi', (tester) async {
        showTransactionDetail(await shell(tester), ledger,
            txn('m', 1000, DateTime(2026, 12, 15), manual: true));
        await tester.pumpAndSettle();
        await expectGap(
            tester,
            find.byType(TransactionDetailSheet),
            find.ancestor(
                of: find.text('Hapus transaksi'), matching: find.bySubtype<TextButton>()),
            32 + navBar);
      });

      testWidgets('nav $navBar: pilih kategori cepat', (tester) async {
        pickCategory(await shell(tester), ledger, sampleTransactions().first);
        await tester.pumpAndSettle();
        await expectGap(
            tester, find.byType(CategoryPicker), find.byType(CategoryPicker), 24 + navBar);
      });

      testWidgets('nav $navBar: kategori baru', (tester) async {
        showNewCategory(await shell(tester), ledger);
        await tester.pumpAndSettle();
        await expectGap(tester, find.byType(CategoryForm), button('Simpan'), 24 + navBar);
      });

      testWidgets('nav $navBar: pindahkan aturan', (tester) async {
        await pump(
          tester,
          Builder(
              builder: (context) =>
                  CategoryEditScreen(ledger: context.read<LedgerController>(), id: 'shop')),
          size: size,
          navBar: navBar,
        );
        fake.rules.add((pattern: 'toko rekaan', categoryId: 'shop'));
        await ledger.load();
        await tester.pumpAndSettle();
        final move = find.byTooltip('Pindahkan aturan toko rekaan');
        await tester.ensureVisible(move);
        await tester.pumpAndSettle();
        await tester.tap(move);
        await tester.pumpAndSettle();
        await expectGap(
            tester, find.byType(CategoryPicker).last, find.byType(CategoryPicker).last, 24 + navBar);
      });

      testWidgets('nav $navBar: Hapus akun', (tester) async {
        await pump(
          tester,
          DeleteAccountScreen(
              email: 'saya@example.com', onDelete: () async => null, onExport: (_) {}),
          // Cukup pendek agar isinya harus digulir.
          size: const Size(360, 480),
          navBar: navBar,
        );
        await expectGap(tester, find.byType(ListView), button('Hapus akun selamanya'), 32 + navBar);
      });
    }
  });
}

