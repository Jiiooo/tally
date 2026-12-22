import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/features/quick_entry/quick_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_ledger.dart';

void main() {
  // Berkas tersendiri: font asli mengubah ukuran teks untuk seluruh isolate tes.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = rootBundle.load('assets/fonts/PlusJakartaSans.ttf');
    await (FontLoader('Plus Jakarta Sans')..addFont(font)).load();
  });

  testWidgets('petunjuk catat cepat utuh di lebar 360dp', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ledger = LedgerController(FakeLedger(), now: () => fakeNow);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(body: QuickTextField(ledger: ledger)),
      ),
    );
    final hint = tester.renderObject<RenderParagraph>(find.textContaining('Kopi 20rb'));
    expect(hint.didExceedMaxLines, isFalse);
    // Sisa ruang untuk font sistem yang sedikit lebih lebar.
    final needed = hint.getMaxIntrinsicWidth(double.infinity);
    expect(needed, lessThanOrEqualTo(hint.constraints.maxWidth - 8));
  });
}
