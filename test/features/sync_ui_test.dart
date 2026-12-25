import 'dart:async';

import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/settings/settings_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  late FakeGmail gmail;
  late FakeRepo repo;
  late List<bool> calls;
  var switched = 0;

  setUp(() {
    gmail = FakeGmail(['livin_qris']);
    repo = FakeRepo();
    calls = [];
    switched = 0;
  });

  Widget app(Widget home, {FakeLedger? ledger}) => MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LedgerController(ledger ?? FakeLedger())),
      ChangeNotifierProvider(
        create: (_) => SyncController(
          repository: repo,
          userEmail: 'saya@example.com',
          service: SyncService(
            repository: repo,
            connect: ({bool interactive = true}) async {
              calls.add(interactive);
              return gmail;
            },
          ),
          switchAccount: () async {
            switched++;
            gmail.address = 'saya@example.com';
          },
        ),
      ),
    ],
    child: MaterialApp(home: home),
  );

  testWidgets('sync otomatis saat dibuka dan saat resume, tanpa dialog', (
    tester,
  ) async {
    await tester.pumpWidget(app(const AppShell()));
    await tester.pumpAndSettle();
    expect(calls, [false]);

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
    await tester.pumpAndSettle();
    expect(calls, [false, false]);
  });

  testWidgets('sync otomatis menunggu muat pertama selesai', (tester) async {
    final gate = Completer<void>();
    await tester.pumpWidget(app(const AppShell(), ledger: FakeLedger()..gate = gate));
    await tester.pump();
    expect(calls, isEmpty);
    gate.complete();
    await tester.pumpAndSettle();
    expect(calls, [false]);
  });

  testWidgets(
    'tombol Sinkronkan menampilkan jumlah',
    (tester) async {
      await tester.pumpWidget(app(const SettingsScreen()));
      expect(find.text('Belum pernah sinkron'), findsOneWidget);
      await tester.tap(find.text('Sinkronkan'));
      await tester.pumpAndSettle();
      expect(calls, [true]);
      expect(find.text('Baru 1 · Diabaikan 0 · Gagal 0'), findsOneWidget);
      expect(find.textContaining('Sinkron terakhir'), findsOneWidget);
    },
  );

  testWidgets('akun berbeda: pesan jelas dan aksi ganti akun', (tester) async {
    gmail.address = 'lain@example.com';
    await tester.pumpWidget(app(const SettingsScreen()));
    await tester.tap(find.text('Sinkronkan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('lain@example.com'), findsOneWidget);
    expect(repo.transactions, isEmpty);

    await tester.ensureVisible(find.text('Ganti akun Gmail'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ganti akun Gmail'));
    await tester.pumpAndSettle();
    expect(switched, 1);
    expect(repo.transactions, hasLength(1));
  });

  testWidgets('Sinkronkan saat sync otomatis berjalan diulang interaktif', (
    tester,
  ) async {
    final gate = Completer<void>();
    gmail.gate = gate.future;
    await tester.pumpWidget(app(const AppShell()));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.tap(find.text('Sinkronkan'));
    await tester.pump();
    expect(find.text('Menyinkronkan…'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(calls, [false, true]);
    expect(find.text('Sinkronkan'), findsOneWidget);
  });

  // Regression: ISSUE-002 — "Sinkron terakhir" memakai zona perangkat, bukan WIB
  // Found by /qa on 2026-12-16
  testWidgets('Sinkron terakhir ditampilkan dalam WIB', (tester) async {
    repo.synced = DateTime.utc(2026, 12, 15, 3);
    await tester.pumpWidget(app(const SettingsScreen()));
    await tester.element(find.byType(SettingsScreen)).read<SyncController>().load();
    await tester.pumpAndSettle();
    expect(find.textContaining('10:00'), findsOneWidget);
  });
}
