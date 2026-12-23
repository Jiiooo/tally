import 'package:expense_tracker/auth/auth_provider.dart';
import 'package:expense_tracker/auth/login_screen.dart';
import 'package:expense_tracker/auth/register_screen.dart';
import 'package:expense_tracker/auth/registration.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/sync/errors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:provider/provider.dart';

class FakeAuth extends ChangeNotifier implements AuthProvider {
  @override
  String? get notice => null;

  String? reply;
  final calls = <String>[];

  @override
  bool get isLoading => false;

  @override
  Future<String?> signInWithGoogle() async {
    calls.add('masuk');
    return reply;
  }

  @override
  Future<String?> registerWithGoogle() async {
    calls.add('daftar');
    return reply;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('isRegistered', () {
    final old = legacyAccountCutoff.subtract(const Duration(days: 1));
    final fresh = legacyAccountCutoff.add(const Duration(days: 1));
    Future<bool> check(Map<String, dynamic>? meta, DateTime created, bool data) =>
        isRegistered(metadata: meta, createdAt: created, hasData: () async => data);

    test('bertanda = terdaftar', () async {
      expect(await check({registrationKey: true}, fresh, false), isTrue);
    });
    test('akun lama berdata = terdaftar', () async {
      expect(await check(null, old, true), isTrue);
      expect(await check({}, old, false), isFalse);
    });
    test('akun baru yang sudah diisi trigger tetap belum terdaftar', () async {
      expect(await check({}, fresh, true), isFalse);
    });
  });

  group('izin Gmail', () {
    String of(GoogleSignInExceptionCode code, String description) => describeGmailAuthError(
        GoogleSignInException(code: code, description: description));

    test('access_denied / 403 = pesan pengguna uji, tanpa teks mentah', () {
      for (final d in ['Error: access_denied', 'status 403 forbidden']) {
        expect(of(GoogleSignInExceptionCode.unknownError, d), gmailNotAllowedMessage);
      }
    });
    test('dibatalkan menyertakan petunjuk; lainnya pesan umum', () {
      expect(of(GoogleSignInExceptionCode.canceled, 'x'), contains('pengguna uji'));
      expect(of(GoogleSignInExceptionCode.unknownError, 'abc4031'), isNot(contains('abc')));
      expect(of(GoogleSignInExceptionCode.unknownError, 'abc4031'), isNot(gmailNotAllowedMessage));
    });
  });

  group('layar', () {
    late FakeAuth auth;
    Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
      auth = FakeAuth();
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp(theme: AppTheme.light(), home: const LoginScreen()),
      ));
    }

    testWidgets('Masuk ditolak menampilkan pesan apa adanya', (tester) async {
      await pump(tester);
      auth.reply = notRegisteredMessage;
      await tester.ensureVisible(find.text('Masuk dengan Google'));
      await tester.tap(find.text('Masuk dengan Google'));
      await tester.pump();
      expect(find.text(notRegisteredMessage), findsOneWidget);
    });

    testWidgets('Daftar menjelaskan, lalu akun lama kembali ke Masuk', (tester) async {
      await pump(tester);
      await tester.ensureVisible(find.text('Daftar dengan Google'));
      await tester.tap(find.text('Daftar dengan Google'));
      await tester.pumpAndSettle();
      expect(find.byType(RegisterScreen), findsOneWidget);
      expect(find.textContaining('Hanya baca'), findsOneWidget);
      expect(find.textContaining('pengguna uji'), findsOneWidget);
      expect(auth.calls, isEmpty);

      auth.reply = alreadyRegisteredMessage;
      await tester.tap(find.text('Daftar dengan Google'));
      await tester.pumpAndSettle();
      expect(auth.calls, ['daftar']);
      expect(find.byType(RegisterScreen), findsNothing);
      expect(find.text(alreadyRegisteredMessage), findsOneWidget);
    });

    testWidgets('Masuk tidak mengiklankan bank tanpa parser', (tester) async {
      await pump(tester);
      expect(find.textContaining('Jago'), findsNothing);
    });

    testWidgets('bank yang didukung berupa satu kalimat, bukan chip', (tester) async {
      await pump(tester);
      expect(find.text("Mendukung Livin' Mandiri, wondr BNI, dan blu BCA Digital."), findsOneWidget);
    });

    testWidgets('catatan uji memakai permukaan netral dengan ikon info', (tester) async {
      await pump(tester);
      await tester.ensureVisible(find.text('Daftar dengan Google'));
      await tester.tap(find.text('Daftar dengan Google'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      final box = tester.widget<Container>(find
          .ancestor(of: find.textContaining('masih diuji'), matching: find.byType(Container))
          .first);
      expect((box.decoration! as BoxDecoration).color, AppTheme.light().colorScheme.surfaceContainer);
    });

    testWidgets('tombol Google memakai tanda G, bukan ikon akun', (tester) async {
      await pump(tester);
      expect(find.byIcon(Icons.account_circle_outlined), findsNothing);
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as AssetImage).assetName, 'assets/images/google_g.png');
    });

    testWidgets('Masuk menampilkan satu contoh transaksi berlabel Contoh', (tester) async {
      await pump(tester);
      expect(find.text('Contoh'), findsOneWidget);
      expect(find.text('Warung Bu Tini'), findsOneWidget);
      expect(find.text('Rp 37.000'), findsOneWidget);
    });

    testWidgets('huruf 1.3x di layar kecil tidak meluap', (tester) async {
      await pump(tester, textScale: 1.3);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Daftar dengan Google'));
      await tester.tap(find.text('Daftar dengan Google'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
