import 'package:flutter/material.dart';

import 'motion.dart';
import 'tally_logo.dart';
import 'language.dart';

class EmptyState extends StatelessWidget {
  const EmptyState(
      {super.key,
      required this.icon,
      required this.title,
      required this.message,
      this.action,
      this.working = false});

  /// Logo tally digambar berulang menggantikan [icon].
  final bool working;
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Gerak sekali lalu diam: ikon memantul masuk.
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: CoverScope.of(context) ? 0 : 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.elasticOut,
              builder: (context, t, child) => Transform.scale(scale: 0.6 + 0.4 * t, child: child),
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                    color: cs.surfaceContainer, borderRadius: BorderRadius.circular(28)),
                child: working
                    ? const Center(child: WorkingTally())
                    : Stack(alignment: Alignment.center, children: [
                        Icon(icon, size: 40, color: cs.onSurfaceVariant),
                        const Positioned(right: 6, bottom: 6, child: DrawnTallyLogo(size: 24)),
                      ]),
              ),
            ),
            const SizedBox(height: 20),
            Entrance(
              delay: 80,
              child: Column(children: [
                Text(title, style: tt.titleLarge, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(message,
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                    textAlign: TextAlign.center),
                if (action != null) ...[const SizedBox(height: 16), action!],
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sama dengan indikator tarik-untuk-sinkron: garisnya digambar berulang.
class WorkingTally extends StatefulWidget {
  const WorkingTally({super.key});

  @override
  State<WorkingTally> createState() => _WorkingTallyState();
}

class _WorkingTallyState extends State<WorkingTally> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    animationBehavior: AnimationBehavior.preserve,
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: tr('Sedang memuat', 'Loading'),
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => TallyLogo(size: 48, progress: _c.value),
        ),
      );
}
