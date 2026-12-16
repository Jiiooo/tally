import 'package:expense_tracker/core/formatters.dart';
import 'package:expense_tracker/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  test('rupiah format', () {
    expect(Fmt.rupiah(147000), 'Rp 147.000');
    expect(Fmt.rupiah(414226.69), 'Rp 414.226,69');
  });

  test('tanggal Indonesia', () {
    expect(Fmt.date(DateTime(2026, 12, 15)), '15 Des 2026');
  });

  testWidgets('tanpa --dart-define: pesan konfigurasi, bukan crash', (tester) async {
    await tester.pumpWidget(const ExpenseTrackerApp());
    expect(find.textContaining('Konfigurasi belum diisi'), findsOneWidget);
  });
}
