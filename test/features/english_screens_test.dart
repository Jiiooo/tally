import 'dart:async';
import 'dart:convert';

import 'package:expense_tracker/auth/auth_provider.dart';
import 'package:expense_tracker/auth/login_screen.dart';
import 'package:expense_tracker/auth/register_screen.dart';
import 'package:expense_tracker/background/background_controller.dart';
import 'package:expense_tracker/background/background_state.dart';
import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/language.dart';
import 'package:expense_tracker/core/language_controller.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/core/theme_controller.dart';
import 'package:expense_tracker/core/update/update_controller.dart';
import 'package:expense_tracker/data/bills.dart';
import 'package:expense_tracker/data/csv_export.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/bills/bill_sheet.dart';
import 'package:expense_tracker/features/bills/bills_screen.dart';
import 'package:expense_tracker/features/budget/budget_screen.dart';
import 'package:expense_tracker/features/budget/budget_sheet.dart';
import 'package:expense_tracker/features/categories/categories_screen.dart';
import 'package:expense_tracker/features/categories/category_cleanup_screen.dart';
import 'package:expense_tracker/features/categories/category_edit_screen.dart';
import 'package:expense_tracker/features/categories/category_form.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/export/export_sheet.dart';
import 'package:expense_tracker/features/guide/guide_screen.dart';
import 'package:expense_tracker/features/import/import_sheet.dart';
import 'package:expense_tracker/features/manual/manual_form_sheet.dart';
import 'package:expense_tracker/features/quick_entry/quick_services.dart';
import 'package:expense_tracker/features/quick_entry/receipt_flow.dart';
import 'package:expense_tracker/features/quick_entry/voice_flow.dart';
import 'package:expense_tracker/features/review/review_screen.dart';
import 'package:expense_tracker/features/settings/delete_account_screen.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/features/transactions/transaction_detail_sheet.dart';
import 'package:expense_tracker/features/transactions/transactions_screen.dart';
import 'package:expense_tracker/features/trends/trends_screen.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_background.dart';
import '../support/fake_ledger.dart';
import '../support/indonesian_words.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

/// Semua layar dan lembar dalam bahasa Inggris: tidak ada kata Indonesia yang
/// terlihat atau dibacakan, dan tidak ada overflow di 360dp. Data karangan.

const _other = Category(id: 'other', name: 'Lainnya', systemKey: 'other');

List<Txn> _items() => [
      txn('1', 37000, DateTime(2026, 12, 15, 19, 7), merchant: 'Sample Diner'),
      txn('2', 500000, DateTime(2026, 12, 15, 9),
          merchant: 'Sam Sample', type: TxType.transfer, internal: true),
      txn('3', 20000, DateTime(2026, 12, 14, 12),
          merchant: 'Sample Mart', type: TxType.refund, categoryId: 'shop'),
      txn('4', 1200000, DateTime(2026, 12, 13, 10), merchant: 'Sample Mart', categoryId: 'other'),
      txn('5', 90000, DateTime(2026, 12, 12, 10), merchant: 'Corner Stall', categoryId: null),
      txn('6', 45000, DateTime(2026, 12, 11, 10), manual: true, categoryId: 'other'),
      for (var m = 9; m <= 11; m++)
        txn('p$m', 270000.0 + m * 1000, DateTime(2026, m, 12), merchant: 'Sample Power'),
    ];

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  String? get notice => null;

  @override
  bool get isLoading => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Speech implements SpeechPort {
  _Speech({this.issue, this.words});

  final SpeechIssue? issue;
  final String? words;

  @override
  Future<SpeechIssue?> prepare({
    required void Function(String, bool) onError,
    required void Function() onStopped,
  }) async =>
      issue;

  @override
  Future<void> listen({required void Function(String, bool) onResult}) async {
    if (words != null) onResult(words!, false);
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {}
}

/// Huruf dan ukuran layar. Yang tinggi membangun seluruh daftar untuk dibaca.
const _variants = [
  ('360x820 huruf 1.0', Size(360, 820), 1.0),
  ('360x820 huruf 2.0', Size(360, 820), 2.0),
  ('360x4000 huruf 1.0', Size(360, 4000), 1.0),
];

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en');
    // Ukuran nyata untuk sapuan tata letak.
    for (final (family, file) in [
      ('Bricolage Grotesque', 'BricolageGrotesque'),
      ('Plus Jakarta Sans', 'PlusJakartaSans'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appLanguage = AppLanguage.en;
  });
  tearDown(() {
    appLanguage = AppLanguage.id;
    QuickServices.override = null;
  });

  for (final (variant, size, scale) in _variants) {
    group(variant, () {
      late FakeLedger repo;
      late LedgerController ledger;
      late SyncController sync;
      late BackgroundController background;
      late LanguageController language;
      final found = <String>{};

      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      /// Kumpulkan semua teks, label, dan tooltip yang sedang ada.
      void scan(WidgetTester tester, String where) {
        final texts = <String?>[
          for (final w in tester.allWidgets) ...[
            if (w is RichText) w.text.toPlainText(),
            if (w is Tooltip) w.message,
            if (w is Semantics) ...[w.properties.label, w.properties.value, w.properties.hint],
          ],
        ];
        void walk(SemanticsNode node) {
          final data = node.getSemanticsData();
          texts.addAll([data.label, data.value, data.hint, data.tooltip]);
          node.visitChildren((child) {
            walk(child);
            return true;
          });
        }

        walk(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
        for (final text in texts) {
          if (text != null && indonesianWords.hasMatch(text)) found.add('$where: $text');
        }
      }

      Future<void> show(
        WidgetTester tester,
        Widget home, {
        List<Txn>? items,
        List<ParseFailure> failures = const [],
        List<Bill> bills = const [],
        Map<String, double> limits = const {'food': 40000, 'shop': 2000000},
        Object? readError,
        Completer<void>? gate,
        AuthProvider? auth,
        UpdateController? update,
      }) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 24);
        tester.view.viewPadding = const FakeViewPadding(top: 24);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        repo = FakeLedger(items: items ?? _items(), failures: failures, limits: limits)
          ..cats = const [food, shop, _other]
          ..billRows.addAll(bills)
          ..readError = readError
          ..gate = gate;
        ledger = LedgerController(repo, now: () => fakeNow);
        final remote = FakeRepo()..synced = fakeNow;
        sync = SyncController(
          repository: remote,
          userEmail: 'saya@example.com',
          service: SyncService(
              repository: remote,
              connect: ({bool interactive = true}) async => interactive ? FakeGmail([]) : null),
        );
        background = BackgroundController(
            userId: 'u1', notifier: FakeNotifier(), scheduler: FakeScheduler(), now: () => fakeNow);
        await background.load();
        language = await LanguageController.load();
        appLanguage = AppLanguage.en;
        final theme = await ThemeController.load();
        if (gate == null) await ledger.load();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: ledger),
            ChangeNotifierProvider.value(value: sync),
            ChangeNotifierProvider.value(value: background),
            ChangeNotifierProvider.value(value: language),
            ChangeNotifierProvider.value(value: theme),
            if (auth != null) ChangeNotifierProvider<AuthProvider>.value(value: auth),
            if (update != null) ChangeNotifierProvider.value(value: update),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            locale: const Locale('en', 'GB'),
            supportedLocales: const [Locale('en', 'GB')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: home,
          ),
        ));
        await settle(tester);
      }

      /// Layar di bawah host kosong, dibuka lewat fungsi show/open.
      Future<void> open(WidgetTester tester, void Function(BuildContext) action,
          {List<Bill> bills = const []}) async {
        await show(tester, const Scaffold(body: SizedBox.expand()), bills: bills);
        action(tester.element(find.byType(Scaffold)));
        await settle(tester);
      }

      Future<void> tap(WidgetTester tester, Finder finder) async {
        await tester.ensureVisible(finder.first);
        await settle(tester);
        await tester.tap(finder.first);
        await settle(tester);
      }

      void screen(String name, Future<void> Function(WidgetTester) body) {
        testWidgets(name, (tester) async {
          final handle = tester.ensureSemantics();
          found.clear();
          await body(tester);
          scan(tester, name);
          expect(found, isEmpty, reason: found.join('\n'));
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 10));
          handle.dispose();
        });
      }

      screen('masuk dan daftar', (tester) async {
        await show(tester, const LoginScreen(), auth: _Auth());
        scan(tester, 'login');
        await show(tester, const RegisterScreen(unknownAccount: true), auth: _Auth());
      });

      screen('panduan', (tester) async {
        await show(tester, const GuideScreen(), items: []);
        for (final button in ['Next', 'Next', 'Connect Gmail', 'Next']) {
          scan(tester, 'guide $button');
          expect(find.widgetWithText(FilledButton, button), findsWidgets,
              reason: tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(' | '));
          await tap(tester, find.widgetWithText(FilledButton, button));
        }
      });

      screen('cangkang: empat tab', (tester) async {
        await show(tester, const AppShell(), failures: const [
          ParseFailure(id: 'f1', gmailMessageId: 'g1', sender: 'bank@example.com', subject: 'Sample notice'),
        ]);
        for (final icon in [
          Icons.receipt_long_outlined,
          Icons.fact_check_outlined,
          Icons.settings_outlined,
        ]) {
          scan(tester, 'shell');
          await tester.tap(find.byIcon(icon).first);
          await settle(tester);
        }
      });

      screen('ringkasan, transaksi, perlu dicek, pengaturan', (tester) async {
        for (final home in const [
          DashboardScreen(),
          TransactionsScreen(),
          ReviewScreen(),
          SettingsScreen(),
        ]) {
          await show(tester, home);
          scan(tester, '$home');
        }
      });

      screen('keadaan kosong, gagal, dan memuat', (tester) async {
        for (final home in const [DashboardScreen(), TransactionsScreen(), ReviewScreen()]) {
          await show(tester, home, items: [], limits: {});
          scan(tester, 'empty $home');
          await show(tester, home, readError: StateError('x'));
          scan(tester, 'error $home');
          await show(tester, home, gate: Completer<void>());
          unawaited(ledger.load());
          await tester.pump(const Duration(seconds: 9));
          scan(tester, 'loading $home');
        }
      });

      screen('detail transaksi', (tester) async {
        await show(tester, const Scaffold(body: SizedBox.expand()));
        showTransactionDetail(
            tester.element(find.byType(Scaffold)), ledger, ledger.transactions.first);
        await settle(tester);
      });

      screen('form manual', (tester) async {
        await open(tester, (c) => showManualForm(c, ledger));
        scan(tester, 'manual');
        final save = find.widgetWithText(FilledButton, 'Save');
        await tester.scrollUntilVisible(save, 200,
            scrollable: find
                .descendant(of: find.byType(ManualFormSheet), matching: find.byType(Scrollable))
                .first);
        await tap(tester, save);
      });

      screen('suara', (tester) async {
        QuickServices.override = QuickServices(speech: _Speech(words: 'coffee 20k'));
        await show(tester, const VoiceScreen());
        scan(tester, 'listening');
        for (final issue in SpeechIssue.values) {
          QuickServices.override = QuickServices(speech: _Speech(issue: issue));
          await show(tester, VoiceScreen(key: UniqueKey()));
          scan(tester, '$issue');
        }
      });

      screen('struk', (tester) async {
        for (final text in ['SAMPLE MART\n12/12/2026 14:35\nTOTAL 22.000', 'x']) {
          QuickServices.override = QuickServices(
              pickPhoto: (_) async => '/not/there.jpg', recognize: (_) async => text);
          await show(tester, ReceiptScanScreen(key: UniqueKey(), source: PhotoSource.gallery));
          scan(tester, 'receipt');
        }
        QuickServices.override = QuickServices(
            pickPhoto: (_) async => throw PlatformException(code: 'camera_access_denied'));
        await show(tester, ReceiptScanScreen(key: UniqueKey(), source: PhotoSource.camera));
      });

      screen('tren', (tester) async {
        await show(
            tester,
            Builder(
                builder: (context) => TrendsScreen(ledger: context.read<LedgerController>())));
      });

      screen('anggaran', (tester) async {
        await show(tester,
            Builder(builder: (context) => BudgetScreen(ledger: context.read<LedgerController>())));
        scan(tester, 'budget');
        await open(tester, (c) => showBudgetSheet(c, ledger, food, current: 40000, previous: 30000));
      });

      screen('tagihan', (tester) async {
        final bills = [
          for (final (name, day) in [('Sample Rent', 13), ('Sample Water', 15), ('Sample Net', 25)])
            Bill(
                id: name,
                name: name,
                amount: 150000,
                dueDay: day,
                createdOn: billDay(DateTime(2026, 12, 1))),
        ];
        await show(tester,
            Builder(builder: (context) => BillsScreen(ledger: context.read<LedgerController>())),
            bills: bills);
        scan(tester, 'bills');
        await open(tester, (c) => showBillSheet(c, ledger), bills: bills);
      });

      screen('kategori', (tester) async {
        await show(tester,
            Builder(builder: (context) => CategoriesScreen(ledger: context.read<LedgerController>())));
        scan(tester, 'categories');
        await show(
            tester,
            Builder(
                builder: (context) =>
                    CategoryEditScreen(ledger: context.read<LedgerController>(), id: 'food')));
        scan(tester, 'edit');
        await show(
            tester,
            Builder(
                builder: (context) =>
                    CategoryCleanupScreen(ledger: context.read<LedgerController>())));
        scan(tester, 'cleanup');
        await open(tester, (c) => showNewCategory(c, ledger));
      });

      screen('ekspor dan impor', (tester) async {
        await open(tester, (c) => openExport(c, repo, now: () => fakeNow));
        scan(tester, 'export');
        final file = buildCsv(_items(), const [food, shop, _other]);
        await open(
            tester, (c) => openImport(c, ledger: ledger, sync: sync, open: () async => file));
      });

      screen('hapus akun', (tester) async {
        await show(tester, DeleteAccountScreen(email: 'me@example.com', onDelete: () async => null, onExport: (_) {}));
      });

      screen('peringatan sinkron, tawaran otomatis, dan versi baru', (tester) async {
        final update = UpdateController(
          fetch: () async => utf8.encode(jsonEncode({
            'build': 99,
            'versi': '9.0.0',
            'catatan': ['Catatan'],
            'catatan_en': ['Small fixes'],
            'halaman': 'https://example.com',
          })),
          version: () async => (build: 1, name: '1.0.0'),
          openWeb: (url) async => true,
        );
        await update.check();
        await show(tester, const DashboardScreen(), update: update);
        background.offer = true;
        background.stuck = SyncStuck.killed;
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        background.notifyListeners();
        await settle(tester);
      });
    });
  }
}
