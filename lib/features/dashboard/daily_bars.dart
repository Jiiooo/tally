import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/language.dart';

/// Batang pengeluaran harian yang tumbuh bertahap. Ketuk/geser untuk nominalnya.
class DailyBars extends StatefulWidget {
  const DailyBars(
      {super.key, required this.values, required this.color, this.today, this.height = 128});

  /// Tinggi batang, di luar ringkasan dan label tanggal.
  final double height;

  final List<double> values;
  final Color color;

  /// Tanggal hari ini (1..) bila bulan yang tampil adalah bulan berjalan.
  final int? today;

  @override
  State<DailyBars> createState() => _DailyBarsState();
}

class _DailyBarsState extends State<DailyBars> with SingleTickerProviderStateMixin, RevealAware {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    animationBehavior: AnimationBehavior.preserve,
  );
  int? _selected;

  @override
  void initState() {
    super.initState();
    playWhenRevealed(_c);
  }

  @override
  void didUpdateWidget(DailyBars old) {
    super.didUpdateWidget(old);
    if (listEquals(old.values, widget.values)) return;
    _selected = null;
    playWhenRevealed(_c);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _pick(double x, double width) {
    final i = (x / width * widget.values.length).floor().clamp(0, widget.values.length - 1);
    if (i == _selected) return;
    HapticFeedback.selectionClick();
    setState(() => _selected = i);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final label = theme.textTheme.labelMedium!.copyWith(color: cs.onSurfaceVariant);
    final values = widget.values;
    var peak = 0;
    for (var i = 1; i < values.length; i++) {
      if (values[i] > values[peak]) peak = i;
    }
    final max = values[peak];
    final picked = _selected;
    final summary = picked != null
        ? tr('Tanggal ${picked + 1}: ${Fmt.rupiah(values[picked])}',
            'The ${ordinal(picked + 1)}: ${Fmt.rupiah(values[picked])}')
        : max <= 0
            ? tr('Belum ada pengeluaran bulan ini.', 'No spending yet this month.')
            : tr('Tertinggi ${Fmt.rupiah(max)} pada tanggal ${peak + 1}.',
            'Highest was ${Fmt.rupiah(max)} on the ${ordinal(peak + 1)}.');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(summary, style: label),
      const SizedBox(height: 12),
      LayoutBuilder(
        builder: (context, box) => ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _pick(d.localPosition.dx, box.maxWidth),
            onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, box.maxWidth),
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size(box.maxWidth, widget.height),
                painter: _BarsPainter(
                  values: values,
                  max: max <= 0 ? 1 : max,
                  grow: _c,
                  selected: picked,
                  today: widget.today,
                  color: widget.color,
                  todayColor: cs.onSurface,
                  track: cs.surfaceContainer,
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      ExcludeSemantics(
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (final d in [1, 8, 15, 22, values.length]) Text('$d', style: label),
        ]),
      ),
    ]);
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.values,
    required this.max,
    required this.grow,
    required this.selected,
    required this.today,
    required this.color,
    required this.todayColor,
    required this.track,
  }) : super(repaint: grow);

  final List<double> values;
  final double max;
  final Animation<double> grow;
  final int? selected;
  final int? today;
  final Color color, todayColor, track;

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / values.length;
    final w = math.max(2.0, slot * 0.64);
    final radius = Radius.circular(w / 2);
    for (var i = 0; i < values.length; i++) {
      // Tiap batang mulai sedikit setelah yang sebelumnya.
      final t = ((grow.value - i / values.length * 0.5) / 0.5).clamp(0.0, 1.0);
      final h = math.max(w, size.height * values[i] / max) * Curves.easeOutBack.transform(t);
      final x = slot * i + (slot - w) / 2;
      final empty = values[i] <= 0;
      final dim = selected != null && selected != i;
      canvas.drawRRect(
        RRect.fromLTRBR(x, size.height - (empty ? w : h), x + w, size.height, radius),
        Paint()
          ..color = empty
              ? track
              : (i + 1 == today ? todayColor : color).withValues(alpha: dim ? 0.35 : 1),
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.selected != selected || old.color != color || !listEquals(old.values, values);
}
