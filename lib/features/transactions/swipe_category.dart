import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/category_style.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../categories/category_form.dart';
import '../../core/language.dart';

/// Geser baris ke samping untuk ganti kategori. Alternatif tanpa geser: pilihan
/// kategori di detail transaksi.
class SwipeAction extends StatefulWidget {
  const SwipeAction({super.key, required this.onAction, required this.child});

  final VoidCallback onAction;
  final Widget child;

  static const threshold = 88.0;

  @override
  State<SwipeAction> createState() => _SwipeActionState();
}

class _SwipeActionState extends State<SwipeAction> with SingleTickerProviderStateMixin {
  late final _dx = AnimationController.unbounded(
      vsync: this, animationBehavior: AnimationBehavior.preserve);

  @override
  void dispose() {
    _dx.dispose();
    super.dispose();
  }

  bool get _armed => _dx.value.abs() >= SwipeAction.threshold;

  void _release() {
    final armed = _armed;
    _dx.animateTo(0, duration: const Duration(milliseconds: 320), curve: Curves.easeOutBack);
    if (armed) widget.onAction();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return GestureDetector(
      onHorizontalDragStart: (_) => _dx.stop(),
      onHorizontalDragUpdate: (d) {
        final before = _armed;
        _dx.value = (_dx.value + d.delta.dx).clamp(-140.0, 140.0);
        if (_armed && !before) HapticFeedback.selectionClick();
      },
      onHorizontalDragEnd: (_) => _release(),
      onHorizontalDragCancel: () => _dx.value = 0,
      child: AnimatedBuilder(
        animation: _dx,
        child: ColoredBox(color: cs.surface, child: widget.child),
        builder: (context, child) {
          final dx = _dx.value;
          return Stack(children: [
            if (dx != 0)
              Positioned.fill(
                child: ExcludeSemantics(
                  child: Container(
                    color: _armed ? cs.primaryContainer : cs.surfaceContainerHigh,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    alignment: dx > 0 ? Alignment.centerLeft : Alignment.centerRight,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.sell_rounded,
                          size: 20, color: _armed ? cs.onPrimaryContainer : cs.onSurfaceVariant),
                      Text(tr('Kategori', 'Category'),
                          style: theme.textTheme.labelMedium?.copyWith(
                              color: _armed ? cs.onPrimaryContainer : cs.onSurfaceVariant)),
                    ]),
                  ),
                ),
              ),
            Transform.translate(offset: Offset(dx, 0), child: child),
          ]);
        },
      ),
    );
  }
}

/// Pilih kategori cepat, simpan langsung, tawarkan "Urungkan".
Future<void> pickCategory(BuildContext context, LedgerController ledger, Txn txn) async {
  final messenger = ScaffoldMessenger.of(context);
  final id = await showModalBottomSheet<String>(
    barrierLabel: tr('Tutup', 'Close'),
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Kategori untuk ${txn.title}', 'Category for ${txn.title}'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: ledger,
          builder: (context, _) => CategoryPicker(
            categories: ledger.categories,
            selected: txn.categoryId,
            onSelected: (id) => Navigator.of(context).pop(id),
            onCreate: () async {
              final id = await showNewCategory(context, ledger);
              if (id != null &&
                  context.mounted &&
                  (ModalRoute.of(context)?.isCurrent ?? false)) {
                Navigator.of(context).pop(id);
              }
            },
          ),
        ),
      ]),
    ),
  );
  if (id == null || id == txn.categoryId) return;
  final error = await ledger.setCategory(txn, id);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text(error ?? tr('Kategori: ${categoryName(ledger.category(id))}',
            'Category: ${categoryName(ledger.category(id))}')),
    persist: false,
    action: error != null
        ? null
        : SnackBarAction(
            label: tr('Urungkan', 'Undo'),
            onPressed: () async {
              final failed = await ledger.restoreCategory(txn);
              if (failed != null) messenger.showSnackBar(SnackBar(content: Text(failed)));
            },
          ),
  ));
}
