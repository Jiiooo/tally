import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'language.dart';

/// Satu tujuan di dok navigasi.
class DockItem {
  const DockItem({required this.icon, required this.label, this.badge = 0});
  final IconData icon;

  /// Label lengkap: dipakai TalkBack dan teks pil aktif.
  final String label;

  /// Jumlah item belum selesai; 0 = tanpa lencana.
  final int badge;
}

/// Dok navigasi melayang "pil melebar" (DESIGN.md §5 Dok navigasi).
/// Tab aktif melebar menjadi pil lime berisi ikon + label; tab lain hanya ikon.
/// Animasi pegas ~450 ms, tidak dikurangi oleh pengaturan "hapus animasi" Android.
class FloatingDock extends StatefulWidget {
  const FloatingDock({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<DockItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const height = 64.0;
  static const bottomGap = 12.0;
  static const sideMargin = 16.0;
  static const _inactiveWidth = 56.0;
  static const _pad = 7.0;
  static const duration = Duration(milliseconds: 450);

  /// cubic-bezier(.34, 1.56, .64, 1): sedikit memantul melewati target.
  static const spring = Cubic(.34, 1.56, .64, 1);

  /// Tinggi yang dipesan dok dari tepi bawah layar (di luar safe area).
  static const reserved = height + bottomGap;

  @override
  State<FloatingDock> createState() => _FloatingDockState();
}

class _FloatingDockState extends State<FloatingDock> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: FloatingDock.duration,
    value: 1,
    animationBehavior: AnimationBehavior.preserve,
  );
  late List<double> _from = _targets(widget.selectedIndex);
  late List<double> _to = _from;

  List<double> _targets(int sel) =>
      [for (var i = 0; i < widget.items.length; i++) i == sel ? 1.0 : 0.0];

  /// Nilai mentah item i (0 = ikon saja, 1 = pil penuh); bisa melewati 1 saat memantul.
  double _raw(int i, double t) => _from[i] + (_to[i] - _from[i]) * t;

  /// Lebar tiap tab pada nilai pegas [geo]. Saat memantul jumlahnya bisa
  /// melebihi [maxWidth]; bagian di atas lebar ikon diskalakan proporsional
  /// agar total pas, dengan batas bawah 0.9 × lebar ikon.
  List<double> _fitWidths(double extra, double maxWidth, double geo) {
    const base = FloatingDock._inactiveWidth;
    const minW = base * 0.9;
    final n = widget.items.length;
    final w = [
      for (var i = 0; i < n; i++)
        math.max(minW, base + extra * _raw(i, geo).clamp(-0.05, 1.12)),
    ];
    final sum = w.fold<double>(0, (a, b) => a + b);
    if (sum <= maxWidth) return w;
    final over = sum - maxWidth;
    final room = w.fold<double>(0, (a, b) => a + (b - minW));
    if (room <= 0) return w;
    final k = (1 - over / room).clamp(0.0, 1.0);
    return [for (final x in w) minW + (x - minW) * k];
  }

  @override
  void didUpdateWidget(FloatingDock old) {
    super.didUpdateWidget(old);
    if (old.selectedIndex != widget.selectedIndex) {
      // Mulai dari posisi saat ini agar ketukan beruntun tetap mulus.
      final t = FloatingDock.spring.transform(_c.value);
      _from = [for (var i = 0; i < _from.length; i++) _raw(i, t)];
      _to = _targets(widget.selectedIndex);
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _tap(int i) {
    if (i == widget.selectedIndex) return;
    HapticFeedback.selectionClick();
    widget.onSelected(i);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final n = widget.items.length;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.tabBar,
      child: Container(
        height: FloatingDock.height,
        padding: const EdgeInsets.all(FloatingDock._pad),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(FloatingDock.height / 2),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 24,
                offset: const Offset(0, 8)),
          ],
        ),
        child: LayoutBuilder(builder: (context, box) {
          final extra = (box.maxWidth - n * FloatingDock._inactiveWidth).clamp(0.0, 400.0);
          return AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final geo = FloatingDock.spring.transform(_c.value);
              final soft = Curves.easeOutCubic.transform(_c.value);
              final widths = _fitWidths(extra, box.maxWidth, geo);
              return Row(children: [
                for (var i = 0; i < n; i++)
                  _DockTab(
                    item: widget.items[i],
                    selected: i == widget.selectedIndex,
                    // Lebar mengikuti pegas, warna & label dijepit 0..1.
                    width: widths[i],
                    color: (_from[i] + (_to[i] - _from[i]) * soft).clamp(0.0, 1.0),
                    onTap: () => _tap(i),
                  ),
              ]);
            },
          );
        }),
      ),
    );
  }
}

class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.item,
    required this.selected,
    required this.width,
    required this.color,
    required this.onTap,
  });

  final DockItem item;
  final bool selected;
  final double width;

  /// 0 = tidak aktif, 1 = aktif penuh (untuk warna, label).
  final double color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.labelLarge!;
    final fg = Color.lerp(cs.onSurfaceVariant, cs.onPrimaryContainer, color)!;
    final badgeText = item.badge > 99 ? '99+' : '${item.badge}';
    final label = item.badge > 0 ? tr('${item.label}, ${item.badge} belum selesai', '${item.label}, ${item.badge} unfinished') : item.label;

    Widget icon = Icon(item.icon, size: 24, color: fg);
    icon = Transform.scale(scale: selected ? 1 + 0.18 * math.sin(math.pi * color) : 1, child: icon);
    if (item.badge > 0) {
      icon = Badge(
        label: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          switchInCurve: Curves.easeOutBack,
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
          child: Text(badgeText, key: ValueKey(badgeText)),
        ),
        backgroundColor: cs.secondary,
        textColor: cs.onSecondary,
        child: icon,
      );
    }

    return Semantics(
      role: SemanticsRole.tab,
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: width.clamp(0.0, 1000.0),
          height: 48,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color.lerp(Colors.transparent, cs.primaryContainer, color),
              borderRadius: BorderRadius.circular(24),
            ),
            child: ClipRect(
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                icon,
                if (color > 0.01)
                  Flexible(
                    child: Opacity(
                      opacity: color,
                      child: Transform.translate(
                        offset: Offset(8 * (1 - color), 0),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(item.label,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.fade,
                              style: text.copyWith(color: cs.onPrimaryContainer)),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
