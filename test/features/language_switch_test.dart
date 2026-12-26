import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/language.dart';
import 'package:expense_tracker/core/language_controller.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/manual/manual_form_sheet.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

/// Widget `const` yang tidak mendengarkan apa pun.
class _Deaf extends StatelessWidget {
  const _Deaf();

  @override
  Widget build(BuildContext context) => Text(tr('Halo', 'Hello'));
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en');
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => appLanguage = AppLanguage.id);

  Future<LanguageController> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final language = await LanguageController.load();
    final repo = FakeRepo();
    final ledger = LedgerController(FakeLedger(), now: () => fakeNow);
    await ledger.load();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: language),
        ChangeNotifierProvider.value(value: ledger),
        ChangeNotifierProvider(
          create: (_) => SyncController(
            repository: repo,
            userEmail: 'saya@example.com',
            service: SyncService(
                repository: repo, connect: ({bool interactive = true}) async => FakeGmail([])),
          ),
        ),
      ],
      child: LanguageRebuild(
        builder: (context) => MaterialApp(
          theme: AppTheme.light(),
          locale: isEnglish ? const Locale('en', 'GB') : const Locale('id', 'ID'),
          supportedLocales: const [Locale('id', 'ID'), Locale('en', 'GB')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: home,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return language;
  }

  testWidgets('dari Pengaturan di dalam cangkang: berganti seketika, tab tetap', (tester) async {
    await pump(tester, const AppShell());
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Bahasa (Language)'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Language (Bahasa)'), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString(languageKey), 'en');
  });

  testWidgets('isian formulir dan rute terbuka tetap, widget const ikut berganti', (tester) async {
    final language = await pump(tester, const Scaffold(body: _Deaf()));
    final context = tester.element(find.byType(_Deaf));
    showManualForm(context, context.read<LedgerController>());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '12345');
    final typed = tester.widget<EditableText>(find.byType(EditableText).first).controller.text;
    await language.setLanguage(AppLanguage.en);
    await tester.pumpAndSettle();
    expect(find.byType(ManualFormSheet), findsOneWidget);
    expect(tester.widget<EditableText>(find.byType(EditableText).first).controller.text, typed);
    expect(find.text('Hello', skipOffstage: false), findsOneWidget);
  });
}
