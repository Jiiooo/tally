import 'dart:math' as math;

import 'package:flutter/material.dart';

/// FAB yang menyusut saat daftar digulir ke bawah dan muncul lagi saat digulir
/// ke atas atau berhenti di ujung, agar nominal tidak tertutup. Selama papan
/// ketik terbuka ia juga tersembunyi.
class HideFabOnScroll extends StatefulWidget {
  const HideFabOnScroll({super.key, required this.fab, required this.builder});

  final Widget fab;
  final Widget Function(BuildContext context, Widget fab) builder;

  @override
  State<HideFabOnScroll> createState() => _HideFabOnScrollState();
}

class _HideFabOnScrollState extends State<HideFabOnScroll> {
  final _visible = ValueNotifier(true);

  @override
  void dispose() {
    _visible.dispose();
    super.dispose();
  }

  void _update(int depth, ScrollMetrics m, {bool? visible}) {
    // Hanya daftar utama; baris chip horizontal tidak dihitung.
    if (depth == 0 && m.axis == Axis.vertical && visible != null) _visible.value = visible;
  }

  @override
  Widget build(BuildContext context) {
    // Dibaca di sini: Scaffold layar menghapus inset dari anak-anaknya.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    // Ruang dok saja: inset bilah navigasi sudah ditambahkan sendiri oleh Scaffold.
    final dock = math.max(
        0.0, MediaQuery.paddingOf(context).bottom - MediaQuery.viewPaddingOf(context).bottom);
    return NotificationListener<ScrollMetricsNotification>(
        // Isi berubah jadi pendek (ganti filter): tidak ada lagi yang bisa digulir.
        onNotification: (n) {
          _update(n.depth, n.metrics, visible: n.metrics.maxScrollExtent <= 0 ? true : null);
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            final m = n.metrics;
            // Pakai besar geseran, bukan UserScrollNotification: itu melaporkan
            // "reverse" juga untuk geseran 0 px di akhir gestur.
            final visible = switch (n) {
              ScrollUpdateNotification(scrollDelta: final d?) when d > 0 && m.extentAfter > 0 =>
                false,
              ScrollUpdateNotification(scrollDelta: final d?) when d < 0 => true,
              ScrollEndNotification() when m.extentAfter <= 0 || m.extentBefore <= 0 => true,
              _ => null,
            };
            _update(n.depth, m, visible: visible);
            return false;
          },
          child: widget.builder(
            context,
            ValueListenableBuilder<bool>(
              valueListenable: _visible,
              // Scaffold dalam mengabaikan padding bawah; angkat FAB di atas dok.
              child: Padding(
                  padding: EdgeInsets.only(bottom: dock),
                  child: widget.fab),
              builder: (context, scrolledTo, child) {
                final visible = scrolledTo && !keyboard;
                return IgnorePointer(
                  ignoring: !visible,
                  child: ExcludeSemantics(
                    excluding: !visible,
                    child: AnimatedScale(
                      scale: visible ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: child,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
  }
}
