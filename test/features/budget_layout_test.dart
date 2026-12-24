import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/budget/budget_screen.dart';
import 'package:expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeRepo;

void main() {
  // Berkas tersendiri: font asli mengubah ukuran teks untuk seluruh isolate tes.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id_ID');
    for (final (family, file) in const [
      ('Plus Jakarta Sans', 'PlusJakartaSans'),
      ('Bricolage Grotesque', 'BricolageGrotesque'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('360dp, teks ${scale}x: anggaran tanpa overflow, target 48dp', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Nominal sengaja panjang.
      final ledger = LedgerController(
        FakeLedger(
          items: [
            txn('a', 12345000, DateTime(2026, 12, 15, 10)),
            txn('b', 1200000, DateTime(2026, 12, 15, 10), categoryId: 'shop'),
          ],
          limits: {'food': 10000000, 'shop': 1500000},
        ),
        now: () => fakeNow,
      );
      await ledger.load();

      Future<void> show(Widget home, ThemeData theme) async {
        // Mulai dari pohon kosong agar posisi gulir sebelumnya tidak terbawa.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: ledger),
              ChangeNotifierProvider(
                create: (_) =>
                    SyncController(repository: FakeRepo(), userEmail: 'saya@example.com'),
              ),
            ],
            child: MaterialApp(theme: theme, home: home),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      for (final theme in [AppTheme.dark(), AppTheme.light()]) {
        await show(const DashboardScreen(), theme);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('shop')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        // Tombolnya di ujung panel, sesudah baris terakhir.
        final manage = find.text('Atur anggaran');
        await tester.scrollUntilVisible(manage, 200, scrollable: find.byType(Scrollable).first);
        expect(
          tester.getSize(find.ancestor(of: manage, matching: find.bySubtype<TextButton>())).height,
          greaterThanOrEqualTo(48),
        );
        expect(tester.takeException(), isNull);
      }

      await show(BudgetScreen(ledger: ledger), AppTheme.dark());
      expect(
        tester.getSize(find.byKey(const ValueKey('budget-food'))).height,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(find.byKey(const ValueKey('budget-food')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final target in [
        find.widgetWithText(ActionChip, 'juta'),
        find.widgetWithText(FilledButton, 'Simpan'),
        find.ancestor(of: find.text('Hapus anggaran'), matching: find.bySubtype<TextButton>()),
      ]) {
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      }
    });
  }
}
