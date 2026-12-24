import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/motion.dart';
import '../../data/trends.dart';

/// Batang per bulan yang tumbuh bertahap seperti `DailyBars`. Bulan "data
/// sebagian" diarsir, bulan berjalan hanya bergaris tepi; rata-rata berupa garis
/// putus-putus. Bila [onSelect] diisi, ketuk atau geser memilih bulan.
class TrendBars extends StatefulWidget {
  const TrendBars({
    super.key,
    required this.months,
    required this.values,
    required this.color,
    required this.height,
    this.average,
    this.selected,
    this.onSelect,
  });

  final List<TrendMonth> months;
  final List<double> values;
  final Color color;
  final double height;
  final double? average;
  final int? selected;
  final ValueChanged<int>? onSelect;

  @override
  State<TrendBars> createState() => _TrendBarsState();
}

class _TrendBarsState extends State<TrendBars> with SingleTickerProviderStateMixin, RevealAware {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void initState() {
    super.initState();
    playWhenRevealed(_c);
  }

  @override
  void didUpdateWidget(TrendBars old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.values, widget.values)) playWhenRevealed(_c);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _pick(double x, double width) {
    final n = widget.values.length;
    final i = (x / width * n).floor().clamp(0, n - 1);
    if (i == widget.selected) return;
    HapticFeedback.selectionClick();
    widget.onSelect!(i);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final chart = RepaintBoundary(
        child: CustomPaint(
          size: Size(box.maxWidth, widget.height),
          painter: _TrendPainter(
            values: widget.values,
            partial: [for (final m in widget.months) m.partial],
            running: [for (final m in widget.months) m.running],
            average: widget.average,
            selected: widget.selected,
            grow: _c,
            color: widget.color,
            line: cs.onSurface,
          ),
        ),
      );
      if (widget.onSelect == null) return chart;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _pick(d.localPosition.dx, box.maxWidth),
        onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, box.maxWidth),
        child: chart,
      );
    });
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.values,
    required this.partial,
    required this.running,
    required this.average,
    required this.selected,
    required this.grow,
    required this.color,
    required this.line,
  }) : super(repaint: grow);

  final List<double> values;
  final List<bool> partial, running;
  final double? average;
  final int? selected;
  final Animation<double> grow;
  final Color color, line;

  @override
  void paint(Canvas canvas, Size size) {
    var max = average ?? 0;
    for (final v in values) {
      max = math.max(max, v);
    }
    if (max <= 0) max = 1;
    final slot = size.width / values.length;
    final w = math.min(slot * 0.64, 40.0);
    for (var i = 0; i < values.length; i++) {
      final t = ((grow.value - i / values.length * 0.5) / 0.5).clamp(0.0, 1.0);
      final h = math.max(3.0, size.height * math.max(0, values[i]) / max) *
          Curves.easeOutBack.transform(t);
      final x = slot * i + (slot - w) / 2;
      final alpha = selected != null && selected != i ? 0.45 : 1.0;
      final ink = color.withValues(alpha: alpha);
      final bar = RRect.fromLTRBAndCorners(x, size.height - h, x + w, size.height,
          topLeft: const Radius.circular(4), topRight: const Radius.circular(4));
      if (running[i] || partial[i]) {
        canvas.drawRRect(bar, Paint()..color = color.withValues(alpha: alpha * 0.22));
        if (partial[i]) {
          canvas.save();
          canvas.clipRRect(bar);
          final hatch = Paint()
            ..color = ink
            ..strokeWidth = 2;
          for (var y = size.height - h; y < size.height + w; y += 7) {
            canvas.drawLine(Offset(x, y), Offset(x + w, y - w), hatch);
          }
          canvas.restore();
        }
        if (running[i]) {
          canvas.drawRRect(
              bar.deflate(1),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2
                ..color = ink);
        }
      } else {
        canvas.drawRRect(bar, Paint()..color = ink);
      }
    }
    if (average case final a? when a > 0) {
      final y = size.height - size.height * a / max;
      final dash = Paint()
        ..color = line
        ..strokeWidth = 1.5;
      for (var x = 0.0; x < size.width; x += 9) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 5, size.width), y), dash);
      }
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.selected != selected ||
      old.color != color ||
      old.line != line ||
      old.average != average ||
      !listEquals(old.values, values) ||
      !listEquals(old.partial, partial) ||
      !listEquals(old.running, running);
}
