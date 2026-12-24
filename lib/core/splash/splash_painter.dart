import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode, lerpDouble;

import 'package:flutter/material.dart';

import '../../parsers/bank_parser.dart';
import '../bank_style.dart';
import '../tally_logo.dart';
import 'splash_physics.dart';

/// Latar splash: selalu gelap, sama dengan `launch_background`.
const splashBackground = Color(0xFF101114);

/// Senar redup; sama dengan `drawable/splash_strings.xml`.
const splashDim = Color(0xFF2C2F36);

/// Lini masa dan keadaan yang digambar; dimajukan sekali per frame.
class SplashScene extends ChangeNotifier {
  SplashScene({void Function()? onPluck}) : physics = SplashPhysics(onPluck: onPluck);

  /// Paling cepat keluar; keluar selesai 0,6 detik kemudian.
  static const exitFrom = 1.40;
  static const exitLength = 0.60;

  /// Jeda setelah jari terakhir diangkat.
  static const rest = 0.7;

  static const runGap = 0.11;
  static const runLength = 0.30;

  /// Bagian lari cahaya saat menyentuh ujung bawah.
  static const _landing = 0.42;
  static const slashFrom = 0.60;
  static const slashLength = 0.30;

  final SplashPhysics physics;
  double clock = 0;
  double? exitAt;
  double _lastLift = double.negativeInfinity;
  bool _touched = false;

  /// Tempat logo sungguhan, dalam koordinat splash; null = memudar di tengah.
  Rect? target;

  /// Kotak lime yang terakhir digambar.
  Rect? tile;

  final _landed = List.filled(4, false);
  final _plucked = List.filled(4, false);
  bool _slashed = false;

  /// 0..1 selama keluar.
  double get exit =>
      exitAt == null ? 0 : ((clock - exitAt!) / exitLength).clamp(0.0, 1.0).toDouble();

  bool get exiting => exitAt != null;
  bool get done => exit >= 1;

  Size get size => physics.size;
  Offset get center => size.center(Offset.zero);
  Rect get markRect =>
      Rect.fromCenter(center: center, width: SplashPhysics.markSide, height: SplashPhysics.markSide);

  static double _span(double t, double from, double length) =>
      ((t - from) / length).clamp(0.0, 1.0).toDouble();

  /// Panjang cahaya pada garis [i], 0..1; sedikit melewati ujung lalu kembali.
  double lit(int i) => const _Back(1.4).transform(_span(clock, i * runGap, runLength));

  /// Garis miring yang sudah tersapu, 0..1.
  double get slash => Curves.easeInOutCubic.transform(_span(clock, slashFrom, slashLength));

  void touchDown(int id, Offset p) {
    if (exiting) return;
    _touched = true;
    physics.down(id, p);
  }

  void touchMove(int id, Offset p) {
    if (!exiting) physics.move(id, p);
  }

  void touchUp(int id) {
    if (exiting) return;
    physics.up(id);
    if (physics.fingers.isEmpty) _lastLift = clock;
  }

  /// [late]: sudah terlalu lama; bila layar tidak pernah disentuh, keluar sekarang.
  void advance(double now, {bool late = false}) {
    final dt = now - clock;
    clock = now;
    physics.step(dt);
    if (size.isEmpty) return;
    for (var i = 0; i < 4; i++) {
      if (!_landed[i] && clock >= i * runGap + runLength * _landing) {
        _landed[i] = true;
        physics.ring(physics.strings[i].b, strength: 0.45, sway: false);
      }
      final (a, b) = TallyMarkPainter.strokes[4];
      final x = TallyMarkPainter.strokes[i].$1.dx;
      if (!_plucked[i] && clock >= slashFrom && lerpDouble(a.dx, b.dx, slash)! >= x) {
        _plucked[i] = true;
        physics.pluck(i, i.isEven ? 7 : -7);
      }
    }
    if (!_slashed && clock >= slashFrom + slashLength) {
      _slashed = true;
      physics.pluck(4, 4);
    }
    if (exitAt == null &&
        ((late && !_touched) ||
            (clock >= exitFrom && physics.fingers.isEmpty && clock - _lastLift >= rest))) {
      exitAt = clock;
    }
    notifyListeners();
  }
}

/// easeOutBack dengan pantulan yang bisa diatur.
class _Back extends Curve {
  const _Back(this.overshoot);
  final double overshoot;

  @override
  double transformInternal(double t) {
    final u = t - 1;
    return 1 + (overshoot + 1) * u * u * u + overshoot * u * u;
  }
}

/// Seluruh splash dalam satu lapisan: penutup, titik, senar, kata, dan kotak logo.
/// Tanpa blur, `saveLayer`, atau shader.
class SplashPainter extends CustomPainter {
  SplashPainter(this.scene, {required this.onError}) : super(repaint: scene) {
    _layoutWord();
  }

  final SplashScene scene;
  final VoidCallback onError;

  static const word = 'Tally';
  static const _spacing = 28.0;

  /// Setengah lebar pita riak, jangkauan jari, dan jangkauan jejaknya.
  static const _band = 56.0, _reach = 110.0, _wake = 60.0;
  static const _segments = 24;
  static const _spark = Color(0xFFF1FFC9);
  static final _colors = [
    tallyLime,
    bankCardColors(Bank.mandiri, Brightness.dark).fill,
    bankCardColors(Bank.bni, Brightness.dark).fill,
  ];

  final _fill = Paint();
  final _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final _points = Paint()
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 3
    ..color = splashDim;
  final _path = Path();
  Float32List _dots = Float32List(0);

  final _letters = <TextPainter>[];
  final _letterX = <double>[];
  Size _wordSize = Size.zero;

  void _layoutWord() {
    const style = TextStyle(
      fontFamily: 'Bricolage Grotesque',
      fontSize: 42,
      fontWeight: FontWeight.w700,
      fontVariations: [FontVariation('wght', 700)],
      color: Color(0xFFF2F2F2),
      height: 1.25,
    );
    final whole = TextPainter(
      text: const TextSpan(text: word, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    for (var i = 0; i < word.length; i++) {
      final boxes = whole.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1));
      _letterX.add(boxes.first.left);
      _letters.add(
        TextPainter(
          text: TextSpan(text: word[i], style: style),
          textDirection: TextDirection.ltr,
        )..layout(),
      );
    }
    _wordSize = whole.size;
    whole.dispose();
  }

  void dispose() {
    for (final letter in _letters) {
      letter.dispose();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final saves = canvas.getSaveCount();
    try {
      _paint(canvas, size);
    } catch (_) {
      canvas.restoreToCount(saves);
      onError();
    }
  }

  static double _span(double t, double from, double length) =>
      ((t - from) / length).clamp(0.0, 1.0).toDouble();

  void _paint(Canvas canvas, Size size) {
    final e = scene.exit;
    final center = scene.center;
    // Lubang yang membuka aplikasi dari tengah.
    final reach = center.distance + 8;
    final hole = reach * Curves.easeInOutCubic.transform(_span(e, 0.22, 0.78));
    _fill.color = splashBackground;
    if (hole <= 0) {
      canvas.drawRect(Offset.zero & size, _fill);
    } else {
      _path
        ..reset()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addOval(Rect.fromCircle(center: center, radius: hole));
      canvas.drawPath(_path, _fill);
    }
    _paintDots(canvas, size, center, hole);
    if (hole > 0 && hole < reach) {
      _stroke
        ..color = tallyLime.withValues(alpha: 0.5 * (1 - hole / reach))
        ..strokeWidth = 2;
      canvas.drawCircle(center, hole, _stroke);
    }
    _paintWord(canvas, center, e);
    _paintMark(canvas, e);
  }

  void _paintDots(Canvas canvas, Size size, Offset center, double hole) {
    final physics = scene.physics;
    final now = physics.time;
    final appear = _span(scene.clock, 0, 0.35);
    if (appear == 0) return;
    // Kisi berpusat di tengah layar, agar sisi kiri dan kanan seimbang.
    final columns = (center.dx / _spacing).floor(), rows = (center.dy / _spacing).floor();
    final needed = (2 * columns + 2) * (2 * rows + 2) * 2;
    if (_dots.length < needed) _dots = Float32List(needed);
    var used = 0;
    for (var r = -rows; r <= rows; r++) {
      for (var c = -columns - 1; c <= columns; c++) {
        final x = center.dx + (c + 0.5) * _spacing, y = center.dy + r * _spacing;
        var dx = 0.0, dy = 0.0, glow = 0.0;
        var color = 0;
        for (final ring in physics.rings) {
          final age = now - ring.born;
          final front = age * SplashPhysics.ringSpeed;
          final vx = x - ring.center.dx, vy = y - ring.center.dy;
          final d2 = vx * vx + vy * vy;
          // Di luar pita riak: lewati sebelum menghitung akar.
          final inner = math.max(0.0, front - _band), outer = front + _band;
          if (d2 < inner * inner || d2 > outer * outer || d2 == 0) continue;
          final d = math.sqrt(d2);
          final wave = math.cos(math.pi / 2 * (d - front) / _band);
          final w = wave * wave * (1 - age / SplashPhysics.ringLife) * ring.strength;
          dx += vx / d * 10 * w;
          dy += vy / d * 10 * w;
          if (w > glow) {
            glow = w;
            color = 0;
          }
        }
        for (final t in physics.trail) {
          final vx = x - t.position.dx, vy = y - t.position.dy;
          final d2 = vx * vx + vy * vy;
          if (d2 > _wake * _wake) continue;
          final w = (1 - math.sqrt(d2) / _wake) * (1 - (now - t.born) / SplashPhysics.trailLife);
          if (w > glow) {
            glow = w;
            color = t.color;
          }
        }
        for (final finger in physics.fingers.values) {
          final vx = x - finger.position.dx, vy = y - finger.position.dy;
          final d2 = vx * vx + vy * vy;
          if (d2 > _reach * _reach || d2 == 0) continue;
          final d = math.sqrt(d2);
          final k = 1 - d / _reach;
          dx += vx / d * 18 * k;
          dy += vy / d * 18 * k;
          final w = math.min(1.0, k * 1.6);
          if (w > glow) {
            glow = w;
            color = finger.color;
          }
        }
        final px = x + dx, py = y + dy;
        final ox = px - center.dx, oy = py - center.dy;
        if (hole > 0 && ox * ox + oy * oy < hole * hole) continue;
        if (glow > 0.04) {
          final at = Offset(px, py);
          final radius = 1.5 + 3.5 * math.min(1.0, glow);
          var lit = Color.lerp(splashDim, _colors[color], math.min(1.0, glow * 2.4))!;
          // Puncak lime sedikit memutih.
          if (color == 0 && glow > 0.55) lit = Color.lerp(lit, _spark, (glow - 0.55) * 1.4)!;
          if (glow > 0.18) {
            // Pendar tanpa blur: satu lingkaran tipis yang lebih lebar.
            _fill.color = _colors[color].withValues(alpha: 0.17 * math.min(1.0, glow));
            canvas.drawCircle(at, radius * 2.6, _fill);
          }
          _fill.color = lit;
          canvas.drawCircle(at, radius, _fill);
        } else {
          _dots[used++] = px;
          _dots[used++] = py;
        }
      }
    }
    _points.color = splashDim.withValues(alpha: appear);
    canvas.drawRawPoints(PointMode.points, Float32List.sublistView(_dots, 0, used), _points);
  }

  void _paintWord(Canvas canvas, Offset center, double e) {
    final top = center.dy + 74;
    final left = center.dx - _wordSize.width / 2;
    final leaving = Curves.easeOutCubic.transform(_span(e, 0, 0.11));
    if (leaving >= 1 || scene.clock < 0.8) return;
    canvas.save();
    // Huruf naik dari balik garis tak terlihat, dan turun lagi saat keluar.
    canvas.clipRect(Rect.fromLTWH(left - 16, top, _wordSize.width + 32, _wordSize.height));
    for (var i = 0; i < _letters.length; i++) {
      final t = const _Back(1.1).transform(_span(scene.clock, 0.80 + i * 0.05, 0.20));
      final hidden = (1 - t) + leaving;
      if (hidden >= 1) continue;
      _letters[i].paint(canvas, Offset(left + _letterX[i], top + hidden * _wordSize.height));
    }
    canvas.restore();
  }

  static double _flight(double e) => Curves.easeInOutCubic.transform(_span(e, 0.28, 0.72));

  /// Kotak tempat tanda digambar saat ini.
  Rect _markAt(double e) {
    final from = scene.markRect;
    final fly = _flight(e);
    final to = scene.target;
    if (to == null) {
      return Rect.fromCircle(center: from.center, radius: from.width / 2 * (1 - 0.45 * fly));
    }
    if (fly >= 1) return to;
    // Lintasan melengkung: naik dulu (lepas dari kartu lime), baru ke samping.
    final a = from.center, b = to.center;
    final control = Offset(lerpDouble(a.dx, b.dx, 0.15)!, lerpDouble(a.dy, b.dy, 0.9)!);
    final u = 1 - fly;
    final c = a * (u * u) + control * (2 * u * fly) + b * (fly * fly);
    final side = lerpDouble(from.width, to.width, fly)!;
    return Rect.fromCenter(center: c, width: side, height: side);
  }

  void _paintMark(Canvas canvas, double e) {
    final rect = _markAt(e);
    final fade = scene.target == null ? 1 - _span(e, 0.45, 0.55) : 1.0;
    if (e > 0) {
      final grow = const _Back(1.5).transform(_span(e, 0, 0.28));
      final side = rect.width * grow;
      final tile = Rect.fromCenter(center: rect.center, width: side, height: side);
      final shape = RRect.fromRectAndRadius(tile, Radius.circular(side * 0.28));
      // Tepi gelap selagi penutup terbuka, agar kotak tidak melebur dengan kartu
      // lime di bawahnya. Habis sebelum mendarat: kotak akhirnya sama persis logo.
      // Akar: saat kotak sudah kecil tepinya masih terbaca.
      final edge = 3 *
          math.sqrt(math.max(0, side) / SplashPhysics.markSide) *
          _span(e, 0.2, 0.1) *
          (1 - _span(_flight(e), 0.85, 0.15));
      if (edge > 0) {
        _fill.color = splashBackground.withValues(alpha: fade);
        canvas.drawRRect(shape.inflate(edge), _fill);
      }
      _fill.color = tallyLime.withValues(alpha: fade);
      canvas.drawRRect(shape, _fill);
      scene.tile = tile;
    }
    final scale = rect.width / 100;
    Offset at(Offset u) => Offset(rect.left + u.dx * scale, rect.top + u.dy * scale);
    final width = 7.5 * scale;
    final ink = _span(e, 0.08, 0.18);
    // Getaran diredam selama tanda menjadi logo.
    final still = 1 - _span(e, 0, 0.2);
    final bendScale = scale / SplashPhysics.unit * still;
    final physics = scene.physics;
    final now = physics.time;
    for (var i = 0; i < TallyMarkPainter.strokes.length; i++) {
      final (ua, ub) = TallyMarkPainter.strokes[i];
      final a = at(ua), b = at(ub);
      final s = physics.strings[i];
      final slash = i == 4;
      final progress = slash ? scene.slash : scene.lit(i);
      if (e == 0 && !slash) {
        _strokeString(canvas, s, a, b, now, 1, splashDim, width, bendScale);
      }
      if (progress <= 0) continue;
      final energy = s.holder != null
          ? (s.bend.abs() / SplashPhysics.maxBend)
          : math.min(1.0, s.envelope(now) / 14);
      var color = Color.lerp(tallyLime, _spark, energy * still)!;
      color = Color.lerp(color, tallyInk, ink)!.withValues(alpha: fade);

      // Cahaya yang baru lewat: sapuan lebar tipis yang memudar.
      final age = scene.clock - (slash ? SplashScene.slashFrom : i * SplashScene.runGap);
      final glow = (1 - _span(age, 0.2, 0.4)) * (1 - ink);
      if (glow > 0) {
        _strokeString(
          canvas, s, a, b, now, progress,
          tallyLime.withValues(alpha: 0.16 * glow), width * 2.1, bendScale,
        );
      }
      // Bayangan getar di kedua sisi: senar terlihat masih bergerak.
      final spread = s.holder == null ? s.envelope(now) * bendScale : 0.0;
      if (spread > 1) {
        final normal = Offset(a.dy - b.dy, b.dx - a.dx) / (b - a).distance;
        _stroke
          ..color = tallyLime.withValues(alpha: 0.14 * math.min(1.0, spread / 10))
          ..strokeWidth = width * 0.6;
        for (final side in const [-1.0, 1.0]) {
          final mid = (a + b) / 2 + normal * (spread * side * 2);
          _path
            ..reset()
            ..fillType = PathFillType.nonZero
            ..moveTo(a.dx, a.dy)
            ..quadraticBezierTo(mid.dx, mid.dy, b.dx, b.dy);
          canvas.drawPath(_path, _stroke);
        }
      }
      _strokeString(canvas, s, a, b, now, progress, color, width, bendScale);

      // Kepala cahaya.
      final head = age > 0 ? 1 - _span(age, slash ? 0.24 : 0.12, 0.14) : 0.0;
      if (head > 0 && e == 0) {
        final tip = Offset.lerp(a, b, progress)!;
        _fill.color = tallyLime.withValues(alpha: 0.18 * head);
        canvas.drawCircle(tip, width * 1.5, _fill);
        _fill.color = _spark.withValues(alpha: head);
        canvas.drawCircle(tip, width * 0.55, _fill);
      }
    }
  }

  void _strokeString(
    Canvas canvas,
    SplashString s,
    Offset a,
    Offset b,
    double now,
    double progress,
    Color color,
    double width,
    double bendScale,
  ) {
    final d = b - a;
    final normal = Offset(-d.dy, d.dx) / d.distance;
    _path
      ..reset()
      ..fillType = PathFillType.nonZero
      ..moveTo(a.dx, a.dy);
    for (var k = 1; k <= _segments; k++) {
      final u = progress * k / _segments;
      final p = a + d * u + normal * (s.offset(u, now) * bendScale);
      _path.lineTo(p.dx, p.dy);
    }
    _stroke
      ..color = color
      ..strokeWidth = width;
    canvas.drawPath(_path, _stroke);
  }

  @override
  bool shouldRepaint(SplashPainter old) => old.scene != scene;
}
