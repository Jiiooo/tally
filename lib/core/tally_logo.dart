import 'package:flutter/material.dart';

import 'motion.dart';
import 'splash/splash_target.dart';

const tallyLime = Color(0xFFC8F560);
const tallyInk = Color(0xFF14170A);

/// Empat garis tally dicoret satu garis miring, di ruang 100x100.
/// [progress] 0..1 menggambar garisnya satu per satu.
class TallyMarkPainter extends CustomPainter {
  const TallyMarkPainter({required this.color, this.progress = 1});

  final Color color;
  final double progress;

  static const strokes = [
    (Offset(29, 25), Offset(29, 75)),
    (Offset(43, 25), Offset(43, 75)),
    (Offset(57, 25), Offset(57, 75)),
    (Offset(71, 25), Offset(71, 75)),
    (Offset(17, 66), Offset(83, 34)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < strokes.length; i++) {
      final t = (progress * strokes.length - i).clamp(0.0, 1.0);
      if (t == 0) break;
      final (a, b) = strokes[i];
      canvas.drawLine(a, Offset.lerp(a, b, t)!, paint);
    }
  }

  @override
  bool shouldRepaint(TallyMarkPainter old) => old.progress != progress || old.color != color;
}

/// Logo aplikasi: garis gelap di kotak lime bersudut bulat.
class TallyLogo extends StatelessWidget {
  const TallyLogo({super.key, this.size = 40, this.progress = 1});

  final double size;
  final double progress;

  @override
  // Hiasan: nama aplikasi sudah tertulis di dekatnya, jadi tidak dibacakan.
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
              color: tallyLime, borderRadius: BorderRadius.circular(size * 0.28)),
          child: CustomPaint(painter: TallyMarkPainter(color: tallyInk, progress: progress)),
        ),
      );
}

/// Logo yang garisnya digambar sekali saat muncul.
class DrawnTallyLogo extends StatefulWidget {
  const DrawnTallyLogo({super.key, this.size = 40});
  final double size;

  @override
  State<DrawnTallyLogo> createState() => _DrawnTallyLogoState();
}

class _DrawnTallyLogoState extends State<DrawnTallyLogo>
    with SingleTickerProviderStateMixin, RevealAware {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void initState() {
    super.initState();
    // Splash mendarat di logo ini: sudah tergambar penuh, tidak digambar ulang.
    final cover = context.getInheritedWidgetOfExactType<CoverScope>()?.notifier;
    if ((cover?.value ?? false) && context.findAncestorWidgetOfExactType<SplashTarget>() != null) {
      _c.value = 1;
    } else {
      playWhenRevealed(_c);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => TallyLogo(size: widget.size, progress: _c.value),
      );
}
