import 'language.dart';

import 'package:flutter/material.dart';

/// Bottom sheet sebagai PageRoute agar Hero (nominal, ikon) bisa terbang ke dalamnya.
/// Tutup: seret ke bawah, ketuk latar, atau Back.
class HeroSheetRoute<T> extends PageRoute<T> {
  HeroSheetRoute({required this.builder});

  final Widget Function(BuildContext context, ScrollController scroll) builder;

  @override
  bool get opaque => false;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => tr('Tutup', 'Close');
  @override
  Color get barrierColor => const Color(0x99000000);
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 360);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation) {
    var popped = false;
    return NotificationListener<DraggableScrollableNotification>(
      onNotification: (n) {
        if (!popped && n.extent <= n.minExtent + 0.01 && isCurrent) {
          popped = true;
          Navigator.of(context).pop();
        }
        return false;
      },
      child: Padding(
        padding: EdgeInsets.only(
            top: MediaQuery.paddingOf(context).top,
            bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: DraggableScrollableSheet(
          initialChildSize: 0.94,
          maxChildSize: 0.94,
          minChildSize: 0.5,
          builder: (context, scroll) => Material(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: builder(context, scroll),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(
          BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(
            parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
        child: child,
      );
}
