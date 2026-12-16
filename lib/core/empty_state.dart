import 'package:flutter/material.dart';

import 'motion.dart';
import 'tally_logo.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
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
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.elasticOut,
              builder: (context, t, child) => Transform.scale(scale: 0.6 + 0.4 * t, child: child),
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                    color: cs.surfaceContainer, borderRadius: BorderRadius.circular(28)),
                child: Stack(alignment: Alignment.center, children: [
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
