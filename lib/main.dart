import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth/auth_provider.dart';
import 'auth/login_screen.dart';
import 'auth/session_guard.dart';
import 'auth/session_store.dart';
import 'background/app_presence.dart';
import 'background/background_controller.dart';
import 'core/app_shell.dart';
import 'core/env.dart';
import 'core/language.dart';
import 'core/language_controller.dart';
import 'core/motion.dart';
import 'core/splash/splash_overlay.dart';
import 'core/theme.dart';
import 'core/theme_controller.dart';
import 'core/update/update_controller.dart';
import 'data/ledger_controller.dart';
import 'data/ledger_repository.dart';
import 'features/budget/budget_alerts.dart';
import 'sync/sync_controller.dart';

Future<void> main() async {
  TallyBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicenses);
  await initializeDateFormatting('id_ID');
  await initializeDateFormatting('en');
  if (Env.isConfigured) {
    AppPresence().start();
    // Refresh token sekali pakai dan dipakai juga oleh sinkron latar: semua
    // refresh lewat SessionGuard, di kunci penyimpanan yang sama seperti dulu.
    final session = SessionStore(supabaseSessionKey(Env.supabaseUrl));
    await Supabase.initialize(
      url: Env.supabaseUrl,
      // ignore: deprecated_member_use -- anon key legacy tetap valid; ganti ke publishableKey nanti.
      anonKey: Env.supabaseAnonKey,
      httpClient: SessionGuard(session),
      authOptions: FlutterAuthClientOptions(localStorage: GuardedSessionStorage(session)),
    );
  }
  runApp(MultiProvider(providers: [
    ChangeNotifierProvider.value(value: await ThemeController.load()),
    ChangeNotifierProvider.value(value: await LanguageController.load()),
  ], child: const ExpenseTrackerApp()));
}

Stream<LicenseEntry> _fontLicenses() async* {
  for (final (name, family) in const [
    ('Bricolage Grotesque', 'BricolageGrotesque'),
    ('Plus Jakarta Sans', 'PlusJakartaSans'),
  ]) {
    final text = await rootBundle.loadString('assets/fonts/OFL-$family.txt');
    yield LicenseEntryWithLineBreaks([name], text);
  }
}

class ExpenseTrackerApp extends StatelessWidget {
  const ExpenseTrackerApp({super.key});

  @override
  Widget build(BuildContext context) => LanguageRebuild(builder: _app);

  Widget _app(BuildContext context) {
    return MaterialApp(
      title: 'Tally',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: context.watch<ThemeController?>()?.mode ?? ThemeMode.dark,
      themeAnimationDuration: const Duration(milliseconds: 300),
      // Widget yang membaca MediaQuery juga tidak boleh memotong animasi.
      // Ikon status bar mengikuti tema aplikasi, juga di layar tanpa AppBar.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (Theme.of(context).brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark)
            .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Theme.of(context).colorScheme.surfaceContainerLow),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: false),
          child: child!,
        ),
      ),
      // en_GB: jam 24 dan minggu mulai Senin, sama seperti Indonesia.
      locale: isEnglish ? const Locale('en', 'GB') : const Locale('id', 'ID'),
      supportedLocales: const [Locale('id', 'ID'), Locale('en', 'GB')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Env.isConfigured
          // Splash di atas gerbang: hanya saat proses dimulai, tidak diulang saat
          // masuk, keluar, atau ganti akun.
          ? ChangeNotifierProvider(
              create: (_) => AuthProvider(), child: const SplashOverlay(child: _Gate()))
          : const _MissingConfig(),
    );
  }
}

class _Gate extends StatelessWidget {
  const _Gate();

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const LoginScreen();
    return MultiProvider(
      // Ganti user = controller baru.
      key: ValueKey(user.id),
      providers: [
        ChangeNotifierProvider(
            create: (_) => SyncController.forUser(Supabase.instance.client, user)),
        ChangeNotifierProvider(
            create: (_) =>
                LedgerController(SupabaseLedgerRepository(Supabase.instance.client, user.id))),
        ChangeNotifierProvider(
            lazy: false, create: (_) => BackgroundController(userId: user.id)..load()),
        ChangeNotifierProvider(lazy: false, create: (_) => UpdateController()..load()),
      ],
      child: BudgetAlerts(userId: user.id, child: const AppShell()),
    );
  }
}

class _MissingConfig extends StatelessWidget {
  const _MissingConfig();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            tr('Konfigurasi belum diisi. Jalankan dengan --dart-define SUPABASE_URL, '
'SUPABASE_ANON_KEY, GOOGLE_WEB_CLIENT_ID (lihat README.md).',
'The app isn\'t configured. Run it with --dart-define SUPABASE_URL, '
'SUPABASE_ANON_KEY, GOOGLE_WEB_CLIENT_ID (see README.md).'),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
