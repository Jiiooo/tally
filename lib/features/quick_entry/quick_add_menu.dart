import 'package:flutter/material.dart';

import '../../core/motion.dart';
import '../../data/ledger_controller.dart';
import '../manual/manual_form_sheet.dart';
import 'receipt_flow.dart';
import 'voice_flow.dart';
import '../../core/language.dart';

enum QuickAction {
  voice(Icons.mic_rounded),
  receipt(Icons.document_scanner_rounded),
  manual(Icons.edit_rounded);

  const QuickAction(this.icon);

  String get label => switch (this) {
        voice => tr('Catat Suara', 'Voice entry'),
        receipt => tr('Foto Struk', 'Scan receipt'),
        manual => tr('Input Manual', 'Manual entry'),
      };
  final IconData icon;
}

Future<void> runQuickAction(BuildContext context, LedgerController ledger, QuickAction action) =>
    switch (action) {
      QuickAction.manual => showManualForm(context, ledger),
      QuickAction.receipt => startReceiptFlow(context, ledger),
      QuickAction.voice => startVoiceFlow(context, ledger),
    };

/// Tombol tambah: membuka menu kecil (suara, foto struk, manual) tepat di atasnya.
class QuickAddFab extends StatelessWidget {
  const QuickAddFab({super.key, required this.heroTag, required this.ledger});

  final String heroTag;
  final LedgerController ledger;

  @override
  Widget build(BuildContext context) => PressableScale(
    child: Builder(
      builder: (context) => FloatingActionButton(
        heroTag: heroTag,
        tooltip: tr('Tambah transaksi', 'Add transaction'),
        onPressed: () async {
          final box = context.findRenderObject()! as RenderBox;
          final origin = box.localToGlobal(Offset.zero) & box.size;
          final navigator = Navigator.of(context);
          final action = await navigator.push(QuickMenuRoute(origin));
          if (action != null && context.mounted) {
            await runQuickAction(context, ledger, action);
          }
        },
        child: const Icon(Icons.add_rounded),
      ),
    ),
  );
}

/// Menu mengembang dari tombol; ketuk latar atau Back menutupnya.
class QuickMenuRoute extends PopupRoute<QuickAction> {
  QuickMenuRoute(this.origin);

  /// Posisi tombol tambah di layar.
  final Rect origin;

  @override
  Color get barrierColor => const Color(0x99000000);
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => tr('Tutup menu', 'Close menu');
  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> _) =>
      Material(
        type: MaterialType.transparency,
        child: _QuickMenu(origin: origin, animation: animation),
      );
}

class _QuickMenu extends StatelessWidget {
  const _QuickMenu({required this.origin, required this.animation});

  final Rect origin;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final cs = Theme.of(context).colorScheme;
    // Item paling dekat tombol muncul dulu.
    const order = [QuickAction.manual, QuickAction.receipt, QuickAction.voice];
    return Stack(
      children: [
        Positioned(
          right: size.width - origin.right,
          bottom: size.height - origin.top + 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final a in QuickAction.values)
                _Entry(
                  action: a,
                  // Pegas boleh melewati 1; pudar tidak, jadi dua kurva terpisah.
                  animation: CurvedAnimation(
                    parent: animation,
                    curve: Interval(
                      0.08 * order.indexOf(a),
                      0.6 + 0.08 * order.indexOf(a),
                      curve: Curves.easeOutBack,
                    ),
                    reverseCurve: Curves.easeInCubic,
                  ),
                  fade: CurvedAnimation(
                    parent: animation,
                    curve: Interval(
                      0.08 * order.indexOf(a),
                      0.4 + 0.08 * order.indexOf(a),
                      curve: Curves.easeOut,
                    ),
                  ),
                ),
            ],
          ),
        ),
        // Tombol tutup menggantikan tombol tambah di tempat yang sama.
        Positioned.fromRect(
          rect: origin,
          child: FloatingActionButton(
            heroTag: null,
            tooltip: tr('Tutup menu', 'Close menu'),
            backgroundColor: cs.primaryContainer,
            foregroundColor: cs.onPrimaryContainer,
            onPressed: () => Navigator.of(context).pop(),
            child: RotationTransition(
              turns: Tween(
                begin: 0.0,
                end: 0.125,
              ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutBack)),
              child: const Icon(Icons.add_rounded),
            ),
          ),
        ),
      ],
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.action, required this.animation, required this.fade});

  final QuickAction action;
  final Animation<double> animation;
  final Animation<double> fade;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: animation.drive(Tween(begin: const Offset(0, 0.6), end: Offset.zero)),
        child: ScaleTransition(
          scale: animation.drive(Tween(begin: 0.7, end: 1.0)),
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              button: true,
              label: action.label,
              excludeSemantics: true,
              child: Material(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(24),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.of(context).pop(action),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56, minWidth: 48),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 20, right: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(action.label, style: tt.titleMedium),
                          const SizedBox(width: 12),
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: cs.primaryContainer,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(action.icon, color: cs.onPrimaryContainer),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
