import 'dart:io';
import 'dart:ui' as ui;

import 'package:expense_tracker/core/app_shell.dart';
import 'package:expense_tracker/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/splash_harness.dart';

/// Gambar splash tiap 100 ms, untuk dilihat mata. Mati secara bawaan:
/// `TALLY_SPLASH_FRAMES=<folder> flutter test test/features/splash_filmstrip_test.dart`
void main() {
  final folder = Platform.environment['TALLY_SPLASH_FRAMES'];
  final boundary = GlobalKey();

  setUpAll(() async {
    if (folder == null) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id_ID');
    for (final (family, file) in const [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Bricolage Grotesque', 'assets/fonts/BricolageGrotesque.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> shot(WidgetTester tester, String name) => tester.runAsync(() async {
    final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$folder/$name.png');
    await file.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });

  testWidgets('tanpa sentuhan', skip: folder == null, (tester) async {
    await pumpSplash(tester, const AppShell(), boundary: boundary);
    for (var ms = 0; ms <= 2200; ms += 100) {
      await shot(tester, 'auto-${'$ms'.padLeft(4, '0')}');
      await run(tester, 100);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('tema terang', skip: folder == null, (tester) async {
    await pumpSplash(tester, const AppShell(), boundary: boundary, theme: AppTheme.light());
    await run(tester, 1500);
    for (var ms = 1500; ms <= 2000; ms += 100) {
      await shot(tester, 'light-$ms');
      await run(tester, 100);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('gesekan jari', skip: folder == null, (tester) async {
    await pumpSplash(tester, const AppShell(), boundary: boundary);
    await run(tester, 1000);
    final finger = await tester.startGesture(const Offset(40, 450));
    var frame = 0;
    // Pelan melintasi senar, lalu mengayun ke bawah.
    for (var i = 1; i <= 36; i++) {
      final x = i <= 24 ? 40.0 + i * 11 : 304.0 - (i - 24) * 12;
      final y = i <= 24 ? 450.0 - i * 4 : 354.0 + (i - 24) * 22;
      await finger.moveTo(Offset(x, y));
      await run(tester, 32);
      if (i % 4 == 0) await shot(tester, 'drag-${'${frame++}'.padLeft(2, '0')}');
    }
    await finger.up();
    await run(tester, 80);
    await shot(tester, 'drag-release');
    await tester.tapAt(const Offset(90, 650));
    await run(tester, 180);
    await shot(tester, 'drag-tap');
    await tester.pumpAndSettle();
  });
}
