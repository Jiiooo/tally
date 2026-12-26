import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tally_logo.dart';
import 'language.dart';

/// Tarik-untuk-sinkron dengan garis tally: tiap garis muncul selagi ditarik,
/// lalu digambar berulang selama [onRefresh] berjalan.
class TallyRefresh extends StatefulWidget {
  const TallyRefresh({super.key, required this.onRefresh, required this.child});

  final Future<void> Function() onRefresh;
  final Widget child;

  static const threshold = 72.0;

  @override
  State<TallyRefresh> createState() => _TallyRefreshState();
}

class _TallyRefreshState extends State<TallyRefresh> with TickerProviderStateMixin {
  /// Jarak indikator, dalam piksel.
  late final _pull = AnimationController.unbounded(
      vsync: this, animationBehavior: AnimationBehavior.preserve);
  late final _loop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      animationBehavior: AnimationBehavior.preserve);
  bool _refreshing = false;

  @override
  void dispose() {
    _pull.dispose();
    _loop.dispose();
    super.dispose();
  }

  void _drag(double delta) {
    final before = _pull.value;
    _pull.value = (before + delta).clamp(0.0, TallyRefresh.threshold * 1.6);
    if (before < TallyRefresh.threshold && _pull.value >= TallyRefresh.threshold) {
      HapticFeedback.mediumImpact();
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (_refreshing || n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is OverscrollNotification && n.overscroll < 0 && n.dragDetails != null) {
      _drag(-n.overscroll * 0.5);
    } else if (n is ScrollUpdateNotification && _pull.value > 0 && n.dragDetails != null) {
      _drag(-(n.scrollDelta ?? 0));
    } else if (n is ScrollEndNotification && _pull.value > 0) {
      _release();
    }
    return false;
  }

  Future<void> _release() async {
    if (_pull.value < TallyRefresh.threshold) {
      _settle(0);
      return;
    }
    setState(() => _refreshing = true);
    _settle(TallyRefresh.threshold);
    _loop.repeat();
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        _loop.stop();
        setState(() => _refreshing = false);
        _settle(0);
      }
    }
  }

  void _settle(double to) =>
      _pull.animateTo(to, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context)
            .copyWith(overscroll: false, physics: const AlwaysScrollableScrollPhysics(
                parent: ClampingScrollPhysics())),
        child: AnimatedBuilder(
          animation: Listenable.merge([_pull, _loop]),
          child: widget.child,
          builder: (context, child) {
            final pull = _pull.value.clamp(0.0, double.infinity);
            return ClipRect(
              child: Stack(children: [
                Transform.translate(offset: Offset(0, pull), child: child),
                if (pull > 0)
                  Positioned(
                    top: pull - 56,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Semantics(
                        label: _refreshing ? tr('Menyinkronkan', 'Syncing') : tr('Tarik untuk sinkron', 'Pull to sync'),
                        child: ExcludeSemantics(
                          child: TallyLogo(
                            size: 44,
                            progress: _refreshing
                                ? _loop.value
                                : pull / TallyRefresh.threshold,
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            );
          },
        ),
      ),
    );
  }
}
