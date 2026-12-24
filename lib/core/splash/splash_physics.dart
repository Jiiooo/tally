import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import '../tally_logo.dart';

/// Gerak splash tanpa widget: senar, jari, riak, dan jejak. Dimajukan lewat [step].
/// Semua ukuran dp; waktu detik.
class SplashPhysics {
  SplashPhysics({this.onPluck});

  /// dp per satu satuan `TallyMarkPainter`; kotak tanda 200 dp, sama dengan
  /// `drawable/splash_strings.xml`.
  static const unit = 2.0;
  static const markSide = 100 * unit;

  static const maxDt = 0.05;
  static const maxBend = 28.0;
  static const frequency = 9.0;
  static const _decay = 0.22;
  static const ringSpeed = 520.0;
  static const ringLife = 1.2;
  static const trailLife = 0.8;
  static const _maxRings = 12;
  static const _maxTrail = 64;

  /// Hanya petikan dari sentuhan.
  final void Function()? onPluck;

  double time = 0;
  Size size = Size.zero;

  /// Empat garis tegak lalu garis miring.
  final strings = [for (var i = 0; i < TallyMarkPainter.strokes.length; i++) SplashString()];
  final fingers = <int, SplashFinger>{};
  final rings = <SplashRing>[];
  final trail = <SplashTrail>[];

  void resize(Size value) {
    if (value == size) return;
    size = value;
    final center = value.center(Offset.zero);
    Offset at(Offset u) => center + (u - const Offset(50, 50)) * unit;
    for (var i = 0; i < strings.length; i++) {
      final (a, b) = TallyMarkPainter.strokes[i];
      strings[i]
        ..a = at(a)
        ..b = at(b);
    }
  }

  /// Getaran senar tanpa sentuhan (bagian otomatis).
  void pluck(int index, double amplitude) {
    final s = strings[index];
    if (s.holder != null) return;
    s._vibrate(amplitude, time, released: false, at: 0.5);
  }

  void ring(Offset center, {double strength = 1, bool sway = true}) {
    if (rings.length == _maxRings) rings.removeAt(0);
    rings.add(SplashRing(center, time, strength, sway));
  }

  void down(int id, Offset position) => fingers[id] = SplashFinger(position, time, id);

  void move(int id, Offset position) {
    final finger = fingers[id];
    if (finger == null) return;
    final from = finger.position;
    finger
      ..position = position
      ..travelled += (position - from).distance;
    for (final s in strings) {
      if (s.holder == id) {
        final (u, bend) = s.project(position);
        if (bend.abs() > maxBend || u < -0.05 || u > 1.05) {
          _release(s, bend.clamp(-maxBend, maxBend));
        } else {
          s
            ..grabAt = u.clamp(0.22, 0.78)
            ..bend = bend;
        }
      } else if (s.holder == null) {
        // Ruas antara dua kejadian penunjuk: gesekan cepat tidak melompati senar.
        final u = s.crossing(from, position);
        if (u == null) continue;
        final (_, bend) = s.project(position);
        s.grabAt = u.clamp(0.22, 0.78);
        if (bend.abs() > maxBend) {
          _release(s, maxBend * bend.sign);
        } else {
          s
            ..holder = id
            ..amplitude = 0
            ..bend = bend;
        }
      }
    }
    if (trail.isEmpty || (trail.last.position - position).distance >= 10) {
      if (trail.length == _maxTrail) trail.removeAt(0);
      // Warna berganti tiap ~90 dp gesekan.
      trail.add(SplashTrail(position, time, (id + finger.travelled ~/ 90) % 3));
    }
  }

  void up(int id) {
    final finger = fingers.remove(id);
    if (finger == null) return;
    for (final s in strings) {
      if (s.holder != id) continue;
      final bend = s.bend;
      _release(s, bend.abs() < 3 ? (bend < 0 ? -3 : 3) : bend);
    }
    // Ketukan (bukan gesekan) mengirim riak.
    if (finger.travelled < 18 && time - finger.since < 0.35) ring(finger.position);
  }

  void _release(SplashString s, double amplitude) {
    s.holder = null;
    s._vibrate(amplitude, time, released: true, at: s.grabAt);
    onPluck?.call();
  }

  void step(double dt) {
    final before = time;
    time += dt.clamp(0.0, maxDt);
    for (final r in rings) {
      if (!r.sway) continue;
      final inner = (before - r.born) * ringSpeed, outer = (time - r.born) * ringSpeed;
      for (final s in strings) {
        final reach = ((s.a + s.b) / 2 - r.center).distance;
        if (reach > inner && reach <= outer && s.holder == null) {
          final fade = 1 - (time - r.born) / ringLife;
          if (fade > 0) s._vibrate(5 * fade * r.strength, time, released: false, at: 0.5);
        }
      }
    }
    rings.removeWhere((r) => time - r.born > ringLife);
    trail.removeWhere((t) => time - t.born > trailLife);
  }
}

class SplashString {
  Offset a = Offset.zero, b = Offset.zero;

  /// Jari yang sedang menahan senar.
  int? holder;
  double bend = 0;

  /// Titik tarik sepanjang senar, 0..1.
  double grabAt = 0.5;

  double amplitude = 0;
  double _born = 0;
  bool _released = false;

  void _vibrate(double value, double now, {required bool released, required double at}) {
    amplitude = value;
    grabAt = at;
    _born = now;
    _released = released;
  }

  /// Posisi [p] terhadap senar: sepanjang (0..1) dan tegak lurus (dp).
  (double, double) project(Offset p) {
    final d = b - a, length = d.distance, v = p - a;
    if (length == 0) return (0, 0);
    return ((v.dx * d.dx + v.dy * d.dy) / (length * length), (v.dy * d.dx - v.dx * d.dy) / length);
  }

  /// Titik (0..1) tempat ruas [p]-[q] memotong senar; null bila tidak.
  double? crossing(Offset p, Offset q) {
    final d = b - a, e = q - p;
    final cross = d.dx * e.dy - d.dy * e.dx;
    if (cross.abs() < 1e-9) return null;
    final v = p - a;
    final u = (v.dx * e.dy - v.dy * e.dx) / cross;
    final w = (v.dx * d.dy - v.dy * d.dx) / cross;
    return u >= 0 && u <= 1 && w >= 0 && w <= 1 ? u : null;
  }

  /// Sisa getaran (dp), tanpa fasenya.
  double envelope(double now) => amplitude.abs() * math.exp(-(now - _born) / SplashPhysics._decay);

  /// Simpangan tegak lurus (dp) di titik [u]; kedua ujung selalu diam.
  double offset(double u, double now) {
    if (u <= 0 || u >= 1) return 0;
    if (holder != null) return bend * _tent(u);
    if (amplitude == 0) return 0;
    final t = now - _born;
    final wave = 2 * math.pi * SplashPhysics.frequency * t;
    final swing = amplitude * math.exp(-t / SplashPhysics._decay) * (_released ? math.cos(wave) : math.sin(wave));
    // Sesaat setelah dilepas bentuknya masih mengikuti titik tarik.
    final blend = _released ? math.min(1.0, t / 0.08) : 1.0;
    return swing * (_tent(u) * (1 - blend) + math.sin(math.pi * u) * blend);
  }

  double _tent(double u) => math.sin(
    math.pi / 2 * (u < grabAt ? u / grabAt : (1 - u) / (1 - grabAt)),
  );
}

class SplashFinger {
  SplashFinger(this.position, this.since, this.id);
  Offset position;
  final double since;
  final int id;
  double travelled = 0;

  int get color => (id + travelled ~/ 90) % 3;
}

class SplashRing {
  const SplashRing(this.center, this.born, this.strength, this.sway);
  final Offset center;
  final double born, strength;
  final bool sway;
}

class SplashTrail {
  const SplashTrail(this.position, this.born, this.color);
  final Offset position;
  final double born;
  final int color;
}
