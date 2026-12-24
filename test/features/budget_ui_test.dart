import 'dart:async';

import 'package:expense_tracker/core/thousands_formatter.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/budget_watch.dart';
import 'package:expense_tracker/features/budget/budget_alerts.dart';
import 'package:expense_tracker/features/budget/budget_screen.dart';
import 'package:expense_tracker/features/budget/budget_section.dart';
import 'package:expense_tracker/features/budget/budget_sheet.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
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

/// Ganti kategori benar-benar mengubah barisnya, seperti server.
class _MovingLedger extends FakeLedger {
  @override
  Future<void> updateTransaction(
    String id, {
    required String? categoryId,
    required String? note,
    required bool categoryChanged,
  }) async {
    await super.updateTransaction(
      id,
      categoryId: categoryId,
      note: note,
      categoryChanged: categoryChanged,
    );
    items = [
      for (final t in items)
        t.id == id
            ? txn(
                t.id,
                t.amount,
                t.occurredAt,
                merchant: t.merchant,
                bank: t.bank,
                type: t.type,
                categoryId: categoryId,
              )
            : t,
    ];
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late FakeLedger repo;
  late LedgerController ledger;

  void use(FakeLedger fake) {
    repo = fake;
    ledger = LedgerController(repo, now: () => fakeNow);
  }

  setUp(() => use(FakeLedger()));

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(400, 1600),
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sync = FakeRepo();
    unawaited(ledger.load());
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ledger),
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
        child: MaterialApp(theme: theme ?? AppTheme.dark(), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> texts(WidgetTester tester) => [
    for (final t in tester.widgetList<Text>(find.byType(Text))) t.data ?? t.textSpan!.toPlainText(),
  ];

  group('Ringkasan', () {
    testWidgets('tanpa anggaran: layar dan total seperti semula, hanya tombol tambahan', (
      tester,
    ) async {
      // Anggaran gagal dibaca = layar lama persis.
      repo.budgetError = StateError('tabel belum ada');
      // Cukup tinggi agar seluruh daftar terbangun, juga bagian Tren.
      await pump(tester, const DashboardScreen(), size: const Size(400, 2400));
      final before = texts(tester);
      expect(find.text('Atur anggaran'), findsNothing);
      expect(find.text('Rp 137.000'), findsOneWidget);
      expect(find.bySemanticsLabel('Makan & Minum, Rp 37.000, 27 persen'), findsOneWidget);
      expect(find.bySemanticsLabel('Belanja, Rp 100.000, 73 persen'), findsOneWidget);

      repo.budgetError = null;
      await ledger.load();
      await tester.pumpAndSettle();
      expect(texts(tester)..remove('Atur anggaran'), before);
      expect(find.text('Anggaran bulan ini'), findsNothing);
      expect(find.text('Atur anggaran'), findsOneWidget);
    });

    testWidgets('lewat dan hampir habis: kata, ikon, urutan, total, label TalkBack', (
      tester,
    ) async {
      use(FakeLedger(limits: {'shop': 105000, 'food': 30000}));
      await pump(tester, const DashboardScreen());
      expect(find.text('Rp 137.000'), findsOneWidget, reason: 'total kartu tidak berubah');
      expect(find.text(keepAmounts('Lewat Rp 7.000')), findsOneWidget);
      // Sisa Rp 5.000 untuk 17 hari: jatah di bawah Rp 1.000 disembunyikan.
      expect(find.text(keepAmounts('Hampir habis · sisa Rp 5.000 · 17 hari lagi')), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.text(keepAmounts('Semua anggaran: Rp 137.000 dari Rp 135.000')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('food'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('shop'))).dy),
      );
      expect(
        find.bySemanticsLabel('Makan & Minum, Rp 37.000 dari Rp 30.000, Lewat Rp 7.000'),
        findsOneWidget,
      );
      // Semua kategori punya anggaran: tidak ada batang porsi yang tersisa.
      expect(find.text('Kategori teratas'), findsNothing);
      expect(find.text('Atur anggaran'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Atur anggaran')).dy,
        greaterThan(tester.getBottomLeft(find.byType(BudgetPanel)).dy),
      );
    });

    testWidgets('normal: sisa, hari, jatah; tanpa total bila hanya satu', (tester) async {
      use(FakeLedger(limits: {'food': 200000}));
      await pump(tester, const DashboardScreen());
      expect(
        find.text(keepAmounts('Sisa Rp 163.000 · 17 hari lagi · ± Rp 9.000/hari')),
        findsOneWidget,
      );
      expect(find.textContaining('Semua anggaran'), findsNothing);
      // Yang tanpa anggaran tetap baris porsi biasa, di bawah panel anggaran.
      expect(find.bySemanticsLabel('Belanja, Rp 100.000, 73 persen'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Anggaran bulan ini')).dy,
        lessThan(tester.getTopLeft(find.text('Kategori teratas')).dy),
      );
      expect(
        find.bySemanticsLabel(
          'Makan & Minum, Rp 37.000 dari Rp 200.000, '
          'Sisa Rp 163.000, 17 hari lagi, sekitar Rp 9.000 per hari',
        ),
        findsOneWidget,
      );
    });

    testWidgets('bulan lalu dan kartu satu bank: tanpa anggaran', (tester) async {
      use(FakeLedger(limits: {'food': 200000}));
      await pump(tester, const DashboardScreen());
      await tester.tap(find.byKey(const ValueKey('tab-mandiri')));
      await tester.pumpAndSettle();
      expect(find.text('Anggaran bulan ini'), findsNothing);
      expect(find.text('Atur anggaran'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('tab-semua')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Bulan sebelumnya'));
      await tester.pumpAndSettle();
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('Anggaran bulan ini'), findsNothing);
      expect(find.text('Atur anggaran'), findsNothing);
    });

    testWidgets('belum ada belanja bulan ini: anggaran tetap tampil di 0', (tester) async {
      use(FakeLedger(items: [], limits: {'food': 200000}));
      await pump(tester, const DashboardScreen());
      expect(find.bySemanticsLabel(RegExp('^Makan & Minum, Rp 0 dari Rp 200.000')), findsOneWidget);
      expect(find.text('Belum ada transaksi'), findsOneWidget);
    });

    testWidgets('tombol di bawah daftar membuka layar Anggaran', (tester) async {
      await pump(tester, const DashboardScreen());
      await tester.tap(find.text('Atur anggaran'));
      await tester.pumpAndSettle();
      expect(find.byType(BudgetScreen), findsOneWidget);
    });
  });

  group('layar Anggaran', () {
    Finder row(String id) => find.byKey(ValueKey('budget-$id'));
    final amount = find.byKey(const Key('budget-amount'));

    testWidgets('pertama kali: manfaatnya dijelaskan, tiap kategori "Belum diatur"', (
      tester,
    ) async {
      await pump(tester, BudgetScreen(ledger: ledger));
      expect(find.text('Belum ada anggaran'), findsOneWidget);
      expect(find.textContaining('sisa dan jatah per hari'), findsOneWidget);
      expect(find.text('Belum diatur'), findsNWidgets(2));
      expect(find.text(keepAmounts('Bulan ini Rp 37.000 · bulan lalu Rp 100.000')), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Makan & Minum, anggaran belum diatur, '
          'bulan ini Rp 37.000, bulan lalu Rp 100.000',
        ),
        findsOneWidget,
      );
    });

    testWidgets('atur dengan "1,5jt", ubah, lalu hapus', (tester) async {
      await pump(tester, BudgetScreen(ledger: ledger));
      await tester.tap(row('food'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus anggaran'), findsNothing);
      await tester.enterText(amount, '1,5jt');
      await tester.pump();
      expect(find.text('= Rp 1.500.000'), findsOneWidget);
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.calls, ['budget food 1500000.0']);
      expect(find.text(keepAmounts('Rp 1.500.000 per bulan')), findsOneWidget);
      expect(find.text('Belum ada anggaran'), findsNothing);

      await tester.tap(row('food'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(amount).controller!.text, '1.500.000');
      await tester.enterText(amount, '750000');
      await tester.pump();
      expect(tester.widget<TextField>(amount).controller!.text, '750.000');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.calls.last, 'budget food 750000.0');

      await tester.tap(row('food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus anggaran'));
      await tester.pumpAndSettle();
      expect(repo.calls.last, 'unbudget food');
      expect(find.text('Belum diatur'), findsNWidgets(2));
    });

    testWidgets('chip ribu/juta, nominal tidak terbaca, dan gagal simpan', (tester) async {
      await pump(tester, BudgetScreen(ledger: ledger));
      await tester.tap(row('shop'));
      await tester.pumpAndSettle();
      FilledButton save() =>
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Simpan'));
      expect(save().onPressed, isNull);
      await tester.enterText(amount, '5');
      await tester.pump();
      expect(find.textContaining('Isi nominal, misalnya'), findsOneWidget);
      expect(save().onPressed, isNull);
      await tester.tap(find.widgetWithText(ActionChip, 'ribu'));
      await tester.pump();
      expect(find.text('= Rp 5.000'), findsOneWidget);
      await tester.tap(find.widgetWithText(ActionChip, 'juta'));
      await tester.pump();
      expect(find.text('= Rp 5.000.000'), findsOneWidget);

      repo.writeError = StateError('rahasia');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('Belum tersimpan. Terjadi kesalahan. Coba lagi.'), findsOneWidget);
      expect(find.byType(BudgetSheet), findsOneWidget);
    });

    testWidgets('lembar ditutup saat menyimpan: layar tetap, gagalnya tetap dikabarkan', (
      tester,
    ) async {
      await pump(tester, BudgetScreen(ledger: ledger));
      for (final fails in [false, true]) {
        await tester.tap(row('food'));
        await tester.pumpAndSettle();
        await tester.enterText(amount, '750000');
        await tester.pump();
        final gate = repo.budgetGate = Completer<void>();
        if (fails) repo.writeError = StateError('rahasia');
        await tester.tap(find.text('Simpan'));
        await tester.tapAt(const Offset(10, 10)); // ketuk di luar lembar
        await tester.pump();
        // Tulisan selesai selagi lembar masih beranimasi turun.
        gate.complete();
        repo.budgetGate = null;
        await tester.pumpAndSettle();
        expect(find.byType(BudgetSheet), findsNothing);
        expect(find.byType(BudgetScreen), findsOneWidget);
        expect(
          find.text('Belum tersimpan. Terjadi kesalahan. Coba lagi.'),
          fails ? findsOneWidget : findsNothing,
        );
      }
    });

    testWidgets('anggaran tidak terbaca: pesan dan coba lagi', (tester) async {
      repo.budgetError = StateError('tabel belum ada');
      await pump(tester, BudgetScreen(ledger: ledger));
      expect(find.text('Anggaran belum bisa dimuat'), findsOneWidget);
      expect(find.text('Belum diatur'), findsNothing);
      repo.budgetError = null;
      await tester.tap(find.text('Coba lagi'));
      await tester.pumpAndSettle();
      expect(find.text('Belum diatur'), findsNWidgets(2));
    });

    testWidgets('bisa dibuka dari Pengaturan', (tester) async {
      await pump(tester, const SettingsScreen());
      await tester.tap(find.text('Atur anggaran'));
      await tester.pumpAndSettle();
      expect(find.byType(BudgetScreen), findsOneWidget);
    });
  });

  test('pemisah ribuan selagi mengetik tidak mengubah arti "1.5jt"', () {
    final f = ThousandsFormatter();
    TextEditingValue value(String s, [int? at]) => TextEditingValue(
      text: s,
      selection: TextSelection.collapsed(offset: at ?? s.length),
    );
    String type(String keys) {
      var v = value('');
      for (final k in keys.split('')) {
        v = f.formatEditUpdate(v, value('${v.text}$k'));
      }
      return v.text;
    }

    expect(type('1500000'), '1.500.000');
    expect(type('1.5jt'), '1.5jt');
    expect(type('1,5jt'), '1,5jt');
    expect(type('500rb'), '500rb');
    expect(type('1500,5'), '1.500,5');
    // Menempel "1.5" menimpa seluruh isi: artinya tidak boleh jadi "15".
    const all = TextEditingValue(
      text: '1.500.000',
      selection: TextSelection(baseOffset: 0, extentOffset: 9),
    );
    expect(f.formatEditUpdate(all, value('1.5')).text, '1.5');
    // Menghapus dan menyisipkan di tengah: kursor mengikuti angkanya.
    expect(f.formatEditUpdate(value('1.500'), value('1.50')).text, '150');
    final inserted = f.formatEditUpdate(value('1.500', 1), value('19.500', 2));
    expect(inserted.text, '19.500');
    expect(inserted.selection.end, 2);
  });

  group('pemberitahuan', () {
    Widget app() => const BudgetAlerts(
      userId: 'u1',
      child: Scaffold(body: SizedBox.expand()),
    );

    Future<void> spend(WidgetTester tester, double amount, String id) async {
      repo.items = [...repo.items, txn(id, amount, DateTime(2026, 12, 15, 12))];
      await ledger.load();
      await tester.pumpAndSettle();
    }

    Future<void> dismiss(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    testWidgets('sekali per ambang; sudah lewat saat dibuka atau saat diatur: diam', (
      tester,
    ) async {
      use(FakeLedger(limits: {'food': 40000, 'shop': 50000}));
      // Dibuka: food 92%, shop 200% sudah terjadi.
      await pump(tester, app());
      expect(find.byType(SnackBar), findsNothing);

      await spend(tester, 1000, 'a'); // 95%, masih ambang yang sama
      expect(find.byType(SnackBar), findsNothing);
      await spend(tester, 5000, 'b'); // 43.000: lewat
      expect(find.text('Makan & Minum lewat anggaran Rp 3.000'), findsOneWidget);
      await dismiss(tester);
      await spend(tester, 5000, 'c');
      expect(find.byType(SnackBar), findsNothing);

      // Anggaran diatur di bawah pemakaian: tidak ada pemberitahuan.
      await ledger.setBudget('food', 10000);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('aplikasi tersembunyi: belum dicatat, diberitahukan saat tampil lagi', (
      tester,
    ) async {
      use(FakeLedger(items: [], limits: {'food': 100000}));
      await pump(tester, app());
      void to(AppLifecycleState s) => tester.binding.handleAppLifecycleStateChanged(s);
      to(AppLifecycleState.inactive);
      to(AppLifecycleState.hidden);
      await spend(tester, 82000, 'a');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('budget_alerts_u1'), isNull);

      to(AppLifecycleState.inactive);
      to(AppLifecycleState.resumed);
      await ledger.load();
      await tester.pumpAndSettle();
      expect(find.text('Makan & Minum sudah 82% dari anggaran'), findsOneWidget);
    });

    testWidgets('anggaran belum terbaca saat dibuka: titik awal tidak digeser', (tester) async {
      await const BudgetWatch('u1').evaluate(
        transactions: const [],
        budgets: const {'food': 100000},
        known: (_) => true,
        now: fakeNow,
        deliver: (_) async => true,
      );
      use(
        FakeLedger(items: [txn('a', 82000, DateTime(2026, 12, 15, 12))], limits: {'food': 100000})
          ..budgetError = StateError('x'),
      );
      await pump(tester, app());
      expect(find.byType(SnackBar), findsNothing);
      repo.budgetError = null;
      await ledger.load();
      await tester.pumpAndSettle();
      expect(find.text('Makan & Minum sudah 82% dari anggaran'), findsOneWidget);
    });

    testWidgets('tercatat di perangkat per akun: turun lalu naik tidak mengulang', (tester) async {
      use(FakeLedger(items: [], limits: {'food': 100000}));
      await pump(tester, app());
      await spend(tester, 82000, 'a');
      expect(find.text('Makan & Minum sudah 82% dari anggaran'), findsOneWidget);
      await dismiss(tester);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('budget_alerts_u1'), ['2026-12|food|80']);

      repo.items = [];
      await ledger.load();
      await tester.pumpAndSettle();
      await spend(tester, 90000, 'b');
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('baca ulang anggaran gagal saat melewati ambang: tetap diberitahukan', (
      tester,
    ) async {
      use(FakeLedger(items: [], limits: {'food': 100000}));
      await pump(tester, app());
      repo.budgetError = StateError('jaringan putus');
      await spend(tester, 82000, 'a');
      expect(find.text('Makan & Minum sudah 82% dari anggaran'), findsOneWidget);
    });

    testWidgets('bulan berganti saat aplikasi terbuka: bulan baru mulai dari nol', (tester) async {
      var now = DateTime(2026, 11, 30, 23);
      use(FakeLedger(items: [txn('nov', 90000, now)], limits: {'food': 100000}));
      ledger = LedgerController(repo, now: () => now);
      await ledger.load();
      await pump(tester, app());
      now = DateTime(2026, 12, 1, 8);
      repo.items = [...repo.items, txn('des', 85000, now)];
      await ledger.load();
      await tester.pumpAndSettle();
      expect(find.text('Makan & Minum sudah 85% dari anggaran'), findsOneWidget);
    });

    testWidgets('ganti kategori: muncul setelah snackbar "Urungkan", tidak tertelan', (
      tester,
    ) async {
      use(_MovingLedger()..limits['shop'] = 120000);
      await pump(tester, const BudgetAlerts(userId: 'u1', child: TransactionsScreen()));
      await tester.drag(find.text('Warung Contoh'), const Offset(-200, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Belanja'));
      await tester.pumpAndSettle();
      expect(find.text('Urungkan'), findsOneWidget);
      // 137.000 dari 120.000 sesudah pindah kategori.
      await dismiss(tester);
      expect(find.text('Belanja lewat anggaran Rp 17.000'), findsOneWidget);
    });
  });
}
