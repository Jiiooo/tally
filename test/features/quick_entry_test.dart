import 'dart:async';

import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/manual/manual_form_sheet.dart';
import 'package:expense_tracker/features/manual/source_picker.dart';
import 'package:expense_tracker/features/quick_entry/quick_services.dart';
import 'package:expense_tracker/features/quick_entry/receipt_flow.dart';
import 'package:expense_tracker/features/quick_entry/voice_flow.dart';
import 'package:expense_tracker/features/transactions/transactions_screen.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/quick_entry/quick_text_parser.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

class FakeSpeech implements SpeechPort {
  FakeSpeech({
    this.issue,
    this.words,
    this.errorCode,
    this.listenThrows = false,
    this.stopThrows = false,
  });

  final bool listenThrows;
  final bool stopThrows;

  final SpeechIssue? issue;
  final String? words;
  String? errorCode;
  int listens = 0;
  bool stopped = false;
  bool cancelled = false;

  late void Function(String, bool) onError;
  late void Function() onStopped;
  late void Function(String, bool) onResult;

  @override
  Future<SpeechIssue?> prepare({
    required void Function(String, bool) onError,
    required void Function() onStopped,
  }) async {
    this.onError = onError;
    this.onStopped = onStopped;
    return issue;
  }

  @override
  Future<void> listen({required void Function(String, bool) onResult}) async {
    this.onResult = onResult;
    listens++;
    if (listenThrows) throw PlatformException(code: 'listen_failed');
    if (errorCode != null) onError(errorCode!, true);
    if (words != null) onResult(words!, true);
  }

  @override
  Future<void> stop() async {
    stopped = true;
    if (stopThrows) throw PlatformException(code: 'stop_failed');
  }

  @override
  Future<void> cancel() async => cancelled = true;
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));
  tearDown(() => QuickServices.override = null);

  late FakeLedger repo;
  late LedgerController ledger;

  setUp(() {
    repo = FakeLedger();
    ledger = LedgerController(repo, now: () => fakeNow);
  });

  Future<void> pump(WidgetTester tester, Widget home, {ThemeData? theme}) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sync = FakeRepo();
    await ledger.load();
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
        child: MaterialApp(
          theme: theme ?? AppTheme.dark(),
          locale: const Locale('id', 'ID'),
          supportedLocales: const [Locale('id', 'ID')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: home,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Tambah transaksi'));
    await tester.pumpAndSettle();
  }

  group('menu tombol +', () {
    testWidgets('tiga pilihan, tombol berubah jadi tutup, tanpa overflow', (tester) async {
      await pump(tester, const TransactionsScreen());
      await openMenu(tester);
      for (final label in ['Catat Suara', 'Foto Struk', 'Input Manual']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byTooltip('Tutup menu'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tiap pilihan berukuran minimal 48dp', (tester) async {
      await pump(tester, const TransactionsScreen());
      await openMenu(tester);
      for (final label in ['Catat Suara', 'Foto Struk', 'Input Manual']) {
        final box = tester.getRect(
          find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first,
        );
        expect(box.height, greaterThanOrEqualTo(48), reason: label);
      }
    });

    testWidgets('label TalkBack ada untuk tiap pilihan', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, const TransactionsScreen());
      await openMenu(tester);
      for (final label in ['Catat Suara', 'Foto Struk', 'Input Manual']) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      handle.dispose();
    });

    testWidgets('ketuk latar menutup', (tester) async {
      await pump(tester, const TransactionsScreen());
      await openMenu(tester);
      await tester.tapAt(const Offset(20, 100));
      await tester.pumpAndSettle();
      expect(find.text('Foto Struk'), findsNothing);
    });

    testWidgets('Back menutup', (tester) async {
      await pump(tester, const TransactionsScreen());
      await openMenu(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Foto Struk'), findsNothing);
      expect(find.byType(ManualFormSheet), findsNothing);
    });

    testWidgets('tombol tutup menutup', (tester) async {
      await pump(tester, const TransactionsScreen());
      await openMenu(tester);
      await tester.tap(find.byTooltip('Tutup menu'));
      await tester.pumpAndSettle();
      expect(find.text('Input Manual'), findsNothing);
    });

    testWidgets('Input Manual membuka form biasa', (tester) async {
      await pump(tester, const TransactionsScreen());
      await openMenu(tester);
      await tester.tap(find.text('Input Manual'));
      await tester.pumpAndSettle();
      expect(find.text('Tambah pengeluaran'), findsOneWidget);
      expect(find.text('Pemasukan'), findsNothing, reason: 'toggle hanya di konfirmasi');
    });

    testWidgets('Foto Struk menawarkan kamera dan galeri', (tester) async {
      await pump(tester, const TransactionsScreen());
      await openMenu(tester);
      await tester.tap(find.text('Foto Struk'));
      await tester.pumpAndSettle();
      expect(find.text('Ambil foto struk'), findsOneWidget);
      expect(find.text('Pilih dari galeri'), findsOneWidget);
      expect(find.textContaining('tidak diunggah'), findsOneWidget);
    });

    testWidgets('Catat Suara membuka layar suara', (tester) async {
      QuickServices.override = QuickServices(speech: FakeSpeech(issue: SpeechIssue.unavailable));
      await pump(tester, const TransactionsScreen());
      await openMenu(tester);
      await tester.tap(find.text('Catat Suara'));
      await tester.pumpAndSettle();
      expect(find.byType(VoiceScreen), findsOneWidget);
    });

    testWidgets('tema terang dan teks 1.3x tanpa overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, const TransactionsScreen(), theme: AppTheme.light());
      await openMenu(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('lembar konfirmasi', () {
    Future<void> pickBank(WidgetTester tester, String label) async {
      await tester.tap(find.byType(SourceField));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    Future<void> sheet(WidgetTester tester, QuickDraft draft) => pump(
      tester,
      Scaffold(
        body: ManualFormSheet(key: UniqueKey(), ledger: ledger, draft: draft),
      ),
    );

    testWidgets('terisi dari draf: nominal, merchant, kategori, sumber GoPay', (tester) async {
      await sheet(tester, parseQuickText('Kopi 20rb gopay'));
      expect(find.text('Periksa lalu simpan'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('amount'))).controller!.text, '20.000');
      expect(tester.widget<TextField>(find.byKey(const Key('merchant'))).controller!.text, 'Kopi');
      expect(find.text('Sumber dana'), findsOneWidget);
      expect(find.text('GoPay'), findsOneWidget);
      expect(find.text('Via GoPay'), findsNothing);
      expect(find.textContaining('dicatat di catatan'), findsNothing);
      final chip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Makan & Minum'));
      expect(chip.selected, isTrue, reason: 'kopi -> Makan & Minum');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      final e = repo.added.single;
      expect(
        (e.bank, e.amount, e.merchant, e.type, e.categoryId, e.note),
        (Bank.gopay, 20000.0, 'Kopi', TxType.other, 'food', null),
      );
    });

    for (final (word, bank) in [
      ('ovo', Bank.ovo),
      ('dana', Bank.dana),
      ('shopee pay', Bank.shopeepay),
    ]) {
      testWidgets('catat cepat "$word": sumber terpilih, tanpa catatan', (tester) async {
        await sheet(tester, parseQuickText('Kopi 20rb $word'));
        expect(find.text(bank.label), findsOneWidget);
        await tester.tap(find.text('Simpan'));
        await tester.pumpAndSettle();
        expect((repo.added.single.bank, repo.added.single.note), (bank, null));
      });
    }

    testWidgets('form: memilih dompet digital dari daftar; "Lainnya" tidak ditawarkan', (
      tester,
    ) async {
      await sheet(tester, parseQuickText('kopi 20rb'));
      await tester.tap(find.byType(SourceField));
      await tester.pumpAndSettle();
      for (final b in Bank.selectable) {
        expect(find.text(b.label), findsWidgets);
      }
      expect(find.text('Lainnya'), findsNWidgets(1), reason: 'hanya chip/jenis, bukan sumber');
      await tester.tap(find.text('ShopeePay').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.bank, Bank.shopeepay);
    });

    testWidgets('tunai: tanpa sumber awal, wajib dipilih, dicatat di catatan', (tester) async {
      await sheet(tester, parseQuickText('parkir 5rb tunai'));
      expect(find.text('Pilih'), findsOneWidget);
      expect(find.textContaining('Tunai dicatat di catatan'), findsOneWidget);
      FilledButton save() => tester.widget(find.widgetWithText(FilledButton, 'Simpan'));
      expect(save().onPressed, isNull);
      await pickBank(tester, 'BNI');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect((repo.added.single.bank, repo.added.single.note), (Bank.bni, 'Via Tunai'));
    });

    testWidgets('transaksi terbaru bersumber tak dikenal tidak dijadikan awal', (tester) async {
      repo.items = [
        txn('x', 1000, fakeNow, bank: Bank.unknown),
        txn('y', 1000, DateTime(2026, 12, 1), bank: Bank.bni),
      ];
      await sheet(tester, parseQuickText('kopi 20rb'));
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.bank, Bank.bni);
    });

    testWidgets('tanpa sumber: bank transaksi terbaru dipakai sebagai awal', (tester) async {
      await sheet(tester, parseQuickText('kopi 20rb'));
      expect(find.text('Pilih'), findsNothing);
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.bank, ledger.transactions.first.bank);
    });

    testWidgets('struk: kategori disarankan dari merchant, barang, atau belanja bila tak dikenal', (
      tester,
    ) async {
      bool selected(String name) =>
          tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, name)).selected;
      const roti = DraftItem(name: 'Roti Coklat', qty: 1, total: 22000);
      await sheet(
        tester,
        const QuickDraft(amount: 69375, merchant: 'MINIMARKET CONTOH JAYA', items: [roti]),
      );
      expect(selected('Belanja'), isTrue, reason: 'struk tanpa kata kunci dikenal');
      await sheet(
        tester,
        const QuickDraft(amount: 50000, merchant: 'Warung Makan Fiktif', items: [roti]),
      );
      expect(selected('Makan & Minum'), isTrue, reason: 'kata kunci merchant menang');
      await sheet(
        tester,
        const QuickDraft(
          amount: 25000,
          merchant: 'Kedai Contoh',
          items: [DraftItem(name: 'Mie Ayam', qty: 1, total: 25000)],
        ),
      );
      expect(selected('Makan & Minum'), isTrue, reason: 'dari nama barang');
    });

    testWidgets('nominal prefill memakai pemisah ribuan dan desimal koma', (tester) async {
      String amountText() =>
          tester.widget<TextField>(find.byKey(const Key('amount'))).controller!.text;
      await sheet(tester, const QuickDraft(amount: 1250000));
      expect(amountText(), '1.250.000');
      await sheet(tester, const QuickDraft(amount: 1250.5));
      expect(amountText(), '1.250,5');
      await sheet(tester, const QuickDraft(amount: 999));
      expect(amountText(), '999');
    });

    testWidgets('bank dari kata kunci terpilih', (tester) async {
      await sheet(tester, parseQuickText('listrik 200rb bni'));
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.bank, Bank.bni);
    });

    testWidgets('Pemasukan: dicatat refund, tanpa kategori, ada penjelasan', (tester) async {
      await sheet(tester, parseQuickText('gaji 5jt mandiri'));
      expect(find.textContaining('dicatat sebagai refund'), findsOneWidget);
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      final e = repo.added.single;
      expect((e.type, e.amount, e.categoryId), (TxType.refund, 5000000.0, null));
    });

    testWidgets('toggle bolak-balik mengembalikan jenis dan saran kategori', (tester) async {
      await sheet(tester, parseQuickText('kopi 20rb'));
      await tester.tap(find.text('Pemasukan'));
      await tester.pump();
      expect(find.textContaining('dicatat sebagai refund'), findsOneWidget);
      await tester.tap(find.text('Pengeluaran'));
      await tester.pump();
      expect(find.textContaining('dicatat sebagai refund'), findsNothing);
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.type, TxType.other);
      expect(repo.added.single.categoryId, 'food');
    });

    testWidgets('kategori pilihan user tidak ditimpa saran', (tester) async {
      await sheet(tester, parseQuickText('kopi 20rb'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Belanja'));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('merchant')), 'Kopi Enak');
      await tester.pump();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.categoryId, 'shop');
    });

    testWidgets('rincian struk tampil dan ikut ke catatan', (tester) async {
      await sheet(
        tester,
        const QuickDraft(
          amount: 40000,
          merchant: 'Kedai Contoh',
          items: [
            DraftItem(name: 'Roti Coklat', qty: 1, total: 22000),
            DraftItem(name: 'Susu', qty: 2, total: 36000),
          ],
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Rincian struk'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Roti Coklat'), findsOneWidget);
      expect(find.textContaining('2 × '), findsOneWidget);
      expect(find.textContaining('18.000'), findsOneWidget);
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.note, 'Item: Roti Coklat 1×22.000; Susu 2×18.000');
    });

    testWidgets('rincian struk panjang diringkas 3 baris dan bisa dibuka', (tester) async {
      await sheet(
        tester,
        QuickDraft(
          amount: 50000,
          merchant: 'Toko Contoh',
          items: [for (var i = 1; i <= 6; i++) DraftItem(name: 'Barang $i', qty: 1, total: 5000)],
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Rincian struk'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Barang 3'), findsOneWidget);
      expect(find.text('Barang 4'), findsNothing);
      await tester.tap(find.text('Tampilkan semua (6 barang)'));
      await tester.pump();
      expect(find.text('Barang 6'), findsOneWidget);
      expect(find.text('Ringkas rincian'), findsOneWidget);
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.note, contains('Barang 6'), reason: 'semua barang tetap di catatan');
    });

    testWidgets('petunjuk total tebakan tampil; tanpa nominal tidak bisa disimpan', (tester) async {
      await sheet(tester, const QuickDraft(hint: 'Total tebakan, periksa lagi.'));
      expect(find.text('Total tebakan, periksa lagi.'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Simpan')).onPressed,
        isNull,
      );
    });

    testWidgets('tidak pernah menyimpan sendiri', (tester) async {
      await sheet(tester, parseQuickText('kopi 20rb'));
      await tester.pump(const Duration(seconds: 2));
      expect(repo.added, isEmpty);
    });

    testWidgets('teks 1.3x tema gelap tanpa overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await sheet(tester, parseQuickText('gaji 5jt mandiri'));
      expect(tester.takeException(), isNull);
    });
  });

  group('catat cepat teks', () {
    testWidgets('Kopi 20rb gopay membuka konfirmasi; simpan mengosongkan kolom', (tester) async {
      await pump(tester, const DashboardScreen());
      await tester.enterText(find.byKey(const Key('quick-text')), 'Kopi 20rb gopay');
      await tester.tap(find.byTooltip('Catat'));
      await tester.pumpAndSettle();
      expect(find.text('Periksa lalu simpan'), findsOneWidget);
      await tester.tap(find.byType(SourceField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mandiri').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.amount, 20000);
      expect(tester.widget<TextField>(find.byKey(const Key('quick-text'))).controller!.text, '');
    });

    testWidgets('keyboard kirim bekerja; batal menyimpan isi kolom', (tester) async {
      await pump(tester, const DashboardScreen());
      await tester.enterText(find.byKey(const Key('quick-text')), 'bakso 15 ribu');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(find.text('Periksa lalu simpan'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(repo.added, isEmpty);
      expect(
        tester.widget<TextField>(find.byKey(const Key('quick-text'))).controller!.text,
        'bakso 15 ribu',
      );
    });

    testWidgets('tanpa nominal: pesan, tanpa sheet; hilang saat mengetik', (tester) async {
      await pump(tester, const DashboardScreen());
      await tester.enterText(find.byKey(const Key('quick-text')), 'kopi gopay');
      await tester.tap(find.byTooltip('Catat'));
      await tester.pump();
      expect(find.textContaining('Nominal tidak terbaca'), findsOneWidget);
      expect(find.byType(ManualFormSheet), findsNothing);
      await tester.enterText(find.byKey(const Key('quick-text')), 'kopi 2');
      await tester.pump();
      expect(find.textContaining('Nominal tidak terbaca'), findsNothing);
    });

    testWidgets('kolom kosong diabaikan', (tester) async {
      await pump(tester, const DashboardScreen());
      await tester.tap(find.byTooltip('Catat'));
      await tester.pumpAndSettle();
      expect(find.byType(ManualFormSheet), findsNothing);
    });

    testWidgets('juga ada saat belum ada transaksi', (tester) async {
      repo.items = [];
      await pump(tester, const DashboardScreen());
      expect(find.byKey(const Key('quick-text')), findsOneWidget);
    });
  });

  group('foto struk', () {
    Future<QuickDraft?> scan(
      WidgetTester tester,
      QuickServices services, {
      PhotoSource source = PhotoSource.gallery,
    }) async {
      QuickServices.override = services;
      QuickDraft? result;
      var popped = false;
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(context).push(
                    MaterialPageRoute<QuickDraft>(
                      builder: (_) => ReceiptScanScreen(source: source),
                    ),
                  );
                  popped = true;
                },
                child: const Text('buka'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      for (var i = 0; i < 40 && !popped; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      return result;
    }

    const receipt =
        'MINIMARKET CONTOH\n12/12/2026 14:35\nRoti 1 x 22.000 22.000\nTOTAL 22.000\nTunai 50.000';

    testWidgets('sukses: animasi, lalu draf total/merchant/tanggal', (tester) async {
      QuickServices.override = QuickServices(
        pickPhoto: (_) async => '/tidak/ada.jpg',
        recognize: (_) async => receipt,
      );
      final result = await scan(tester, QuickServices.override!);
      expect(result?.amount, 22000);
      expect(result?.merchant, 'MINIMARKET CONTOH');
      expect(result?.at, DateTime(2026, 12, 12, 14, 35));
      expect(result?.items.single.name, 'Roti');
    });

    testWidgets('selama dibaca: pesan dan animasi pindai tampil', (tester) async {
      final gate = Completer<String>();
      QuickServices.override = QuickServices(
        pickPhoto: (_) async => '/tidak/ada.jpg',
        recognize: (_) => gate.future,
      );
      QuickServices.override = QuickServices.override;
      await pump(tester, const ReceiptScanScreen(source: PhotoSource.gallery));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Membaca struk di perangkat…'), findsOneWidget);
      expect(find.textContaining('tidak diunggah'), findsOneWidget);
      gate.complete(receipt);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Struk terbaca'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('tanpa total: pesan jelas, Isi manual membawa hasil sebagian', (tester) async {
      QuickServices.override = QuickServices(
        pickPhoto: (_) async => '/tidak/ada.jpg',
        recognize: (_) async => 'Toko Contoh\nPensil 2B',
      );
      QuickDraft? result;
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async => result = await Navigator.of(context).push(
                MaterialPageRoute<QuickDraft>(
                  builder: (_) => const ReceiptScanScreen(source: PhotoSource.gallery),
                ),
              ),
              child: const Text('buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('Total belanja tidak ditemukan'), findsOneWidget);
      await tester.tap(find.text('Isi manual'));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.amount, isNull);
      expect(result!.merchant, 'Toko Contoh');
    });

    testWidgets('izin kamera ditolak: pesan Indonesia, tawarkan galeri', (tester) async {
      QuickServices.override = QuickServices(
        pickPhoto: (_) async => throw PlatformException(code: 'camera_access_denied'),
        recognize: (_) async => receipt,
      );
      await pump(tester, const ReceiptScanScreen(source: PhotoSource.camera));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Izin kamera ditolak'), findsOneWidget);
      expect(find.text('Pilih dari galeri'), findsOneWidget);
      expect(find.text('Isi manual'), findsOneWidget);
    });

    testWidgets('OCR melempar: pesan, bisa coba lagi', (tester) async {
      QuickServices.override = QuickServices(
        pickPhoto: (_) async => '/tidak/ada.jpg',
        recognize: (_) async => throw StateError('mlkit'),
      );
      await pump(tester, const ReceiptScanScreen(source: PhotoSource.gallery));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Foto tidak bisa dibaca'), findsOneWidget);
      expect(find.textContaining('mlkit'), findsNothing);
      expect(find.text('Coba lagi'), findsOneWidget);
    });

    testWidgets('foto tanpa tulisan', (tester) async {
      QuickServices.override = QuickServices(
        pickPhoto: (_) async => '/tidak/ada.jpg',
        recognize: (_) async => '  ',
      );
      await pump(tester, const ReceiptScanScreen(source: PhotoSource.gallery));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Tidak ada tulisan'), findsOneWidget);
    });

    testWidgets('batal di pemilih foto menutup layar', (tester) async {
      final result = await scan(
        tester,
        QuickServices(pickPhoto: (_) async => null, recognize: (_) async => receipt),
      );
      expect(result, isNull);
      expect(find.byType(ReceiptScanScreen), findsNothing);
    });
  });

  group('catat suara', () {
    Future<QuickDraft?> listen(WidgetTester tester, FakeSpeech speech) async {
      QuickServices.override = QuickServices(speech: speech);
      QuickDraft? result;
      var popped = false;
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                result = await Navigator.of(context)
                    .push(MaterialPageRoute<QuickDraft>(builder: (_) => const VoiceScreen()));
                popped = true;
              },
              child: const Text('buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      for (var i = 0; i < 10 && !popped; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      return result;
    }

    testWidgets('ucapan berangka kata menjadi draf', (tester) async {
      final result = await listen(tester, FakeSpeech(words: 'kopi dua puluh ribu pakai gopay'));
      expect(result?.amount, 20000);
      expect(result?.source, PaySource.gopay);
      expect(result?.merchant, 'Kopi');
    });

    testWidgets('izin mikrofon ditolak: pesan dan jalan keluar', (tester) async {
      await listen(tester, FakeSpeech(issue: SpeechIssue.noPermission));
      expect(find.textContaining('Izin mikrofon ditolak'), findsOneWidget);
      expect(find.text('Isi manual'), findsOneWidget);
      expect(find.text('Coba lagi'), findsOneWidget);
    });

    testWidgets('tidak tersedia di perangkat (emulator)', (tester) async {
      await listen(tester, FakeSpeech(issue: SpeechIssue.unavailable));
      expect(find.textContaining('tidak tersedia di perangkat ini'), findsOneWidget);
    });

    testWidgets('tanpa nominal: tampilkan ucapan, Isi manual membawa merchant', (tester) async {
      await listen(tester, FakeSpeech(words: 'beli kopi pakai gopay'));
      expect(find.textContaining('Nominal tidak terdengar'), findsOneWidget);
      expect(find.textContaining('beli kopi pakai gopay'), findsOneWidget);
      await tester.tap(find.text('Isi manual'));
      await tester.pumpAndSettle();
    });

    testWidgets('layar ditutup membatalkan pengenalan', (tester) async {
      final speech = FakeSpeech();
      await listen(tester, speech);
      expect(find.text('Mendengarkan…'), findsOneWidget);
      await tester.tap(find.byTooltip('Tutup'));
      await tester.pumpAndSettle();
      expect(speech.cancelled, isTrue);
    });

    // Kode yang berarti paket belum ada menampilkan panduan: voice_guide_test.dart.
    const busy = ('Pengenal suara masih sibuk.', 'Tunggu sebentar, lalu coba lagi.');
    const silent = (
      'Tidak ada suara yang terdengar.',
      'Coba lagi dan bicara lebih dekat ke mikrofon.',
    );
    const unclear = (
      'Pengenalan suara gagal.',
      'Coba lagi. Bila terulang, ikuti panduan paket suara.',
    );
    for (final (code, (what, fix)) in [
      ('error_client', unclear),
      ('error_server_disconnected', unclear),
      ('error_unknown (14)', unclear),
      ('error_busy', busy),
      ('error_too_many_requests', busy),
      (
        'error_audio_error',
        (
          'Mikrofon tidak bisa dipakai.',
          'Tutup aplikasi lain yang sedang merekam, lalu coba lagi.',
        ),
      ),
      (
        'error_permission',
        ('Izin mikrofon ditolak.', 'Aktifkan di Pengaturan Android, atau ketik catatanmu.'),
      ),
      ('error_no_match', silent),
      ('error_speech_timeout', silent),
    ]) {
      testWidgets('$code: pesan, kode, dan jalan keluar', (tester) async {
        final speech = FakeSpeech(errorCode: code);
        await listen(tester, speech);
        expect(find.text(what), findsOneWidget);
        expect(find.text(fix), findsOneWidget);
        expect(find.text('Kode: $code'), findsOneWidget);
        expect(find.text('Mendengarkan…'), findsNothing);
        expect(find.text('Coba lagi'), findsOneWidget);
        expect(find.text('Isi manual'), findsOneWidget);
        expect(find.text('Unduh paket suara Indonesia dulu'), findsNothing);
        expect(find.text('Buka pengaturan suara'), findsNothing);
        expect(find.text('Suara tidak dikenali? Lihat panduan'), findsOneWidget);
        expect(speech.cancelled, isTrue, reason: 'sesi plugin ditutup');
      });
    }

    testWidgets('berhenti tanpa hasil dan tanpa kesalahan: tidak menggantung', (tester) async {
      final speech = FakeSpeech();
      await listen(tester, speech);
      speech.onStopped();
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Mendengarkan…'), findsOneWidget, reason: 'hasil akhir masih ditunggu');
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('berhenti tanpa hasil'), findsOneWidget);
      expect(find.text('Kode: no_result'), findsOneWidget);
      expect(find.text('Coba lagi'), findsOneWidget);
    });

    testWidgets('pengenal diam total: gagal setelah batas sesi', (tester) async {
      await listen(tester, FakeSpeech());
      await tester.pump(const Duration(seconds: 36));
      expect(find.textContaining('berhenti tanpa hasil'), findsOneWidget);
    });

    testWidgets('kesalahan yang menyusul setelah berhenti tetap tampil', (tester) async {
      final speech = FakeSpeech();
      await listen(tester, speech);
      speech.onStopped();
      speech.onError('error_language_unavailable', true);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Kode: error_language_unavailable'), findsOneWidget);
      expect(find.textContaining('berhenti tanpa hasil'), findsNothing);
    });

    testWidgets('berhenti dengan hasil sebagian saja: tetap dipakai', (tester) async {
      final speech = FakeSpeech();
      QuickServices.override = QuickServices(speech: speech);
      QuickDraft? result;
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async =>
                  result = await Navigator.of(context)
                      .push(MaterialPageRoute<QuickDraft>(builder: (_) => const VoiceScreen())),
              child: const Text('buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      await tester.pump(const Duration(seconds: 1));
      speech.onResult('kopi', false);
      speech.onStopped();
      await tester.pump(const Duration(seconds: 2));
      speech.onResult('kopi 20 ribu', false);
      await tester.pump(const Duration(seconds: 2));
      expect(result, isNull, reason: 'hasil baru memulai ulang jeda');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(result?.amount, 20000);
    });

    testWidgets('hasil yang terlambat setelah gagal diabaikan', (tester) async {
      final speech = FakeSpeech();
      await listen(tester, speech);
      speech.onError('error_client', true);
      speech.onResult('kopi 20 ribu', true);
      await tester.pumpAndSettle();
      expect(find.byType(VoiceScreen), findsOneWidget);
      expect(find.text('Kode: error_client'), findsOneWidget);
    });

    testWidgets('Coba lagi: mendengarkan ulang tanpa sisa pewaktu sesi lama', (tester) async {
      final speech = FakeSpeech();
      await listen(tester, speech);
      speech.onStopped();
      await tester.pump(const Duration(seconds: 1));
      speech.onError('error_busy', true);
      await tester.pump();
      await tester.tap(find.text('Coba lagi'));
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('Mendengarkan…'), findsOneWidget);
      expect(find.textContaining('Kode:'), findsNothing);
    });

    /// Membuka layar suara dan menyimpan draf hasil pop.
    Future<List<QuickDraft?>> open(WidgetTester tester, FakeSpeech speech) async {
      QuickServices.override = QuickServices(speech: speech);
      final popped = <QuickDraft?>[];
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async => popped.add(
                await Navigator.of(context)
                    .push(MaterialPageRoute<QuickDraft>(builder: (_) => const VoiceScreen())),
              ),
              child: const Text('buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      return popped;
    }

    testWidgets('Selesai menunggu kata terakhir sebelum membaca nominal', (tester) async {
      final speech = FakeSpeech();
      final popped = await open(tester, speech);
      speech.onResult('kopi 20', false);
      await tester.pump();
      await tester.tap(find.text('Selesai'));
      await tester.pump(const Duration(seconds: 1));
      expect(speech.stopped, isTrue);
      expect(popped, isEmpty);
      speech.onResult('kopi 20 ribu', true);
      await tester.pumpAndSettle();
      expect(popped.single?.amount, 20000);
    });

    testWidgets('Selesai tanpa suara, stop gagal: tetap tidak menggantung', (tester) async {
      await open(tester, FakeSpeech(stopThrows: true));
      await tester.tap(find.text('Selesai'));
      await tester.pump(const Duration(seconds: 4));
      expect(find.textContaining('berhenti tanpa hasil'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final code in ['error_no_match', 'error_speech_timeout']) {
      testWidgets('$code setelah ucapan terbaca: ucapannya dipakai', (tester) async {
        final speech = FakeSpeech();
        final popped = await open(tester, speech);
        speech.onResult('kopi 20 ribu', false);
        speech.onError(code, true);
        await tester.pumpAndSettle();
        expect(popped.single?.amount, 20000);
      });
    }

    testWidgets('ditutup lalu hasil akhir datang: layar di bawah tidak ikut tertutup', (
      tester,
    ) async {
      final speech = FakeSpeech();
      final popped = await open(tester, speech);
      await tester.tap(find.byTooltip('Tutup'));
      await tester.pump(const Duration(milliseconds: 50));
      speech.onResult('kopi 20 ribu', true);
      await tester.pumpAndSettle();
      expect(find.text('buka'), findsOneWidget);
      expect(popped, [null]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('listen melempar: pesan, bukan menggantung', (tester) async {
      await listen(tester, FakeSpeech(listenThrows: true));
      expect(find.textContaining('tidak tersedia di perangkat ini'), findsOneWidget);
      expect(find.text('Coba lagi'), findsOneWidget);
    });

    testWidgets('360dp teks 1.3x: layar pendek dengan panduan tidak meluap', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      QuickServices.override = QuickServices(
        speech: FakeSpeech(errorCode: 'error_language_unavailable'),
      );
      await pump(tester, const VoiceScreen());
      tester.view.physicalSize = const Size(360, 640);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Isi manual'));
      expect(find.text('Isi manual').hitTestable(), findsOneWidget);
    });
  });
}
