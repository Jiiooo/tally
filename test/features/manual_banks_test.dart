import 'package:expense_tracker/core/bank_style.dart';
import 'package:expense_tracker/core/language.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/csv_export.dart';
import 'package:expense_tracker/data/csv_import.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/data/top_up.dart';
import 'package:expense_tracker/features/manual/manual_form_sheet.dart';
import 'package:expense_tracker/features/manual/source_picker.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/parsers/parser_registry.dart';
import 'package:expense_tracker/quick_entry/quick_text_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_ledger.dart';

const manualOnly = {
  Bank.cimb: 'CIMB Niaga',
  Bank.ocbc: 'OCBC',
  Bank.permata: 'Permata',
  Bank.jenius: 'Jenius',
  Bank.superbank: 'Superbank',
  Bank.danamon: 'Danamon',
  Bank.uob: 'UOB',
  Bank.bsi: 'BSI',
  Bank.btn: 'BTN',
};

double contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en_US');
  });
  tearDown(() => appLanguage = AppLanguage.id);

  test('emailsRead sama dengan isi ParserRegistry', () {
    const registry = ParserRegistry();
    expect(
      {for (final b in Bank.values) if (b.emailsRead) b},
      {for (final p in registry.parsers) p.bank},
    );
    // Pengirim tiap parser ditebak sebagai bank yang sama oleh daftar "Perlu dicek".
    for (final p in registry.parsers) {
      for (final sender in p.senders) {
        final failure = ParseFailure(id: '1', gmailMessageId: 'm', sender: sender, subject: 's');
        expect(failure.bank, p.bank, reason: sender);
      }
    }
    for (final b in manualOnly.keys) {
      expect((b.isBank, b.emailsRead), (true, false), reason: b.name);
    }
  });

  test('label dan nama kartu sembilan bank', () {
    for (final MapEntry(key: bank, value: label) in manualOnly.entries) {
      expect((bank.label, bankCardName(bank)), (label, label));
    }
  });

  test('warna: teks >= 4,5:1, batang >= 3:1, berbeda dari semua sumber lain', () {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      for (final b in manualOnly.keys) {
        final c = bankCardColors(b, theme.brightness);
        expect(contrast(c.fill, c.ink), greaterThanOrEqualTo(4.5), reason: b.name);
        expect(contrast(c.fill, theme.colorScheme.surface), greaterThanOrEqualTo(3),
            reason: b.name);
      }
      final fills = [for (final b in [null, ...Bank.values]) bankCardColors(b, theme.brightness).fill];
      expect(fills.toSet(), hasLength(fills.length));
    }
  });

  test('top-up dompet dari bank catatan manual berlaku seperti bank lain', () {
    for (final b in manualOnly.keys) {
      final t = txn('t', 50000, fakeNow, merchant: 'Top up GoPay', bank: b, type: TxType.topup);
      expect(topUpWallet(t), Bank.gopay, reason: b.name);
    }
  });

  test('kelompok pemilih: tanpa riwayat', () {
    final groups = sourceGroups({});
    expect(groups.map((g) => g.$1), ['Bank', 'Dompet digital']);
    expect(groups.first.$2.map((b) => b.label), [
      'BCA', 'blu', 'BNI', 'BRI', 'BSI', 'BTN', 'CIMB Niaga', 'Danamon', 'Jago', 'Jenius',
      'Mandiri', 'OCBC', 'Permata', 'SeaBank', 'Superbank', 'UOB',
    ]);
    expect(groups.last.$2.map((b) => b.label), ['DANA', 'GoPay', 'OVO', 'ShopeePay']);
  });

  test('kelompok pemilih: yang sudah dipakai di depan, tiap sumber sekali', () {
    final groups = sourceGroups({Bank.ovo, Bank.uob, Bank.bca, Bank.unknown});
    expect(groups.map((g) => g.$1), ['Sudah dipakai', 'Bank lain', 'Dompet digital']);
    expect(groups.first.$2, [Bank.bca, Bank.ovo, Bank.uob]);
    final all = [for (final g in groups) ...g.$2];
    expect(all, unorderedEquals(Bank.selectable));
    appLanguage = AppLanguage.en;
    expect(sourceGroups({Bank.bca}).map((g) => g.$1), ['Used before', 'Other banks', 'E-wallets']);
  });

  test('hanya dompet yang pernah dipakai: judulnya "Bank", bukan "Bank lain"', () {
    expect(sourceGroups({Bank.gopay}).map((g) => g.$1), ['Sudah dipakai', 'Bank', 'Dompet digital']);
  });

  group('catat cepat', () {
    test('kata sumber bank baru', () {
      for (final (word, bank) in [
        ('cimb', Bank.cimb),
        ('octo', Bank.cimb),
        ('CIMB Niaga', Bank.cimb),
        ('ocbc', Bank.ocbc),
        ('jenius', Bank.jenius),
        ('superbank', Bank.superbank),
        ('danamon', Bank.danamon),
        ('uob', Bank.uob),
        ('bsi', Bank.bsi),
        ('btn', Bank.btn),
      ]) {
        final d = parseQuickText('Kopi 20rb $word');
        expect((d.bank, d.merchant, d.amount), (bank, 'Kopi', 20000.0), reason: word);
      }
    });

    test('permata: bank hanya sesudah kata sambung atau sebagai kata terakhir', () {
      for (final (text, english, bank, merchant) in [
        ('kopi 20rb pakai permata', false, Bank.permata, 'Kopi'),
        ('pakai permata beli kopi 20rb', false, Bank.permata, 'Beli kopi'),
        ('coffee 20rb with permata today', true, Bank.permata, 'Coffee today'),
        ('kopi 20rb permata', false, Bank.permata, 'Kopi'),
        ('permata 2jt', false, null, 'Permata'),
        ('cincin permata biru 2jt', false, null, 'Cincin permata biru'),
        ('parkir di permata hijau 5rb', false, null, 'Parkir di permata hijau'),
      ]) {
        final d = parseQuickText(text, english: english);
        expect((d.bank, d.merchant), (bank, merchant), reason: text);
      }
    });

    test('sumber lama tidak direbut kata bank baru yang hanya bagian nama', () {
      for (final (text, bank) in [
        ('bayar kpr btn 3jt pakai bca', Bank.bca),
        ('cicilan btn 3jt mandiri', Bank.mandiri),
        ('gopay 50rb di toko permata', Bank.gopay),
        ('anak jenius 50rb gopay', Bank.gopay),
        ('buku jenius 80rb dana', Bank.dana),
        ('top up gopay 100rb btn', Bank.btn),
        ('gopay 50rb pakai jenius', Bank.jenius),
      ]) {
        expect(parseQuickText(text).bank, bank, reason: text);
      }
      expect(parseQuickText('kopi 20rb octo mobile').merchant, 'Kopi');
    });

    test('"setengah" sebelum permata sebagai bank tetap terbaca', () {
      final d = parseQuickText('cicilan 1 juta setengah permata');
      expect((d.amount, d.bank), (1500000.0, Bank.permata));
    });

    test('bank mengalahkan dompet; permata yang bukan bank tidak', () {
      expect(parseQuickText('top up gopay 100rb pakai permata').bank, Bank.permata);
      expect(parseQuickText('permata biru 100rb gopay').bank, Bank.gopay);
    });
  });

  test('CSV bolak-balik dalam dua bahasa', () {
    final rows = [
      for (final b in manualOnly.keys) txn(b.name, 1000, DateTime(2026, 12, 1), bank: b),
    ];
    for (final from in AppLanguage.values) {
      appLanguage = from;
      final bytes = buildCsv(rows, const [food]);
      for (final to in AppLanguage.values) {
        appLanguage = to;
        final parsed = parseCsv(bytes, fakeNow);
        expect(parsed.unreadable, 0);
        expect(parsed.rows.map((r) => r.bank), manualOnly.keys);
      }
    }
  });

  group('lembar catatan manual', () {
    Future<FakeLedger> pump(
      WidgetTester tester, {
      List<Txn>? items,
      double scale = 1,
      Size size = const Size(360, 800),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repo = FakeLedger(items: items);
      final ledger = LedgerController(repo, now: () => fakeNow);
      await ledger.load();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark(),
        locale: appLanguage == AppLanguage.id ? const Locale('id', 'ID') : const Locale('en', 'US'),
        supportedLocales: const [Locale('id', 'ID'), Locale('en', 'US')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: ManualFormSheet(ledger: ledger)),
      ));
      await tester.pumpAndSettle();
      return repo;
    }

    Future<void> pick(WidgetTester tester, Bank bank) async {
      await tester.ensureVisible(find.byType(SourceField));
      await tester.tap(find.byType(SourceField));
      await tester.pumpAndSettle();
      final tile = find.byKey(ValueKey('source-${bank.name}'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }

    testWidgets('judul kelompok berurutan di layar', (tester) async {
      await pump(tester);
      await tester.tap(find.byType(SourceField));
      await tester.pumpAndSettle();
      double y(String text) => tester.getTopLeft(find.text(text).last).dy;
      expect(y('Sudah dipakai'), lessThan(y('Bank lain')));
      expect(y('Bank lain'), lessThan(y('Dompet digital')));
      expect(find.byType(ListTile), findsNWidgets(Bank.selectable.length));
      expect(
        tester.getSemantics(find.text('Bank lain')),
        matchesSemantics(label: 'Bank lain', isHeader: true),
      );
    });

    testWidgets('catatan tampil hanya untuk bank yang emailnya tidak dibaca', (tester) async {
      final note = find.textContaining('belum dibaca Tally');
      await pump(tester);
      expect(note, findsNothing);
      await pick(tester, Bank.cimb);
      expect(find.text('Email CIMB Niaga belum dibaca Tally. Catat sendiri tiap transaksi.'),
          findsOneWidget);
      await pick(tester, Bank.gopay);
      expect(note, findsNothing);
      await pick(tester, Bank.bca);
      expect(note, findsNothing);
    });

    testWidgets('pilihan bank baru tersimpan', (tester) async {
      final repo = await pump(tester);
      await tester.enterText(find.byKey(const Key('amount')), '20000');
      await pick(tester, Bank.btn);
      await tester.ensureVisible(find.text('Simpan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(repo.added.single.bank, Bank.btn);
    });

    testWidgets('pilihan yang jauh di bawah langsung terlihat saat dibuka', (tester) async {
      await pump(tester, items: []);
      await pick(tester, Bank.shopeepay);
      await tester.tap(find.byType(SourceField));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('source-shopeepay')).hitTestable(), findsOneWidget);
    });

    testWidgets('English', (tester) async {
      appLanguage = AppLanguage.en;
      await pump(tester);
      await pick(tester, Bank.uob);
      expect(find.text("Tally doesn't read UOB emails yet. Add each transaction yourself."),
          findsOneWidget);
      await tester.tap(find.byType(SourceField));
      await tester.pumpAndSettle();
      expect(find.text('Used before'), findsOneWidget);
      expect(find.text('Other banks'), findsOneWidget);
      expect(find.text('E-wallets'), findsOneWidget);
    });

    for (final language in AppLanguage.values) {
      testWidgets('360 dp, teks 2x, ${language.name}: tanpa overflow', (tester) async {
        appLanguage = language;
        await pump(tester, scale: 2);
        await pick(tester, Bank.cimb);
        expect(tester.takeException(), isNull);
        expect(find.text('CIMB Niaga'), findsOneWidget);
        await tester.tap(find.byType(SourceField));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
