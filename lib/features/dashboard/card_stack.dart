import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

/// Kartu bertumpuk yang digeser horizontal dengan pegas. Kartu belakang mengintip
/// di kanan lalu membesar saat maju. [builder] menerima `showDetail` = false untuk
/// kartu yang hanya mengintip.
class CardStack extends StatefulWidget {
  const CardStack({
    super.key,
    required this.count,
    required this.index,
    required this.onChanged,
    required this.builder,
    this.height = 196,
  });

  final int count;
  final int index;
  final ValueChanged<int> onChanged;
  final Widget Function(BuildContext context, int i, bool showDetail) builder;
  final double height;

  static const peek = 14.0;

  @override
  State<CardStack> createState() => _CardStackState();
}

class _CardStackState extends State<CardStack> with SingleTickerProviderStateMixin {
  /// Posisi dalam satuan kartu.
  late final _pos = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
    animationBehavior: AnimationBehavior.preserve,
  );
  static final _spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 320, ratio: 0.78);
  int _target = 0;
  int _start = 0;

  @override
  void initState() {
    super.initState();
    _target = widget.index;
  }

  @override
  void didUpdateWidget(CardStack old) {
    super.didUpdateWidget(old);
    final index = widget.index.clamp(0, widget.count - 1);
    if (index != _target) _settle(index, 0);
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  void _settle(int target, double velocity) {
    _target = target;
    _pos.animateWith(SpringSimulation(_spring, _pos.value, target.toDouble(), velocity,
        snapToEnd: true));
  }

  void _end(double velocity) {
    final aim = (_pos.value + velocity * 0.18).round();
    final target = aim.clamp(_start - 1, _start + 1).clamp(0, widget.count - 1);
    final changed = target != widget.index;
    _settle(target, velocity);
    if (changed) {
      HapticFeedback.lightImpact();
      widget.onChanged(target);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth - CardStack.peek * 2;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            _pos.stop();
            _start = _pos.value.round();
          },
          onHorizontalDragUpdate: (d) {
            var step = -d.delta.dx / width;
            // Karet di ujung tumpukan.
            if (_pos.value < 0 || _pos.value > widget.count - 1) step *= 0.3;
            _pos.value += step;
          },
          onHorizontalDragEnd: (d) => _end(-d.velocity.pixelsPerSecond.dx / width),
          onHorizontalDragCancel: () => _settle(_target, 0),
          child: SizedBox(
            height: widget.height,
            child: AnimatedBuilder(
              animation: _pos,
              builder: (context, _) => Stack(
                clipBehavior: Clip.none,
                children: [
                  // Yang paling belakang digambar dulu.
                  for (var i = widget.count - 1; i >= 0; i--)
                    if (_visible(i - _pos.value)) _card(context, i, i - _pos.value, width),
                ],
              ),
            ),
          ),
        );
      });

  bool _visible(double d) => d > -0.98 && d < 2.5;

  Widget _card(BuildContext context, int i, double d, double width) {
    final behind = math.max(0.0, d);
    final dx = d < 0 ? d * (width + 48) : behind * CardStack.peek;
    return Positioned(
      key: ValueKey(i),
      left: 0,
      top: 0,
      bottom: 0,
      width: width,
      child: Transform.translate(
        offset: Offset(dx, 0),
        child: Transform.rotate(
          angle: math.min(0.0, d) * 0.1,
          child: Transform.scale(
            scale: 1 - behind * 0.07,
            alignment: Alignment.centerRight,
            child: ExcludeSemantics(
              excluding: d.abs() >= 0.5,
              child: widget.builder(context, i, d < 0.99),
            ),
          ),
        ),
      ),
    );
  }
}
