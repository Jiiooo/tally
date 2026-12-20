import 'package:expense_tracker/core/floating_dock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host({int badge = 0, double width = 360}) {
    var sel = 0;
    return MaterialApp(
      theme: ThemeData(
          colorScheme: const ColorScheme.dark(
              primaryContainer: Color(0xFFC8F560), onPrimaryContainer: Color(0xFF14170A))),
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800)),
        child: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FloatingDock(
                  selectedIndex: sel,
                  onSelected: (i) => set(() => sel = i),
                  items: [
                    const DockItem(icon: Icons.home_outlined, label: 'Ringkasan'),
                    const DockItem(icon: Icons.receipt_long_outlined, label: 'Transaksi'),
                    DockItem(icon: Icons.fact_check_outlined, label: 'Perlu dicek', badge: badge),
                    const DockItem(icon: Icons.settings_outlined, label: 'Pengaturan'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('hanya tab aktif menampilkan label; pil berpindah dan melebar', (tester) async {
    await tester.pumpWidget(host());
    expect(find.text('Ringkasan'), findsOneWidget);
    expect(find.text('Transaksi'), findsNothing);
    final w0 = tester.getSize(find.byType(DecoratedBox).at(1)).width;

    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Transaksi'), findsOneWidget);
    expect(find.text('Ringkasan'), findsNothing);
    final pill = tester.getRect(find.ancestor(
        of: find.text('Transaksi'), matching: find.byType(DecoratedBox)).first);
    expect(pill.width, greaterThan(100));
    expect(pill.height, greaterThanOrEqualTo(48));
    expect(w0, greaterThan(100));
    final deco = tester.widget<DecoratedBox>(find.ancestor(
        of: find.text('Transaksi'), matching: find.byType(DecoratedBox)).first).decoration
        as BoxDecoration;
    expect(deco.color, const Color(0xFFC8F560));
  });

  testWidgets('tab lain tetap ≥ 48dp dan animasi berjalan tengah jalan', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    // Label baru sudah mulai muncul sebelum animasi selesai.
    expect(find.text('Pengaturan'), findsOneWidget);
    await tester.pumpAndSettle();
    final size = tester.getSize(find.byIcon(Icons.receipt_long_outlined));
    expect(size.width, 24);
    final tab = tester.getSize(find.ancestor(
        of: find.byIcon(Icons.receipt_long_outlined), matching: find.byType(SizedBox)).first);
    expect(tab.width, greaterThanOrEqualTo(48));
    expect(tab.height, greaterThanOrEqualTo(48));
  });

  testWidgets('semantics: tab terpilih ditandai, label lengkap', (tester) async {
    final h = tester.ensureSemantics();
    await tester.pumpWidget(host());
    expect(
        tester.getSemantics(find.bySemanticsLabel('Ringkasan')),
        matchesSemantics(
            label: 'Ringkasan', isSelected: true, hasSelectedState: true, isButton: true,
            hasTapAction: true, hasEnabledState: false));
    final other = tester.getSemantics(find.bySemanticsLabel('Pengaturan'));
    expect(other.flagsCollection.isSelected.toBoolOrNull() ?? false, isFalse);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    final now = tester.getSemantics(find.bySemanticsLabel('Pengaturan'));
    expect(now.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    h.dispose();
  });

  testWidgets('badge Perlu dicek tampil, berubah, dan dibaca TalkBack', (tester) async {
    final h = tester.ensureSemantics();
    await tester.pumpWidget(host(badge: 3));
    expect(find.text('3'), findsOneWidget);
    expect(find.bySemanticsLabel('Perlu dicek, 3 belum selesai'), findsOneWidget);
    await tester.pumpWidget(host(badge: 5));
    await tester.pumpAndSettle();
    expect(find.text('5'), findsOneWidget);
    expect(find.text('3'), findsNothing);
    await tester.pumpWidget(host(badge: 0));
    await tester.pumpAndSettle();
    expect(find.byType(Badge), findsNothing);
    h.dispose();
  });

  testWidgets('animasi tetap jalan saat disableAnimations', (tester) async {
    await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(disableAnimations: true), child: host()));
    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final mid = tester.getSize(find.ancestor(
        of: find.byIcon(Icons.receipt_long_outlined), matching: find.byType(SizedBox)).first).width;
    await tester.pumpAndSettle();
    final end = tester.getSize(find.ancestor(
        of: find.byIcon(Icons.receipt_long_outlined), matching: find.byType(SizedBox)).first).width;
    expect(mid, isNot(end));
  });

  for (final width in [360.0, 412.0]) {
    testWidgets('tanpa overflow saat berpindah tab (lebar ${width.toInt()})', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(width: width, badge: 3));
      for (final icon in [
        Icons.settings_outlined,
        Icons.fact_check_outlined,
        Icons.receipt_long_outlined,
        Icons.home_outlined,
      ]) {
        await tester.tap(find.byIcon(icon));
        for (var ms = 0; ms <= 500; ms += 25) {
          await tester.pump(const Duration(milliseconds: 25));
          expect(tester.takeException(), isNull, reason: '$icon @ ${ms}ms');
        }
      }
      // Ketukan beruntun sebelum animasi selesai.
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.byIcon(Icons.receipt_long_outlined));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        expect(tester.takeException(), isNull);
      }
    });
  }
}
