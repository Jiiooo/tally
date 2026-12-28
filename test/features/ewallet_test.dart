import 'package:expense_tracker/core/bank_style.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/dashboard/card_stack.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/features/transactions/transactions_screen.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

Map<String, dynamic> row(String bank) => {
  'id': '1',
  'bank': bank,
  'type': 'other',
  'amount': 20000,
  'is_internal': false,
  'occurred_at': '2026-12-15T03:00:00Z',
  'source': 'manual',
};

double contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  test('baris database: keempat dompet digital terbaca; nilai asing tidak membuat gagal', () {
    for (final b in Bank.selectable) {
      expect(Txn.fromRow(row(b.name)).bank, b);
    }
    final unknown = Txn.fromRow(row('linkaja'));
    expect(
      (unknown.bank, unknown.bank.label, unknown.amount),
      (Bank.unknown, 'Lainnya', 20000.0),
    );
  });

  test(
    'warna tiap sumber: teks >= 4,5:1; batang grafik dompet digital >= 3:1',
    () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        for (final b in Bank.values) {
          final c = bankCardColors(b, theme.brightness);
          expect(
            contrast(c.fill, c.ink),
            greaterThanOrEqualTo(4.5),
            reason: '$b',
          );
          if (!b.isBank || const {Bank.bri, Bank.bca, Bank.seabank}.contains(b)) {
            expect(
              contrast(c.fill, theme.colorScheme.surface),
              greaterThanOrEqualTo(3),
              reason: '$b',
            );
          }
        }
      }
    },
  );

  Future<void> pump(WidgetTester tester, Widget home, List<Txn> items) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ledger = LedgerController(
      FakeLedger(items: items),
      now: () => fakeNow,
    );
    await ledger.load();
    final sync = FakeRepo();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ledger),
          ChangeNotifierProvider(
            create: (_) => SyncController(
              repository: sync,
              userEmail: 'uji@example.com',
              service: SyncService(
                repository: sync,
                connect: ({bool interactive = true}) async => FakeGmail([]),
              ),
            ),
          ),
        ],
        child: MaterialApp(theme: AppTheme.dark(), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<Txn> withWallets() => [
    txn(
      'w1',
      20000,
      DateTime(2026, 12, 15, 10),
      merchant: 'Kopi Rekaan',
      bank: Bank.gopay,
    ),
    txn(
      'w2',
      15000,
      DateTime(2026, 12, 14, 10),
      merchant: 'Es Rekaan',
      bank: Bank.shopeepay,
    ),
    ...sampleTransactions(),
  ];

  testWidgets('Ringkasan tanpa dompet digital: kartu dan chip seperti semula', (
    tester,
  ) async {
    await pump(tester, const DashboardScreen(), sampleTransactions());
    expect(tester.widget<CardStack>(find.byType(CardStack)).count, 3);
    for (final b in [
      Bank.gopay,
      Bank.ovo,
      Bank.dana,
      Bank.shopeepay,
      Bank.unknown,
    ]) {
      expect(find.byKey(ValueKey('tab-${b.name}')), findsNothing);
    }
  });

  testWidgets(
    'Ringkasan: hanya dompet digital yang punya transaksi yang tampil',
    (tester) async {
      await pump(tester, const DashboardScreen(), withWallets());
      expect(tester.widget<CardStack>(find.byType(CardStack)).count, 5);
      expect(find.byKey(const ValueKey('tab-ovo')), findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('tab-gopay')));
      await tester.tap(find.byKey(const ValueKey('tab-gopay')));
      await tester.pumpAndSettle();
      expect(find.text('Kopi Rekaan'), findsOneWidget);
      expect(find.text('Es Rekaan'), findsNothing);
    },
  );

  testWidgets(
    'Ringkasan: geser kartu ke dompet digital menggulir chip-nya ke layar',
    (tester) async {
      await pump(tester, const DashboardScreen(), withWallets());
      for (var i = 0; i < 5; i++) {
        await tester.fling(find.byType(CardStack), const Offset(-300, 0), 1000);
        await tester.pumpAndSettle();
      }
      final chip = tester.getRect(find.byKey(const ValueKey('tab-shopeepay')));
      expect(chip.left, greaterThanOrEqualTo(0));
      expect(chip.right, lessThanOrEqualTo(400));
    },
  );

  testWidgets('tanpa transaksi: kartu dan filter hanya "Semua"', (tester) async {
    await pump(tester, const DashboardScreen(), []);
    expect(find.byKey(const ValueKey('tab-mandiri')), findsNothing);
    await pump(tester, const TransactionsScreen(), []);
    await tester.tap(find.text('Semua bank'));
    await tester.pumpAndSettle();
    for (final b in Bank.selectable) {
      expect(find.text(b.label), findsNothing);
    }
  });

  testWidgets('Ringkasan: bank baru tampil bila punya transaksi, urut enum', (tester) async {
    await pump(tester, const DashboardScreen(), [
      for (final b in [Bank.gopay, Bank.seabank, Bank.bri, Bank.bca])
        txn(b.name, 1000, fakeNow, merchant: 'Toko Uji', bank: b),
    ]);
    expect(tester.widget<CardStack>(find.byType(CardStack)).count, 5);
    expect(shownSources([
      for (final b in [Bank.gopay, Bank.seabank, Bank.bri, Bank.bca]) txn(b.name, 1, fakeNow, bank: b),
    ]), [Bank.bri, Bank.bca, Bank.seabank, Bank.gopay]);
  });

  testWidgets(
    'Transaksi tanpa dompet digital: "Semua bank", hanya bank yang dipakai',
    (tester) async {
      await pump(tester, const TransactionsScreen(), sampleTransactions());
      await tester.tap(find.text('Semua bank'));
      await tester.pumpAndSettle();
      expect(find.text('Mandiri'), findsWidgets);
      expect(find.text('blu'), findsWidgets);
      expect(find.text('BNI'), findsNothing);
      expect(find.text('Jago'), findsNothing);
      expect(find.text('GoPay'), findsNothing);
    },
  );

  testWidgets('Transaksi: filter "Semua sumber" menyaring dompet digital', (
    tester,
  ) async {
    await pump(tester, const TransactionsScreen(), withWallets());
    await tester.tap(find.text('Semua sumber'));
    await tester.pumpAndSettle();
    expect(find.text('OVO'), findsNothing);
    await tester.tap(find.text('GoPay').last);
    await tester.pumpAndSettle();
    expect(find.text('Kopi Rekaan'), findsOneWidget);
    expect(find.text('Es Rekaan'), findsNothing);
    expect(find.text('Warung Contoh'), findsNothing);
  });

  testWidgets(
    'Transaksi: filter lepas saat sumbernya tidak punya transaksi lagi',
    (tester) async {
      final repo = FakeLedger(items: withWallets());
      final ledger = LedgerController(repo, now: () => fakeNow);
      await ledger.load();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: ledger,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const TransactionsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semua sumber'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GoPay').last);
      await tester.pumpAndSettle();
      expect(find.text('Warung Contoh'), findsNothing);
      repo.items = repo.items.where((t) => t.bank != Bank.gopay).toList();
      await ledger.load();
      await tester.pumpAndSettle();
      expect(find.text('Warung Contoh'), findsOneWidget);
      expect(find.text('Semua sumber'), findsOneWidget);
    },
  );

  for (final (bank, label) in [
    (Bank.gopay, 'Sumber dana'),
    (Bank.bni, 'Bank'),
  ]) {
    testWidgets('Detail ${bank.name}: baris berlabel "$label"', (tester) async {
      await pump(tester, const TransactionsScreen(), [
        txn('d', 1000, fakeNow, merchant: 'Toko Uji', bank: bank),
      ]);
      await tester.tap(find.text('Toko Uji'));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
    });
  }

  testWidgets(
    'sumber tak dikenal tampil sebagai "Lainnya" di Ringkasan dan filter',
    (tester) async {
      await pump(tester, const DashboardScreen(), [
        txn('u', 1000, fakeNow, bank: Bank.unknown),
        ...sampleTransactions(),
      ]);
      expect(tester.widget<CardStack>(find.byType(CardStack)).count, 4);
      await tester.ensureVisible(find.byKey(const ValueKey('tab-unknown')));
      await tester.tap(find.byKey(const ValueKey('tab-unknown')));
      await tester.pumpAndSettle();
      expect(find.text('Sumber lain'), findsOneWidget);
    },
  );

  testWidgets(
    'top-up terpakai: baris dan detail memberi keterangan, nominal tetap asli',
    (tester) async {
      await pump(tester, const TransactionsScreen(), [
        txn(
          't',
          200000,
          DateTime(2026, 12, 1, 10),
          merchant: 'Gopay',
          type: TxType.topup,
          categoryId: 'shop',
        ),
        txn(
          'b',
          50000,
          DateTime(2026, 12, 2, 10),
          merchant: 'Kedai Rekaan',
          bank: Bank.gopay,
        ),
      ]);
      const note = 'Rp 50.000 sudah tercatat sebagai belanja GoPay';
      expect(find.text(note), findsOneWidget);
      expect(find.text('Rp 200.000'), findsOneWidget);
      // Subtotal hari memakai sisa top-up, bukan nominal baris.
      expect(find.text('Rp 150.000'), findsOneWidget);
      await tester.tap(find.text('Gopay'));
      await tester.pumpAndSettle();
      expect(find.text(note), findsNWidgets(2));
    },
  );
}
