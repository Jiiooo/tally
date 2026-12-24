import 'package:flutter/material.dart';

import '../motion.dart';

/// Logo sungguhan yang bisa dituju splash.
class SplashTargets {
  final _states = <_SplashTargetState>[];

  /// Tempat logo yang sedang terlihat, dalam koordinat [ancestor].
  Rect? find(RenderBox ancestor) {
    for (final state in _states.reversed) {
      if (!state._visible) continue;
      final box = state.context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) continue;
      final rect = box.localToGlobal(Offset.zero, ancestor: ancestor) & box.size;
      if ((Offset.zero & ancestor.size).overlaps(rect)) return rect;
    }
    return null;
  }
}

class SplashScope extends InheritedWidget {
  const SplashScope({super.key, required this.targets, required super.child});

  final SplashTargets targets;

  @override
  bool updateShouldNotify(SplashScope old) => old.targets != targets;
}

/// Disembunyikan selama splash menutupi aplikasi, agar logo tidak tampil ganda.
class SplashTarget extends StatefulWidget {
  const SplashTarget({super.key, required this.child});

  final Widget child;

  @override
  State<SplashTarget> createState() => _SplashTargetState();
}

class _SplashTargetState extends State<SplashTarget> {
  SplashTargets? _targets;
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tab yang tidak dipilih bukan tujuan.
    _visible = Visibility.of(context);
    final targets = context.dependOnInheritedWidgetOfExactType<SplashScope>()?.targets;
    if (targets == _targets) return;
    _targets?._states.remove(this);
    _targets = targets?.._states.add(this);
  }

  @override
  void dispose() {
    _targets?._states.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Opacity(opacity: CoverScope.of(context) ? 0 : 1, child: widget.child);
}
