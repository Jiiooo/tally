import 'dart:async';

import 'package:expense_tracker/core/state_views.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/manual/manual_form_sheet.dart';
import 'package:expense_tracker/features/review/review_screen.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/features/transactions/transaction_detail_sheet.dart';
import 'package:expense_tracker/features/transactions/transactions_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

const failure = ParseFailure(
    id: 'f1',
    gmailMessageId: 'g1',
    sender: 'wondr@bni.co.id',
    subject: 'Transfer berhasil!');

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  late FakeLedger repo;
  late LedgerController ledger;

  setUp(() {
    repo = FakeLedger(failures: [failure]);
    ledger = LedgerController(repo, now: () => fakeNow);
  });

  Future<void> pump(WidgetTester tester, Widget home, {bool load = true, ThemeData? theme}) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sync = FakeRepo();
    if (load) unawaited(ledger.load());
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: ledger),
        ChangeNotifierProvider(
          create: (_) => SyncController(
            repository: sync,
            userEmail: 'saya@example.com',
            service: SyncService(
                repository: sync, connect: ({bool interactive = true}) async => FakeGmail([])),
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
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  final screens = <String, (Widget, String)>{
    'Ringkasan': (const DashboardScreen(), 'Belum ada transaksi'),
    'Transaksi': (const TransactionsScreen(), 'Belum ada transaksi'),
    'Perlu dicek': (const ReviewScreen(), 'Semuanya beres'),
  };

  for (final MapEntry(key: name, value: (screen, emptyTitle)) in screens.entries) {
    group(name, () {
      testWidgets('memuat', (tester) async {
        repo.gate = Completer();
        await pump(tester, screen);
        expect(find.byType(SkeletonList), findsOneWidget);
        repo.gate!.complete();
        await tester.pumpAndSettle();
        expect(find.byType(SkeletonList), findsNothing);
      });

      testWidgets('kosong', (tester) async {
        repo
          ..items = []
          ..failures = [];
        await pump(tester, screen);
        expect(find.text(emptyTitle), findsOneWidget);
      });

      testWidgets('error: pesan tetap tanpa teks exception, bisa coba lagi', (tester) async {
        repo.readError = StateError('rahasia-internal');
        await pump(tester, screen);
        expect(find.text('Data belum termuat'), findsOneWidget);
        expect(find.textContaining('rahasia'), findsNothing);
        repo.readError = null;
        await tester.tap(find.text('Coba lagi'));
        await tester.pumpAndSettle();
        expect(find.text('Data belum termuat'), findsNothing);
      });
    });
  }

  testWidgets('Ringkasan: total, perbandingan, kategori, ganti bulan', (tester) async {
    await pump(tester, const DashboardScreen());
    expect(find.text('Rp 137.000'), findsOneWidget);
    expect(find.text('Belum ada pembanding dari periode yang sama bulan lalu'), findsOneWidget);
    expect(find.text('Rp 100.000'), findsOneWidget);
    expect(find.text('Tertinggi Rp 100.000 pada tanggal 14.'), findsOneWidget);
    await tester.tap(find.byTooltip('Bulan sebelumnya'));
    await tester.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('Belum ada pembanding dari Oktober'), findsOneWidget);
  });

  testWidgets('teks 1.3x di layar sempit: semua layar dan lembar tanpa overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    repo.failures = [
      const ParseFailure(
          id: 'f1',
          gmailMessageId: 'g1',
          sender: 'wondr@bni.co.id',
          subject: 'Transaksi contoh yang subjeknya cukup panjang sekali'),
    ];
    Future<void> narrow(Widget screen) async {
      await pump(tester, screen, theme: AppTheme.dark());
      tester.view.physicalSize = const Size(360, 640);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$screen');
    }

    await narrow(const ReviewScreen());
    await narrow(const SettingsScreen());
    await narrow(const TransactionsScreen());

    await tester.ensureVisible(find.text('Warung Contoh'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warung Contoh'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'detail');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.drag(find.text('Warung Contoh'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'pilih kategori');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Gulir ke atas agar tombol tambah muncul lagi.
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Input Manual'));
    await tester.pumpAndSettle();
    expect(find.text('Tambah pengeluaran'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'form');
  });

  testWidgets('Ringkasan tema gelap dengan teks 1.3x tidak overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, const DashboardScreen(), theme: AppTheme.dark());
    expect(tester.takeException(), isNull);
  });

  testWidgets('Transaksi: grup hari, internal, refund, filter dan pencarian', (tester) async {
    await pump(tester, const TransactionsScreen());
    expect(find.text('Hari ini · Sel, 15 Des'), findsOneWidget);
    expect(find.text('Transfer sendiri'), findsOneWidget);
    expect(find.text('+ Rp 20.000'), findsOneWidget);
    expect(find.text('Kedai Lama'), findsNothing); // bulan lain

    await tester.enterText(find.byType(TextField), 'warung');
    await tester.pump();
    expect(find.text('Warung Contoh'), findsOneWidget);
    expect(find.text('Toko Rekaan'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    await tester.tap(find.text('Semua bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'blu'));
    await tester.pumpAndSettle();
    expect(find.text('Toko Rekaan'), findsNWidgets(2));
    expect(find.text('Warung Contoh'), findsNothing);

    await tester.ensureVisible(find.text('Semua kategori'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Semua kategori'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Makan & Minum'));
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada yang cocok'), findsOneWidget);
  });

  Future<void> openDetail(WidgetTester tester, String merchant) async {
    await pump(tester, const TransactionsScreen());
    await tester.tap(find.text(merchant).first);
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailSheet), findsOneWidget);
  }

  testWidgets('Detail: kategori, catatan, internal, aturan merchant', (tester) async {
    await openDetail(tester, 'Warung Contoh');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Belanja'));
    await tester.pump();
    await tester.tap(find.text('Selalu kategorikan Warung Contoh sebagai Belanja'));
    await tester.enterText(find.widgetWithText(TextField, 'Catatan'), 'makan siang');
    await tester.tap(find.text('Transfer ke rekening sendiri'));
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(repo.calls,
        ['update 1 shop makan siang manual', 'internal 1 true', 'rule Warung Contoh shop']);
    expect(find.byType(TransactionDetailSheet), findsNothing);
  });

  testWidgets('Detail: internal tidak disentuh bila tak diubah; gagal tetap terbuka',
      (tester) async {
    await openDetail(tester, 'Warung Contoh');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['update 1 food null']);

    await tester.tap(find.text('Warung Contoh'));
    await tester.pumpAndSettle();
    repo.writeError = StateError('rahasia-internal');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Belum tersimpan.'), findsOneWidget);
    expect(find.textContaining('rahasia'), findsNothing);
    expect(find.byType(TransactionDetailSheet), findsOneWidget);
  });

  testWidgets('Perlu dicek: tandai selesai', (tester) async {
    await pump(tester, const ReviewScreen());
    expect(find.text('Transfer berhasil!'), findsOneWidget);
    await tester.tap(find.text('Tandai selesai'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['resolve f1']);
    expect(find.text('Semuanya beres'), findsOneWidget);
    await tester.tap(find.text('Urungkan'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['resolve f1', 'reopen f1']);
  });

  testWidgets('Perlu dicek: catat manual mengisi awal dan menutup kegagalan', (tester) async {
    await pump(tester, const ReviewScreen());
    await tester.tap(find.text('Catat manual'));
    await tester.pumpAndSettle();
    expect(find.text('Dari email: Transfer berhasil!'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('amount')), '25.000');
    await tester.pump();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['manual', 'resolve f1']);
    expect(repo.added.single.bank.name, 'bni');
    expect(repo.added.single.amount, 25000);
    expect(repo.added.single.gmailMessageId, 'g1');
  });

  testWidgets('Tambah manual: nominal harus lebih dari 0; gagal simpan tetap terbuka',
      (tester) async {
    await pump(tester, const TransactionsScreen());
    await tester.tap(find.byTooltip('Tambah transaksi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Input Manual'));
    await tester.pumpAndSettle();
    FilledButton button() => tester.widget(find.widgetWithText(FilledButton, 'Simpan'));
    expect(button().onPressed, isNull);
    await tester.enterText(find.byKey(const Key('amount')), '0');
    await tester.pump();
    expect(find.text('Isi angka lebih dari 0.'), findsOneWidget);
    expect(button().onPressed, isNull);

    repo.writeError = StateError('x');
    await tester.enterText(find.byKey(const Key('amount')), '15000');
    await tester.enterText(find.byKey(const Key('merchant')), 'Kios Fiktif');
    await tester.pump();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Belum tersimpan.'), findsOneWidget);
    expect(find.byType(ManualFormSheet), findsOneWidget);

    repo.writeError = null;
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(repo.added.single.merchant, 'Kios Fiktif');
    expect(find.byType(ManualFormSheet), findsNothing);
  });

  testWidgets('Tambah manual: titik desimal dan waktu depan ditolak', (tester) async {
    await pump(tester, const TransactionsScreen());
    await tester.tap(find.byTooltip('Tambah transaksi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Input Manual'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '12.50');
    await tester.pump();
    expect(find.text('Titik hanya untuk ribuan; desimal pakai koma.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Simpan')).onPressed,
        isNull);
  });

  testWidgets('Tambah manual: email bertanggal depan tidak bisa disimpan', (tester) async {
    repo.failures = [
      ParseFailure(
          id: 'f2',
          gmailMessageId: 'g2',
          sender: 'wondr@bni.co.id',
          subject: 'Transfer berhasil!',
          receivedAt: DateTime(2026, 12, 16))
    ];
    await pump(tester, const ReviewScreen());
    await tester.tap(find.text('Catat manual'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '1000');
    await tester.pump();
    expect(find.text('Waktu tidak boleh di masa depan.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Simpan')).onPressed,
        isNull);
  });

  // Regression: ISSUE-001 — input jam 13-23 ditolak bila perangkat berformat 12 jam
  // Found by /qa on 2026-12-16
  testWidgets('Tambah manual: jam 15 bisa diketik di perangkat berformat 12 jam',
      (tester) async {
    await pump(tester, Scaffold(body: ManualFormSheet(ledger: ledger)));
    await tester.tap(find.byIcon(Icons.schedule));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)).first, '15');
    await tester.tap(find.text('OKE'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('15:00'), findsOneWidget);
  });

  testWidgets('Detail: merchant pendek tidak bisa jadi aturan', (tester) async {
    repo.items = [txn('s', 1000, DateTime(2026, 12, 15), merchant: 'BCA')];
    await openDetail(tester, 'BCA');
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).onChanged, isNull);
  });

  testWidgets('Pengaturan: akun tampil; keluar minta konfirmasi', (tester) async {
    var out = 0;
    await pump(tester, SettingsScreen(onSignOut: () async => out++), load: false);
    expect(find.text('saya@example.com'), findsOneWidget);
    await tester.tap(find.text('Keluar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(out, 0);
    await tester.tap(find.text('Keluar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Keluar'));
    await tester.pumpAndSettle();
    expect(out, 1);
  });

  group('hapus transaksi', () {
    testWidgets('email: tidak ada aksi hapus', (tester) async {
      repo.items = [txn('e', 37000, fakeNow, merchant: 'Warung Contoh')];
      await pump(tester, const TransactionsScreen());
      await tester.tap(find.text('Warung Contoh'));
      await tester.pumpAndSettle();
      expect(find.byType(TransactionDetailSheet), findsOneWidget);
      expect(find.text('Hapus transaksi'), findsNothing);
    });

    testWidgets('manual: konfirmasi, batal, hapus, urungkan', (tester) async {
      repo.items = [txn('m', 37000, fakeNow, merchant: 'Zzqa uji', manual: true)];
      await pump(tester, const TransactionsScreen());

      Future<void> askDelete() async {
        await tester.tap(find.text('Zzqa uji'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus transaksi'));
        await tester.pumpAndSettle();
      }

      await askDelete();
      expect(find.textContaining(RegExp(r'Zzqa uji, Rp.*37\.000')), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      await tester.tap(find.text('Hapus transaksi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();
      expect(find.text('Zzqa uji'), findsNothing);
      await tester.tap(find.text('Urungkan'));
      await tester.pumpAndSettle();
      expect(find.text('Zzqa uji'), findsOneWidget);
      expect(repo.calls, isEmpty);

      await askDelete();
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();
      await tester.pump(LedgerController.undoWindow);
      await tester.pumpAndSettle();
      expect(repo.calls, ['delete m']);
      expect(find.text('Urungkan'), findsNothing, reason: 'snackbar hilang sendiri');
    });
  });
}
