import 'package:expense_tracker/features/settings/gmail_debug_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tombol debug Gmail tampil dan belum ada laporan', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GmailDebugSection())));
    expect(find.text('Cek email bank di Gmail'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
  });
}
