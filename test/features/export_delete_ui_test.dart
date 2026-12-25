import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:expense_tracker/auth/account_deletion.dart';
import 'package:expense_tracker/auth/auth_provider.dart';
import 'package:expense_tracker/auth/login_screen.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/export/export_sheet.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:tally_files/tally_files.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeRepo;

void main() {
  // Berkas tersendiri: font asli mengubah ukuran teks untuk seluruh isolate tes.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id_ID');
    for (final (family, file) in const [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Bricolage Grotesque', 'assets/fonts/BricolageGrotesque.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
  });

  final boundary = GlobalKey();
  late FakeLedger repo;
  final saves = <({String name, String mimeType, Uint8List bytes})>[];
  Future<bool> Function() answer = () async => true;
  var deletes = 0;
  String? deleteAnswer;

  setUp(() {
    repo = FakeLedger();
    saves.clear();
    answer = () async => true;
    deletes = 0;
    deleteAnswer = null;
  });

  Future<bool> save({required String name, required String mimeType, required Uint8List bytes}) {
    saves.add((name: name, mimeType: mimeType, bytes: bytes));
    return answer();
  }

  Future<void> show(
    WidgetTester tester, {
    Widget? home,
    ThemeData? theme,
    Size size = const Size(360, 800),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final ledger = LedgerController(repo, now: () => fakeNow);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ledger),
          ChangeNotifierProvider(
            create: (_) => SyncController(repository: FakeRepo(), userEmail: 'saya@example.com'),
          ),
        ],
        child: RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme ?? AppTheme.dark(),
            home:
                home ??
                SettingsScreen(
                  saveFile: save,
                  onDeleteAccount: () async {
                    deletes++;
                    return deleteAnswer;
                  },
                ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  group('ekspor', () {
    Future<void> choose(WidgetTester tester, String period) async {
      await show(tester);
      await tapText(tester, 'Ekspor ke CSV');
      await tester.tap(find.text(period));
      await tester.pumpAndSettle();
    }

    testWidgets('menyimpan CSV dan menyebut jumlahnya', (tester) async {
      await choose(tester, 'Semua');
      expect((saves.single.name, saves.single.mimeType), ('tally-semua.csv', 'text/csv'));
      expect(saves.single.bytes.take(3), [0xEF, 0xBB, 0xBF]);
      expect(find.text('5 transaksi disimpan ke CSV.'), findsOneWidget);
      expect(find.text('Bulan ini'), findsNothing);
    });

    testWidgets('dibatalkan: diam, lembar tetap terbuka', (tester) async {
      answer = () async => false;
      await choose(tester, 'Semua');
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Bulan ini'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('periode kosong: pemilih berkas tidak dibuka', (tester) async {
      repo = FakeLedger(items: [txn('a', 1000, DateTime(2020))]);
      await choose(tester, 'Bulan ini');
      expect(find.text(exportEmptyMessage), findsOneWidget);
      expect(saves, isEmpty);
    });

    for (final (code, message) in const [
      ('write_failed', 'Berkas gagal disimpan. Coba lagi, atau pilih tempat lain.'),
      ('busy', 'Pemilih berkas masih terbuka. Selesaikan dulu.'),
      ('no_picker', 'HP ini tidak punya aplikasi untuk memilih tempat menyimpan.'),
    ]) {
      testWidgets('gagal $code: pesan jelas', (tester) async {
        answer = () async => throw PlatformException(code: code);
        await choose(tester, 'Semua');
        expect(find.text(message), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    testWidgets('gagal membaca data: pesan, tanpa pemilih', (tester) async {
      repo.readError = TimeoutException('x');
      await choose(tester, 'Semua');
      expect(find.textContaining('Tidak bisa terhubung'), findsOneWidget);
      expect(saves, isEmpty);
    });

    testWidgets('selagi memuat: progres, tombol mati; ditutup: pemilih tidak muncul', (
      tester,
    ) async {
      await show(tester);
      await tapText(tester, 'Ekspor ke CSV');
      repo.gate = Completer<void>();
      await tester.tap(find.text('Semua'));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Bulan ini')).enabled,
        isFalse,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(seconds: 1));
      repo.gate!.complete();
      await tester.pumpAndSettle();
      expect(saves, isEmpty);
      expect(find.text('Data'), findsOneWidget);
    });
  });

  group('hapus akun', () {
    Finder button() => find.widgetWithText(FilledButton, 'Hapus akun selamanya');
    bool enabled(WidgetTester tester) => tester.widget<FilledButton>(button()).enabled;

    Future<void> open(WidgetTester tester, {Size size = const Size(360, 800)}) async {
      await show(tester, size: size);
      await tapText(tester, 'Hapus akun');
    }

    Future<void> type(WidgetTester tester, String word) async {
      await tester.enterText(find.byType(TextField), word);
      await tester.pump();
      await tester.ensureVisible(button());
      await tester.pumpAndSettle();
    }

    testWidgets('menyebut email dan akibatnya; tombol mati sampai HAPUS diketik', (tester) async {
      await open(tester, size: const Size(360, 1000));
      expect(find.text('saya@example.com'), findsOneWidget);
      for (final word in ['transaksi', 'kategori', 'aturan', 'anggaran', 'akun']) {
        expect(find.textContaining(word), findsWidgets);
      }
      expect(find.text('Tidak bisa dibatalkan.'), findsOneWidget);
      expect(find.text('Email bank di Gmail tidak disentuh.'), findsOneWidget);
      expect(enabled(tester), isFalse);
      for (final wrong in ['hapus', 'HAPU', 'HAPUSS']) {
        await type(tester, wrong);
        expect(enabled(tester), isFalse, reason: wrong);
      }
      await type(tester, 'HAPUS');
      expect(enabled(tester), isTrue);
      expect(deletes, 0);
    });

    testWidgets('gagal: tetap di layar dengan pesannya', (tester) async {
      deleteAnswer = deleteUnknownMessage;
      await open(tester);
      await type(tester, 'HAPUS');
      await tester.tap(button());
      await tester.pumpAndSettle();
      expect(find.text(deleteUnknownMessage), findsOneWidget);
      expect((deletes, enabled(tester)), (1, true));
    });

    testWidgets('berhasil: layar ditutup', (tester) async {
      await open(tester);
      await type(tester, 'HAPUS');
      await tester.tap(button());
      await tester.pumpAndSettle();
      expect((deletes, find.byType(TextField).evaluate().length), (1, 0));
    });

    testWidgets('Ekspor dulu membuka ekspor yang sama', (tester) async {
      await open(tester);
      await tapText(tester, 'Ekspor dulu');
      await tester.tap(find.text('Semua'));
      await tester.pumpAndSettle();
      expect(saves.single.name, 'tally-semua.csv');
      expect(find.text('Akun yang dihapus'), findsOneWidget);
    });
  });

  test('kanal tally/files: argumen dikirim, batal = false', () async {
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(TallyFiles.channel, (call) async {
      calls.add(call);
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(TallyFiles.channel, null));
    final saved = await TallyFiles.save(
      name: 'a.csv',
      mimeType: 'text/csv',
      bytes: Uint8List.fromList([1]),
    );
    expect(saved, isFalse);
    expect((calls.single.method, calls.single.arguments['name']), ('save', 'a.csv'));
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('360dp, teks ${scale}x: tanpa overflow, target 48dp, gambar layar', (tester) async {
      Future<void> shot(String name) async {
        // Berkas terlacak hanya ditulis ulang atas permintaan.
        if (scale != 1.0 || Platform.environment['TALLY_SHOTS'] != '1') return;
        final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await render.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('docs/screenshots/export-delete/$name.png');
          await file.create(recursive: true);
          await file.writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      void tall48(Finder finder) =>
          expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));

      for (final (mode, theme) in [('gelap', AppTheme.dark()), ('terang', AppTheme.light())]) {
        await show(tester, theme: theme, scale: scale, size: const Size(360, 1100));
        // Diperiksa sebelum digulir: di atas layar, panelnya dibuang daftar.
        tall48(find.widgetWithText(TextButton, 'Hapus akun'));
        await tester.scrollUntilVisible(
          find.text('Ekspor ke CSV'),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        tall48(find.widgetWithText(OutlinedButton, 'Ekspor ke CSV'));
        await shot('pengaturan-$mode');

        await tester.tap(find.text('Ekspor ke CSV'));
        await tester.pumpAndSettle();
        tall48(find.widgetWithText(OutlinedButton, 'Semua'));
        expect(tester.takeException(), isNull);
        await shot('ekspor-$mode');

        await show(tester, theme: theme, scale: scale);
        await tapText(tester, 'Hapus akun');
        await tester.enterText(find.byType(TextField), 'HAPUS');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await shot('hapus-$mode');

        await show(
          tester,
          theme: theme,
          scale: scale,
          home: ChangeNotifierProvider<AuthProvider>.value(
            value: _NoticeAuth(),
            child: const LoginScreen(),
          ),
        );
        expect(find.text(accountDeletedMessage), findsOneWidget);
        await tester.runAsync(
          () => precacheImage(
            const AssetImage('assets/images/google_g.png'),
            tester.element(find.byType(LoginScreen)),
          ),
        );
        await tester.pumpAndSettle();
        await shot('login-$mode');
      }
    });
  }
}

class _NoticeAuth extends ChangeNotifier implements AuthProvider {
  @override
  String? get notice => accountDeletedMessage;

  @override
  bool get isLoading => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
