import 'dart:async';

import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/tally_refresh.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:expense_tracker/features/guide/guide.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

const reading = 'Sedang membaca email bank';
const idle = 'Belum ada transaksi';

/// Pembacaan checkpoint bisa ditahan.
class _Repo extends FakeRepo {
  Completer<void>? historyGate;

  Object? historyError;

  @override
  Future<DateTime?> lastSyncedAt() async {
    if (historyError != null) throw historyError!;
    await historyGate?.future;
    return synced;
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  late FakeGmail gmail;
  late _Repo repo;
  late FakeLedger ledger;
  late Completer<void> search;
  var authorized = true;
  final calls = <bool>[];

  setUp(() {
    gmail = FakeGmail([]);
    repo = _Repo();
    ledger = FakeLedger(items: []);
    authorized = true;
    calls.clear();
  });

  Widget app() {
    search = Completer<void>();
    gmail.gate = search.future;
    return MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LedgerController(ledger, now: () => fakeNow)),
          ChangeNotifierProvider(
            create: (_) => SyncController(
              repository: repo,
              userEmail: 'saya@example.com',
              service: SyncService(
                repository: repo,
                connect: ({bool interactive = true}) async {
                calls.add(interactive);
                return authorized ? gmail : null;
              },
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: AppShell()),
    );
  }

  // Indikatornya berulang terus, jadi pumpAndSettle tidak bisa dipakai selagi membaca.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openTab(WidgetTester tester, IconData icon) async {
    await tester.tap(find.byIcon(icon));
    await settle(tester);
  }

  testWidgets('sinkron pertama: Ringkasan dan Transaksi bilang sedang membaca', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.text(reading), findsOneWidget);
    expect(find.textContaining('90 hari terakhir. Transaksimu'), findsOneWidget);
    expect(find.text(idle), findsNothing);
    expect(find.bySemanticsLabel('Sedang memuat'), findsOneWidget);
    // Input cepat, tombol tambah, dan tarik-untuk-sinkron tetap ada.
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.byType(TallyRefresh), findsOneWidget);

    await openTab(tester, Icons.receipt_long_outlined);
    expect(find.text(reading), findsOneWidget);
    expect(find.text(idle), findsNothing);

    await openTab(tester, Icons.fact_check_outlined);
    expect(find.textContaining('Email yang perlu dicek muncul'), findsOneWidget);
    expect(find.text('Semuanya beres'), findsNothing);
    semantics.dispose();
  });

  testWidgets('tidak ada kilasan teks kosong sampai data termuat', (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);
    final data = ledger.gate = Completer<void>();
    ledger.items = sampleTransactions();
    search.complete();
    await settle(tester);
    expect(repo.synced, isNotNull);
    expect(find.text(reading), findsOneWidget);
    expect(find.text(idle), findsNothing);

    data.complete();
    await tester.pumpAndSettle();
    expect(find.text(reading), findsNothing);
    expect(find.text(idle), findsNothing);
    await openTab(tester, Icons.receipt_long_outlined);
    expect(find.text('Warung Contoh'), findsOneWidget);
  });

  testWidgets('tidak ada kilasan teks kosong sebelum sinkron mulai', (tester) async {
    final history = repo.historyGate = Completer<void>();
    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.text(idle), findsNothing);
    history.complete();
    await settle(tester);
    expect(find.text(reading), findsOneWidget);
  });

  testWidgets('selesai tanpa transaksi: kembali ke teks kosong', (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);
    search.complete();
    await tester.pumpAndSettle();
    expect(find.text(reading), findsNothing);
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('sinkron gagal: tidak tersangkut', (tester) async {
    gmail.searchError = Exception('putus');
    await tester.pumpWidget(app());
    await settle(tester);
    search.complete();
    await tester.pumpAndSettle();
    expect(repo.synced, isNull);
    expect(find.text(reading), findsNothing);
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('muat ulang gagal: tidak tersangkut', (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);
    ledger.readError = Exception('putus');
    search.complete();
    await tester.pumpAndSettle();
    expect(find.text(reading), findsNothing);
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('butuh izin Gmail: teks kosong biasa', (tester) async {
    // Tanpa catatan ini panduan terbuka sendiri dan menutupi teksnya.
    SharedPreferences.setMockInitialValues({guideDoneKey(''): true});
    authorized = false;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text(reading), findsNothing);
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('akun Gmail tidak cocok: teks kosong biasa', (tester) async {
    gmail.address = 'lain@example.com';
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text(reading), findsNothing);
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('akun yang sudah pernah sinkron tidak berubah', (tester) async {
    repo.synced = DateTime.utc(2026, 12, 14);
    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text(reading), findsNothing);
    expect(find.text(idle), findsOneWidget);
    search.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('akun baru dengan anggaran juga melihat sedang membaca', (tester) async {
    ledger = FakeLedger(items: [], limits: {'food': 100000});
    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.text(reading), findsOneWidget);
    expect(find.text(idle), findsNothing);
    search.complete();
    await tester.pumpAndSettle();
    expect(find.text(idle), findsOneWidget);
  });

  void resume(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  testWidgets('muat ulang yang tersusul tidak memunculkan teks kosong', (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);
    final first = ledger.gate = Completer<void>();
    search.complete();
    await settle(tester);
    // Muat kedua (seperti tarik-untuk-segarkan) menyusul yang pertama.
    final second = ledger.gate = Completer<void>();
    unawaited(tester.element(find.byType(AppShell)).read<LedgerController>().load());
    first.complete();
    await settle(tester);
    expect(find.text(reading), findsOneWidget);
    expect(find.text(idle), findsNothing);
    second.complete();
    await tester.pumpAndSettle();
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('resume sebelum riwayat terbaca: tetap sedang membaca', (tester) async {
    final history = repo.historyGate = Completer<void>();
    await tester.pumpWidget(app());
    await settle(tester);
    resume(tester);
    await settle(tester);
    expect(find.text(idle), findsNothing);
    history.complete();
    await settle(tester);
    expect(find.text(reading), findsOneWidget);
    search.complete();
    await tester.pumpAndSettle();
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('Sinkronkan selagi riwayat dibaca tidak hilang', (tester) async {
    final history = repo.historyGate = Completer<void>();
    await tester.pumpWidget(app());
    await settle(tester);
    resume(tester);
    await settle(tester);
    await tester.tap(find.byTooltip('Sinkronkan Gmail'));
    history.complete();
    search.complete();
    await tester.pumpAndSettle();
    expect(calls.first, isTrue);
  });

  testWidgets('riwayat gagal dibaca lalu dicoba lagi: sedang membaca', (tester) async {
    repo.historyError = Exception('offline');
    authorized = false;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text(idle), findsOneWidget);
    repo.historyError = null;
    authorized = true;
    resume(tester);
    await settle(tester);
    expect(find.text(reading), findsOneWidget);
    search.complete();
    await tester.pumpAndSettle();
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('riwayat menggantung: kembali ke teks kosong', (tester) async {
    repo.historyGate = Completer<void>();
    authorized = false;
    await tester.pumpWidget(app());
    await tester.pump(const Duration(seconds: 25));
    await tester.pumpAndSettle();
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('layar pendek dengan huruf besar tidak meluap', (tester) async {
    tester.view.physicalSize = const Size(360, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(app());
    await settle(tester);
    expect(tester.takeException(), isNull);
    await openTab(tester, Icons.receipt_long_outlined);
    expect(tester.takeException(), isNull);
  });
}
