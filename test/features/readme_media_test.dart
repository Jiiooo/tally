import 'dart:io';
import 'dart:ui' as ui;

import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/language.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:expense_tracker/data/bills.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/features/dashboard/card_stack.dart';
import 'package:expense_tracker/features/guide/guide.dart';
import 'package:expense_tracker/features/trends/trends_screen.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_ledger.dart';
import '../support/splash_harness.dart';

const move = Category(id: 'move', name: 'Transportasi', icon: 'directions_car', color: '#3B7EA1', systemKey: 'transport');
const bills = Category(id: 'bills', name: 'Tagihan & Pulsa', icon: 'receipt_long', color: '#5B8C3A', systemKey: 'bills');
const fun = Category(id: 'fun', name: 'Hiburan', icon: 'movie', color: '#C74375', systemKey: 'entertainment');
const other = Category(id: 'other', name: 'Lainnya', icon: 'more_horiz', color: '#8A8578', systemKey: 'other');

/// Membuat ulang gambar README (data rekaan, bahasa Inggris):
///
///     TALLY_README_MEDIA=/tmp/readme flutter test test/features/readme_media_test.dart
///
/// Isinya PNG layar dan `frames/` untuk GIF; perintah ffmpeg ada di `docs/SETUP.md`.
final _out = Platform.environment['TALLY_README_MEDIA'];

List<Txn> data() {
  var i = 0;
  final out = <Txn>[];
  void add(double a, DateTime at, String m, String c, [Bank b = Bank.mandiri, TxType t = TxType.qris]) =>
      out.add(txn('d${i++}', a, at, merchant: m, categoryId: c, bank: b, type: t));
  for (var m = 7; m <= 12; m++) {
    final k = [0.8, 1.05, 0.9, 1.2, 1.1, 1.0][m - 7];
    void d(int day, int h, double a, String n, String c, [Bank b = Bank.mandiri, TxType t = TxType.qris]) {
      if (m == 12 && day > 15) return;
      add((a * k / 500).round() * 500, DateTime(2026, m, day, h, 12), n, c, b, t);
    }
    add(289000, DateTime(2026, m, 12, 9, 5), 'Sample Electric', 'bills', Bank.mandiri, TxType.other);
    if (m >= 9) add(350000, DateTime(2026, m, 14, 8, 30), 'Sample Home Internet', 'bills', Bank.bni, TxType.transfer);
    d(1, 12, 42000, 'Sample Diner', 'food'); d(2, 19, 86000, 'Demo Noodle Bar', 'food', Bank.bni);
    d(3, 8, 25000, 'Sample Rides', 'move'); d(4, 13, 158000, 'Demo Store', 'shop', Bank.blu, TxType.card);
    d(5, 18, 64000, 'Sample Coffee', 'food'); d(6, 20, 50000, 'Demo Cinema', 'fun', Bank.blu, TxType.card);
    d(7, 19, 52000, 'Demo Soup House', 'food'); d(8, 12, 38000, 'Sample Diner', 'food'); d(9, 17, 214000, 'Sample Market', 'shop');
    d(10, 7, 100000, 'Sample Fuel', 'move', Bank.bni); d(11, 19, 73000, 'Demo Soup House', 'food');
    d(12, 7, 20000, 'Sample Rides', 'move'); d(12, 15, 61000, 'Demo Store', 'shop', Bank.blu, TxType.card);
    d(13, 21, 47000, 'Sample Pancakes', 'food', Bank.bni); d(13, 9, 40000, 'Demo Cinema', 'fun');
    d(14, 12, 36000, 'Sample Diner', 'food'); d(14, 20, 31000, 'Sample Pancakes', 'food');
    d(15, 13, 88000, 'Demo Store', 'shop', Bank.blu, TxType.card); d(15, 19, 55000, 'Sample Coffee', 'food');
    d(19, 12, 91000, 'Sample Market', 'shop'); d(23, 18, 67000, 'Demo Noodle Bar', 'food'); d(27, 8, 90000, 'Sample Fuel', 'move');
  }
  return out..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
}

void main() {
  final boundary = GlobalKey();
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en');
    for (final (family, file) in const [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Bricolage Grotesque', 'assets/fonts/BricolageGrotesque.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appLanguage = AppLanguage.en;
  });
  tearDown(() => appLanguage = AppLanguage.id);

  testWidgets('rekam', skip: _out == null, timeout: const Timeout(Duration(minutes: 4)), (tester) async {
    var n = 0;
    Future<void> frame() => tester.runAsync(() async {
          final r = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await r.toImage();
          final b = await image.toByteData(format: ui.ImageByteFormat.png);
          await (await File('$_out/frames/${'${n++}'.padLeft(4, '0')}.png').create(recursive: true)).writeAsBytes(b!.buffer.asUint8List());
          image.dispose();
        });
    // 80 ms per gambar = 12,5 gambar per detik.
    Future<void> roll(int ms) async {
      for (var t = 0; t < ms; t += 80) {
        await run(tester, 80);
        await frame();
      }
    }

    Future<void> drag(Offset from, Offset by, int ms) async {
      final g = await tester.startGesture(from);
      final steps = ms ~/ 80;
      for (var i = 1; i <= steps; i++) {
        for (var k = 1; k <= 5; k++) {
          final e = Curves.easeInOut.transform(((i - 1) * 5 + k) / (steps * 5));
          await g.moveTo(from + by * e);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await frame();
      }
      await tester.pump(const Duration(milliseconds: 120));
      await g.up();
    }

    final fake = FakeLedger(items: data(), limits: {'food': 700000, 'shop': 600000})
      ..cats = const [food, shop, move, bills, fun, other];
    await pumpSplash(tester, const AppShell(), size: const Size(360, 780), theme: AppTheme.dark(), boundary: boundary, data: fake);
    final ledger = tester.element(find.byType(AppShell)).read<LedgerController>();
    await ledger.saveBill(Bill(name: 'Sample Electric', pattern: 'sample electric', createdOn: billDay(fakeNow)));
    await roll(1120);
    await drag(const Offset(70, 420), const Offset(230, -40), 720);
    await roll(2500);
    await drag(tester.getCenter(find.byType(CardStack)), const Offset(-190, 0), 480);
    await roll(1040);
    await tester.tap(find.text('All').first, warnIfMissed: false);
    await roll(640);
    await drag(const Offset(180, 640), const Offset(0, -470), 800);
    await roll(720);
    await tester.tap(find.text('Yes, remind me'));
    await roll(1200);
    ScaffoldMessenger.of(tester.element(find.byType(AppShell))).clearSnackBars();
    await drag(const Offset(180, 300), const Offset(0, 420), 560);
    await roll(240);
    await tester.tap(find.byIcon(Icons.receipt_long_outlined).last);
    await roll(960);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => TrendsScreen(ledger: ledger)));
    await roll(1920);
    await tester.pumpAndSettle();
  });

  Future<void> still(WidgetTester tester, String name) => tester.runAsync(() async {
        final r = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await r.toImage(pixelRatio: 2);
        final b = await image.toByteData(format: ui.ImageByteFormat.png);
        await (await File('$_out/$name.png').create(recursive: true)).writeAsBytes(b!.buffer.asUint8List());
        image.dispose();
      });
  Future<LedgerController> open(WidgetTester tester, {ThemeData? theme}) async {
    final fake = FakeLedger(items: data(), limits: {'food': 700000, 'shop': 600000})
      ..cats = const [food, shop, move, bills, fun, other];
    await pumpSplash(tester, const AppShell(), size: const Size(400, 866), theme: theme ?? AppTheme.dark(), boundary: boundary, data: fake);
    final ledger = tester.element(find.byType(AppShell)).read<LedgerController>();
    await ledger.saveBill(Bill(name: 'Sample Electric', pattern: 'sample electric', createdOn: billDay(fakeNow)));
    await run(tester, 5000);
    await tester.pumpAndSettle();
    return ledger;
  }
  testWidgets('diam gelap', skip: _out == null, (tester) async {
    final ledger = await open(tester);
    await still(tester, 'summary');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -560));
    await tester.pumpAndSettle();
    await still(tester, 'bills-budgets');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.receipt_long_outlined).last);
    await tester.pumpAndSettle();
    await still(tester, 'transactions');
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => TrendsScreen(ledger: ledger)));
    await tester.pumpAndSettle();
    await still(tester, 'trends');
    nav.pop();
    await tester.pumpAndSettle();
    openGuide(tester.element(find.byType(AppShell)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await still(tester, 'guide');
  });
  testWidgets('diam terang', skip: _out == null, (tester) async {
    await open(tester, theme: AppTheme.light());
    await still(tester, 'light');
  });
}
