import 'dart:async';
import 'dart:io';

import 'package:expense_tracker/background/background_controller.dart';
import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/guide/guide_screen.dart';
import 'package:expense_tracker/sync/errors.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_background.dart';
import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

class _Repo extends FakeRepo {
  Object? historyError;

  @override
  Future<DateTime?> lastSyncedAt() async {
    if (historyError != null) throw historyError!;
    return synced;
  }
}

const _done = 'guide_done_u1';
const _first = 'Tally membaca email dari bank';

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

  late FakeGmail gmail;
  late _Repo repo;
  late FakeLedger ledger;
  late FakeNotifier notifier;
  late SyncController sync;
  late BackgroundController background;
  late ValueNotifier<bool> signedIn;

  /// Jawaban Google: izin sudah ada, dan yang dilempar saat diminta.
  var authorized = false;
  Object? refusal;
  var switched = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    gmail = FakeGmail([]);
    repo = _Repo();
    ledger = FakeLedger(items: []);
    notifier = FakeNotifier();
    signedIn = ValueNotifier(true);
    authorized = false;
    refusal = null;
    switched = 0;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(360, 820),
    double textScale = 1,
    double navBar = 0,
    ThemeData? theme,
    Locale locale = const Locale('id', 'ID'),
    Widget? home,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: 24, bottom: navBar);
    tester.view.viewPadding = FakeViewPadding(top: 24, bottom: navBar);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    tester.platformDispatcher.localeTestValue = locale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    sync = SyncController(
      repository: repo,
      userEmail: 'saya@example.com',
      accountId: 'u1',
      switchAccount: () async => switched++,
      service: SyncService(
        repository: repo,
        connect: ({bool interactive = true}) async {
          if (authorized) return gmail;
          if (!interactive) return null;
          if (refusal != null) throw refusal!;
          authorized = true;
          return gmail;
        },
      ),
    );
    background = BackgroundController(
        userId: 'u1', notifier: notifier, scheduler: FakeScheduler());
    await background.load();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LedgerController(ledger, now: () => fakeNow)),
        ChangeNotifierProvider.value(value: sync),
        ChangeNotifierProvider.value(value: background),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        home: home ??
            ValueListenableBuilder(
              valueListenable: signedIn,
              builder: (_, inside, _) =>
                  inside ? const AppShell() : const Scaffold(body: Text('layar masuk')),
            ),
      ),
    ));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  Future<bool> marked() async =>
      (await SharedPreferences.getInstance()).getBool(_done) ?? false;

  Future<void> toPage(WidgetTester tester, int page) async {
    for (var i = 1; i < page; i++) {
      await tap(tester, 'Lanjut');
    }
  }

  group('terbuka sendiri', () {
    testWidgets('akun yang belum pernah sinkron, kosong, tanpa izin', (tester) async {
      await pump(tester);
      expect(find.byType(GuideScreen), findsOneWidget);
      expect(find.text(_first), findsOneWidget);
      expect(await marked(), isFalse);
    });

    final cases = <String, void Function()>{
      'sudah ditandai': () => SharedPreferences.setMockInitialValues({_done: true}),
      'pernah sinkron': () => repo.synced = DateTime.utc(2026, 12, 1),
      'sudah punya data': () => ledger.items = sampleTransactions(),
      'izin sudah ada': () => authorized = true,
      'riwayat tidak terbaca': () => repo.historyError = const SocketException('putus'),
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      testWidgets('tidak: $key', (tester) async {
        value();
        await pump(tester);
        expect(find.byType(GuideScreen), findsNothing);
      });
    }

    testWidgets('satu akun per HP: akun lain tetap mendapatkannya', (tester) async {
      SharedPreferences.setMockInitialValues({'guide_done_lain': true});
      await pump(tester);
      expect(find.byType(GuideScreen), findsOneWidget);
    });
  });

  group('halaman', () {
    testWidgets('Lanjut maju, Kembali mundur satu, di halaman pertama menutup', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      expect(find.bySemanticsLabel('Halaman 1 dari 4'), findsOneWidget);
      expect(find.textContaining('saya@example.com'), findsOneWidget);
      expect(find.textContaining("Livin' Mandiri"), findsOneWidget);
      await toPage(tester, 2);
      expect(find.text('Google akan memberi peringatan'), findsOneWidget);
      expect(find.textContaining('hanya kalau kamu percaya'), findsOneWidget);
      await tap(tester, 'Lanjut');
      expect(find.text('Izinkan baca Gmail'), findsOneWidget);
      expect(find.textContaining('Tidak bisa mengirim atau menghapus'), findsOneWidget);
      expect(find.bySemanticsLabel('Halaman 3 dari 4'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('Google akan memberi peringatan'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(GuideScreen), findsNothing);
      expect(await marked(), isTrue);
      semantics.dispose();
    });

    for (final page in [1, 2, 3, 4]) {
      testWidgets('Lewati di halaman $page menutup dan tidak terbuka lagi', (tester) async {
        await pump(tester);
        for (var i = 1; i < page; i++) {
          // Halaman 3 baru punya "Lanjut" sesudah tersambung.
          if (i == 3) await tap(tester, 'Hubungkan Gmail');
          await tap(tester, 'Lanjut');
        }
        await tap(tester, 'Lewati');
        expect(find.byType(GuideScreen), findsNothing);
        expect(await marked(), isTrue);
      });
    }

    for (final (code, warning, advanced, go) in [
      ('id', 'Google belum memverifikasi aplikasi ini', 'Lanjutan', 'Buka Tally (tidak aman)'),
      ('in', 'Google belum memverifikasi aplikasi ini', 'Lanjutan', 'Buka Tally (tidak aman)'),
      ('en', 'Google hasn’t verified this app', 'Advanced', 'Go to Tally (unsafe)'),
    ]) {
      testWidgets('bagan peringatan mengikuti bahasa HP: $code', (tester) async {
        await pump(tester, locale: Locale(code));
        await toPage(tester, 2);
        expect(find.text(warning), findsOneWidget);
        expect(find.text(advanced), findsOneWidget);
        expect(find.text(go), findsOneWidget);
        // Padanan teksnya, karena gambarnya dilewati TalkBack.
        expect(find.text('Ketuk “$advanced”, lalu “$go”.'), findsOneWidget);
      });
    }
  });

  group('Hubungkan Gmail', () {
    Future<void> connect(WidgetTester tester) async {
      await pump(tester);
      await toPage(tester, 3);
      await tap(tester, 'Hubungkan Gmail');
    }

    testWidgets('selagi membaca: kemajuan, tombol mati', (tester) async {
      final gate = Completer<void>();
      gmail.gate = gate.future;
      await connect(tester);
      expect(find.text('Membaca email bank…'), findsNWidgets(2));
      expect(tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed, isNull);
      gate.complete();
      await settle(tester);
      expect(find.text('Lanjut'), findsOneWidget);
    });

    testWidgets('berhasil menyebut jumlahnya', (tester) async {
      gmail = FakeGmail(['livin_qris', 'livin_transfer']);
      await connect(tester);
      expect(find.text('2 transaksi ditemukan'), findsOneWidget);
      await tap(tester, 'Lanjut');
      expect(find.text('Biar tercatat sendiri'), findsOneWidget);
    });

    testWidgets('nol: petunjuk notifikasi dan Gmail yang benar', (tester) async {
      await connect(tester);
      expect(find.text('Belum ada email bank yang cocok'), findsOneWidget);
      expect(find.textContaining('pastikan email bank masuk ke saya@example.com'), findsOneWidget);
      expect(find.text('Coba lagi'), findsOneWidget);
      expect(find.text('Lanjut'), findsOneWidget);
    });

    for (final (name, error, message) in [
      (
        'dibatalkan',
        const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
        gmailCancelledMessage,
      ),
      (
        'ditolak Google',
        const GoogleSignInException(
            code: GoogleSignInExceptionCode.unknownError, description: 'access_denied'),
        gmailNotAllowedMessage,
      ),
      (
        'tanpa internet',
        const SocketException('putus'),
        'Tidak bisa terhubung. Periksa internet, lalu coba lagi.',
      ),
    ]) {
      testWidgets('$name: tetap di halaman, bisa coba lagi', (tester) async {
        refusal = error;
        await connect(tester);
        expect(find.text(message), findsOneWidget);
        expect(find.text('Izinkan baca Gmail'), findsOneWidget);
        expect(find.text('Lanjut'), findsNothing);
        refusal = null;
        await tap(tester, 'Coba lagi');
        expect(find.text('Belum ada email bank yang cocok'), findsOneWidget);
      });
    }

    testWidgets('Gmail lain: ganti akun lalu baca lagi', (tester) async {
      gmail.address = 'lain@example.com';
      await connect(tester);
      expect(find.textContaining('Yang tersambung lain@example.com'), findsOneWidget);
      gmail.address = 'saya@example.com';
      await tap(tester, 'Ganti akun Gmail');
      expect(switched, 1);
      expect(find.text('Belum ada email bank yang cocok'), findsOneWidget);
    });

    testWidgets('diminta selagi sinkron otomatis berjalan: menunggu hasilnya', (tester) async {
      await pump(tester);
      await toPage(tester, 3);
      final gate = Completer<void>();
      gmail.gate = gate.future;
      authorized = true;
      unawaited(sync.sync());
      await settle(tester);
      await tap(tester, 'Hubungkan Gmail');
      expect(find.text('Membaca email bank…'), findsNWidgets(2));
      gate.complete();
      await settle(tester);
      expect(find.text('Belum ada email bank yang cocok'), findsOneWidget);
    });
  });

  group('sinkron otomatis', () {
    Future<void> lastPage(WidgetTester tester) async {
      await pump(tester);
      await toPage(tester, 3);
      await tap(tester, 'Hubungkan Gmail');
      await tap(tester, 'Lanjut');
    }

    testWidgets('satu sakelar menyalakan sinkron dan notifikasi, lalu auto-start',
        (tester) async {
      await lastPage(tester);
      expect(find.text('Buka pengaturan auto-start'), findsNothing);
      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(background.enabled, isTrue);
      expect(notifier.asked, 1);
      await tap(tester, 'Buka pengaturan auto-start');
      expect(notifier.autoStart, 1);
      await tap(tester, 'Selesai');
      expect(find.byType(GuideScreen), findsNothing);
      expect(background.offer, isFalse);
      expect(await marked(), isTrue);
    });

    testWidgets('Selesai tanpa menyalakan: kartu Ringkasan tidak bertanya lagi', (tester) async {
      await lastPage(tester);
      await tap(tester, 'Selesai');
      expect(background.enabled, isFalse);
      await background.syncedByHand();
      expect(background.offer, isFalse);
    });
  });

  testWidgets('ketuk ganda Selesai hanya menutup panduan', (tester) async {
    await pump(tester);
    for (var i = 0; i < 3; i++) {
      await tap(tester, 'Lanjut');
      if (i == 1) await tap(tester, 'Hubungkan Gmail');
    }
    // Dua ketukan sebelum catatan di HP selesai ditulis.
    final done = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Selesai'))
        .onPressed!;
    done();
    done();
    await settle(tester);
    expect(find.byType(GuideScreen), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keluar akun menutup panduan', (tester) async {
    await pump(tester);
    signedIn.value = false;
    await settle(tester);
    expect(find.byType(GuideScreen), findsNothing);
    expect(find.text('layar masuk'), findsOneWidget);
  });

  testWidgets('tombol di keadaan kosong dan di Pengaturan', (tester) async {
    SharedPreferences.setMockInitialValues({_done: true});
    await pump(tester);
    await tap(tester, 'Panduan memulai');
    expect(find.text(_first), findsOneWidget);
    await tap(tester, 'Lewati');

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    await tester.ensureVisible(find.text('Panduan memulai'));
    await tap(tester, 'Panduan memulai');
    expect(find.text(_first), findsOneWidget);
  });

  testWidgets('tombol keadaan kosong hilang sesudah pernah sinkron', (tester) async {
    repo.synced = DateTime.utc(2026, 12, 1);
    await pump(tester);
    expect(find.text('Belum ada transaksi'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('Panduan memulai'), findsNothing);
  });

  testWidgets('tidak menimpa tab lain', (tester) async {
    final history = Completer<void>();
    ledger.gate = history;
    await pump(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    history.complete();
    await settle(tester);
    expect(find.byType(GuideScreen), findsNothing);
  });

  group('tata letak', () {
    for (final height in [640.0, 820.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final dark in [false, true]) {
          for (final nav in [0.0, 48.0]) {
            testWidgets('360x$height huruf $scale gelap $dark bilah $nav', (tester) async {
              gmail = FakeGmail(['livin_qris']);
              await pump(tester,
                  size: Size(360, height),
                  textScale: scale,
                  navBar: nav,
                  theme: dark ? AppTheme.dark() : AppTheme.light());
              Future<void> check() async {
                expect(tester.takeException(), isNull);
                // Ujung isi bisa digulir sampai di atas tombol bawah.
                final scroll = find.byType(Scrollable).last;
                final position = tester.state<ScrollableState>(scroll).position;
                position.jumpTo(position.maxScrollExtent);
                await tester.pump();
                expect(tester.takeException(), isNull);
                final button = tester.getRect(find.byType(FilledButton).last);
                expect(button.bottom, lessThanOrEqualTo(height - nav - 16));
              }

              await check();
              await tap(tester, 'Lanjut');
              await check();
              await tap(tester, 'Lanjut');
              await check();
              await tap(tester, 'Hubungkan Gmail');
              await check();
              await tap(tester, 'Lanjut');
              await tester.ensureVisible(find.byType(Switch));
              await tester.tap(find.byType(Switch));
              await settle(tester);
              await check();
            });
          }
        }
      }
    }
  });
}
