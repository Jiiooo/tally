import 'dart:async';
import 'dart:convert';

import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/csv_export.dart';
import 'package:expense_tracker/data/csv_import.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/import/import_sheet.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeRepo;

/// Semua data fiktif.
class _Sync extends SyncController {
  _Sync(FakeRepo repo) : super(repository: repo, userEmail: 'saya@example.com');

  void setBusy(bool value) {
    busy = value;
    notifyListeners();
  }
}

const _other = Category(id: 'other', name: 'Lainnya', systemKey: 'other');

/// Sepuluh baris: 5 yang sudah ada, 3 baru, sisanya diatur pemanggil.
Uint8List _file({int added = 3, bool broken = false}) {
  final rows = [
    ...sampleTransactions(),
    for (var i = 0; i < added; i++)
      txn('n$i', 7000.0 + i, DateTime(2026, 12, 2 + i % 3, 9, i % 60), categoryId: 'hobi'),
  ];
  var text = utf8.decode(
    buildCsv(rows, const [food, shop, Category(id: 'hobi', name: 'Hobi')]),
  );
  if (broken) text = '${text}rusak\r\n';
  return utf8.encode(text);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id_ID');
    for (final (family, file) in const [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Bricolage Grotesque', 'assets/fonts/BricolageGrotesque.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
  });

  late FakeLedger repo;
  late FakeRepo syncRepo;
  late _Sync sync;
  late LedgerController ledger;
  late Future<Uint8List?> Function() answer;
  var picks = 0;

  setUp(() {
    repo = FakeLedger()..cats = const [food, shop, _other];
    syncRepo = FakeRepo()..synced = DateTime.utc(2026, 12, 15);
    sync = _Sync(syncRepo);
    ledger = LedgerController(repo, now: () => fakeNow);
    answer = () async => _file();
    picks = 0;
  });

  Future<void> show(
    WidgetTester tester, {
    ThemeData? theme,
    Size size = const Size(360, 800),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LedgerController>.value(value: ledger),
          ChangeNotifierProvider<SyncController>.value(value: sync),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.dark(),
          home: SettingsScreen(
            openFile: () {
              picks++;
              return answer();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Selagi ada bilah kemajuan, `pumpAndSettle` tidak pernah selesai.
  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text('Impor dari CSV'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Impor dari CSV'));
    await frames(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await frames(tester);
    await tester.tap(find.text(text));
    await frames(tester);
  }

  testWidgets('pratinjau, tambahkan, lalu batalkan', (tester) async {
    answer = () async => _file(broken: true);
    await show(tester);
    await start(tester);
    expect(find.text('3 transaksi akan ditambahkan'), findsOneWidget);
    expect(find.text('5 sudah ada di Tally, dilewati'), findsOneWidget);
    expect(find.text('1 baris tidak terbaca, dilewati'), findsOneWidget);
    expect(find.text('Kategori baru: Hobi'), findsOneWidget);
    expect(find.text('Dari 2 Des 2026 sampai 4 Des 2026'), findsOneWidget);
    expect(repo.calls, isEmpty);
    await tap(tester, 'Tambahkan');
    expect(find.text('3 transaksi ditambahkan'), findsOneWidget);
    expect(repo.items, hasLength(8));
    await tap(tester, 'Batalkan impor');
    expect(
      find.text('Impor dibatalkan. 3 transaksi dihapus lagi. Kategori baru tetap ada.'),
      findsOneWidget,
    );
    expect(repo.items, hasLength(5));
    await tap(tester, 'Selesai');
    expect(find.text('Batalkan impor'), findsNothing);
  });

  testWidgets('berkas yang sama lagi: tidak ada yang ditambahkan', (tester) async {
    answer = () async => _file(added: 0);
    await show(tester);
    await start(tester);
    expect(find.text(importAllPresentMessage), findsOneWidget);
    expect(find.text('Tambahkan'), findsNothing);
    await tap(tester, 'Selesai');
    expect(find.text(importAllPresentMessage), findsNothing);
  });

  testWidgets('pemilih dibatalkan: lembar ikut tertutup', (tester) async {
    answer = () async => null;
    await show(tester);
    await start(tester);
    await tester.pumpAndSettle();
    expect(find.text('Membaca berkas…'), findsNothing);
  });

  for (final (name, error, message) in [
    ('too_large', PlatformException(code: 'too_large'), fileTooLargeMessage),
    (
      'read_failed',
      PlatformException(code: 'read_failed', message: 'rahasia'),
      'Berkas gagal dibaca. Coba lagi, atau pindahkan berkasnya ke folder Unduhan.',
    ),
    (
      'busy',
      PlatformException(code: 'busy'),
      'Pemilih berkas masih terbuka. Selesaikan dulu.',
    ),
    (
      'no_picker',
      PlatformException(code: 'no_picker'),
      'HP ini tidak punya aplikasi untuk memilih berkas.',
    ),
  ]) {
    testWidgets('gagal $name: kalimat tetap', (tester) async {
      answer = () async => throw error;
      await show(tester);
      await start(tester);
      expect(find.text(message), findsOneWidget);
      expect(find.textContaining('rahasia'), findsNothing);
    });
  }

  testWidgets('berkas lain: ditolak', (tester) async {
    answer = () async => utf8.encode('a,b\n1,2\n');
    await show(tester);
    await start(tester);
    expect(find.text(notTallyFileMessage), findsOneWidget);
  });

  testWidgets('belum pernah sinkron: ditanya dulu, lalu bisa lanjut', (tester) async {
    syncRepo.synced = null;
    await show(tester);
    await start(tester);
    expect(find.text(importNeverReadMessage), findsOneWidget);
    expect(picks, 0);
    await tap(tester, 'Lanjut tanpa sinkron');
    expect(picks, 1);
    await tap(tester, 'Tambahkan');
    expect(find.text('3 transaksi ditambahkan'), findsOneWidget);
  });

  testWidgets('belum pernah sinkron: batal tidak membuka pemilih', (tester) async {
    syncRepo.synced = null;
    await show(tester);
    await start(tester);
    await tap(tester, 'Batal');
    expect(find.text(importNeverReadMessage), findsNothing);
    expect(picks, 0);
    expect(repo.calls, isEmpty);
  });

  testWidgets('sinkron berjalan: menunggu, lalu lanjut sendiri', (tester) async {
    await show(tester);
    sync.setBusy(true);
    await start(tester);
    expect(find.text(importWaitMessage), findsOneWidget);
    expect(find.text('Tambahkan'), findsNothing);
    sync.setBusy(false);
    await frames(tester);
    expect(find.text('3 transaksi akan ditambahkan'), findsOneWidget);
    // Juga bila sinkron mulai sesudah pratinjau tampil.
    sync.setBusy(true);
    await tap(tester, 'Tambahkan');
    expect(find.text(importWaitMessage), findsOneWidget);
    expect(repo.calls, isEmpty);
    sync.setBusy(false);
    await frames(tester);
    expect(find.text('3 transaksi ditambahkan'), findsOneWidget);
  });

  testWidgets('selagi menyimpan lembar tidak bisa ditutup', (tester) async {
    repo.importGate = Completer<void>();
    await show(tester);
    await start(tester);
    await tap(tester, 'Tambahkan');
    expect(find.text('Menyimpan transaksi…'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await frames(tester);
    await tester.tapAt(const Offset(10, 10));
    await frames(tester);
    await tester.drag(find.text('Menyimpan transaksi…'), const Offset(0, 500));
    await frames(tester);
    expect(find.text('Menyimpan transaksi…'), findsOneWidget);
    repo.importGate!.complete();
    await frames(tester);
    expect(find.text('3 transaksi ditambahkan'), findsOneWidget);
  });

  testWidgets('gagal sebagian: kalimat jumlah, coba lagi menambah sisanya', (tester) async {
    answer = () async => _file(added: 250);
    repo.failImportBatch = 2;
    await show(tester);
    await start(tester);
    await tap(tester, 'Tambahkan');
    expect(
      find.text('200 dari 250 transaksi masuk. Coba lagi untuk sisanya.'),
      findsOneWidget,
    );
    repo.failImportBatch = 0;
    await tap(tester, 'Coba lagi');
    expect(find.text('250 transaksi ditambahkan'), findsOneWidget);
    await tap(tester, 'Batalkan impor');
    expect(repo.items, hasLength(5));
  });

  testWidgets('batalkan gagal: coba lagi menghapus, bukan mengimpor lagi', (tester) async {
    await show(tester);
    await start(tester);
    await tap(tester, 'Tambahkan');
    repo.writeError = StateError('x');
    await tap(tester, 'Batalkan impor');
    expect(find.textContaining('Belum semua terhapus'), findsOneWidget);
    expect(find.text('Batalkan impor'), findsNothing);
    repo.writeError = null;
    await tap(tester, 'Coba lagi');
    expect(find.textContaining('3 transaksi dihapus lagi'), findsOneWidget);
    expect(repo.items, hasLength(5));
    expect(repo.importBatches, hasLength(1));
  });

  testWidgets('keluar akun sebelum menambahkan: tidak ada tulisan', (tester) async {
    await show(tester);
    await start(tester);
    ledger.dispose();
    await tap(tester, 'Tambahkan');
    expect(find.textContaining('sudah keluar'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  for (final (name, theme) in [('gelap', AppTheme.dark()), ('terang', AppTheme.light())]) {
    testWidgets('360x640 huruf 2x, $name: tanpa luapan, tombol 48dp', (tester) async {
      answer = () async => _file(broken: true);
      await show(tester, theme: theme, size: const Size(360, 640), scale: 2);
      await start(tester);
      expect(tester.takeException(), isNull);
      for (final button in ['Tambahkan', 'Batal']) {
        await tester.ensureVisible(find.text(button));
        final finder = find.ancestor(
          of: find.text(button),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        );
        expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));
      }
      await tap(tester, 'Tambahkan');
      expect(tester.takeException(), isNull);
      await tap(tester, 'Batalkan impor');
      expect(tester.takeException(), isNull);
    });
  }
}
