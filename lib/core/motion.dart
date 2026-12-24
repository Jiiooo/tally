import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Keputusan pengguna (DESIGN.md §6): animasi tetap berjalan walau Android diatur
/// "hapus animasi". Binding ini membuat semua AnimationController framework
/// (rute, sheet, animasi implisit) tidak memendekkan durasinya.
class TallyBinding extends WidgetsFlutterBinding {
  static TallyBinding? _instance;

  static void ensureInitialized() => _instance ??= TallyBinding();

  @override
  bool get disableAnimations => false;
}

/// true selagi splash menutupi aplikasi. Animasi masuk menunggu sampai terbuka.
/// `TickerMode` tidak cukup: ticker bisu yang dimulai saat build melompat ke akhir.
class CoverScope extends InheritedNotifier<ValueNotifier<bool>> {
  const CoverScope({super.key, required ValueNotifier<bool> super.notifier, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CoverScope>()?.notifier?.value ?? false;
}

/// Jalankan [action] sekali begitu penutup splash hilang. false (tanpa memanggil
/// apa pun) bila memang tidak tertutup.
bool afterReveal(BuildContext context, VoidCallback action) {
  final cover = context.getInheritedWidgetOfExactType<CoverScope>()?.notifier;
  if (cover == null || !cover.value) return false;
  void listen() {
    if (cover.value) return;
    cover.removeListener(listen);
    action();
  }

  cover.addListener(listen);
  return true;
}

/// Memutar controller masuk sekarang, atau begitu penutupnya hilang.
mixin RevealAware<T extends StatefulWidget> on State<T> {
  ValueListenable<bool>? _cover;
  VoidCallback? _waiting;

  void playWhenRevealed(AnimationController controller) {
    final cover = context.getInheritedWidgetOfExactType<CoverScope>()?.notifier;
    if (cover == null || !cover.value) {
      controller.forward(from: 0);
      return;
    }
    if (_waiting != null) return;
    void start() {
      if (cover.value) return;
      _stopWaiting();
      controller.forward(from: 0);
    }

    _cover = cover;
    cover.addListener(_waiting = start);
  }

  void _stopWaiting() {
    if (_waiting != null) _cover?.removeListener(_waiting!);
    _waiting = null;
  }

  @override
  void dispose() {
    _stopWaiting();
    super.dispose();
  }
}

/// Tombol/kartu mengecil sedikit saat ditekan.
class PressableScale extends StatefulWidget {
  const PressableScale({super.key, required this.child, this.scale = 0.96});
  final Widget child;
  final double scale;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => setState(() => _down = true),
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

/// Angka menghitung dari nilai yang sedang tampil (awal: 0) ke [value].
class CountUp extends StatefulWidget {
  const CountUp({super.key, required this.value, required this.builder});

  final double value;
  final Widget Function(BuildContext context, double shown) builder;

  static const duration = Duration(milliseconds: 900);

  @override
  State<CountUp> createState() => _CountUpState();
}

class _CountUpState extends State<CountUp> with SingleTickerProviderStateMixin, RevealAware {
  late final _c = AnimationController(
    vsync: this,
    duration: CountUp.duration,
    animationBehavior: AnimationBehavior.preserve,
  );
  double _from = 0;

  @override
  void initState() {
    super.initState();
    playWhenRevealed(_c);
  }

  double get _shown {
    if (_c.isCompleted) return widget.value;
    final t = Curves.easeOutExpo.transform(_c.value);
    return (_from + (widget.value - _from) * t).roundToDouble();
  }

  @override
  void didUpdateWidget(CountUp old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value) return;
    final t = Curves.easeOutExpo.transform(_c.value);
    _from = _c.isCompleted ? old.value : _from + (old.value - _from) * t;
    playWhenRevealed(_c);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedBuilder(animation: _c, builder: (context, _) => widget.builder(context, _shown));
}

/// Muncul sekali: naik sedikit sambil memudar masuk, dengan jeda [delay] ms.
class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.child, this.delay = 0});
  final Widget child;
  final int delay;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin, RevealAware {
  late final _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 420 + widget.delay),
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _a = CurvedAnimation(
    parent: _c,
    curve: Interval(widget.delay / (420 + widget.delay), 1, curve: Curves.easeOutCubic),
  );

  @override
  void initState() {
    super.initState();
    playWhenRevealed(_c);
  }

  @override
  void dispose() {
    _a.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _a,
        child: AnimatedBuilder(
          animation: _a,
          builder: (context, child) =>
              Transform.translate(offset: Offset(0, 16 * (1 - _a.value)), child: child),
          child: widget.child,
        ),
      );
}
