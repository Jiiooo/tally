import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import '../auth/auth_provider.dart';

import '../background/background_controller.dart';
import '../background/notices.dart';
import '../data/ledger_controller.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/guide/guide.dart';
import '../features/review/review_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/transactions/transactions_screen.dart';
import '../sync/sync_controller.dart';
import 'floating_dock.dart';
import 'motion.dart';
import 'update/update_controller.dart';
import 'language.dart';

/// Shell navigasi bawah: Ringkasan, Transaksi, Perlu dicek, Pengaturan.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with SingleTickerProviderStateMixin {
  int _index = 0;
  /// Fade-through antar tab; IndexedStack menjaga state tiap tab.
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _curve = CurvedAnimation(parent: _fade, curve: Curves.easeOutCubic);

  /// Menu filter yang sedang terbuka di tab Transaksi.
  MenuController? _menu;

  void _menuChanged(MenuController menu, bool open) {
    void apply() {
      if (!mounted || (!open && _menu != menu)) return;
      setState(() => _menu = open ? menu : null);
    }

    // Menu juga bisa menutup sendiri saat build (ukuran layar berubah).
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  /// Satu-satunya pengatur tombol Kembali di cangkang, satu langkah tiap tekan:
  /// menu terbuka, lalu ke Ringkasan, lalu keluar. Dua PopScope terpisah akan
  /// sama-sama dipanggil.
  void _back(bool didPop, Object? result) {
    if (didPop) return;
    final menu = _menu;
    if (menu != null) {
      menu.close();
    } else {
      _select(0);
    }
  }

  void _select(int i) {
    if (i == _index) return;
    // Lewat ketukan notifikasi menu bisa masih terbuka.
    _menu?.close();
    setState(() => _index = i);
    _dockVisible.value = true;
    _fade.forward(from: 0);
  }

  final _dockVisible = ValueNotifier(true);

  /// Dok ikut tersembunyi saat daftar digulir turun, kembali saat naik atau di ujung
  /// (aturan sama dengan FAB di hide_on_scroll.dart).
  bool _onScroll(ScrollNotification n) {
    final m = n.metrics;
    if (m.axis != Axis.vertical) return false;
    final visible = switch (n) {
      ScrollUpdateNotification(scrollDelta: final d?) when d > 0 && m.extentAfter > 0 => false,
      ScrollUpdateNotification(scrollDelta: final d?) when d < 0 => true,
      ScrollEndNotification() when m.extentAfter <= 0 || m.extentBefore <= 0 => true,
      _ => null,
    };
    if (visible != null) _dockVisible.value = visible;
    return false;
  }
  int _dataVersion = 0;
  late final SyncController _sync;
  late final AppLifecycleListener _lifecycle;
  BackgroundController? _background;

  /// Ketukan notifikasi: tutup layar di atasnya, lalu buka tab tujuannya.
  void _open(NoticeTarget target) {
    if (!mounted) return;
    // Layar yang sedang menolak ditutup (penghapusan akun berjalan) dibiarkan.
    Navigator.of(context).popUntil(
      (route) => route.isFirst || route.popDisposition == RoutePopDisposition.doNotPop,
    );
    _select(target.index);
  }

  /// Akun dihapus dari HP lain: layar di atas halaman masuk ikut ditutup.
  Future<void> _checkAccount(AuthProvider? auth) async {
    if (auth == null) return;
    final navigator = Navigator.of(context);
    if (await auth.checkAccount()) navigator.popUntil((route) => route.isFirst);
  }

  @override
  void initState() {
    super.initState();
    // Sync otomatis saat aplikasi dibuka dan setiap kembali ke depan.
    final sync = _sync = context.read<SyncController>();
    final ledger = context.read<LedgerController>();
    sync.addListener(_onSync);
    final firstLoad = ledger.load();
    // Bersamaan: layar kosong harus tahu secepatnya apakah ini sinkron pertama.
    final history = sync.load();
    final background = _background = context.read<BackgroundController?>();
    background?.notifier.onTap(_open);
    final auth = context.read<AuthProvider?>();
    final update = context.read<UpdateController?>();
    // Kabar versi baru tidak pernah mendahului atau menahan data.
    void checkVersion() {
      if (mounted && ledger.loaded && update != null) unawaited(update.check());
    }

    _checkAccount(auth);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _checkAccount(auth);
        background?.refresh();
        sync.sync();
        checkVersion();
      },
      onHide: ledger.flushDeletes,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final launched = await background?.notifier.launchTarget();
      if (launched != null) _open(launched);
      // Muat pertama dulu: bila sync mendahuluinya, email baru ikut jadi titik awal
      // pemberitahuan anggaran dan ambangnya tidak pernah diberitahukan.
      await firstLoad;
      if (!mounted) return;
      checkVersion();
      await history;
      await sync.sync();
      await _offerGuide(ledger);
    });
  }

  /// Panduan awal, dibuka sendiri: hanya untuk akun yang belum pernah sinkron,
  /// kosong, dan sinkron otomatis pertamanya mendapati izin Gmail belum ada.
  Future<void> _offerGuide(LedgerController ledger) async {
    bool due() {
      if (!mounted || _sync.busy || !_sync.neverSynced) return false;
      final result = _sync.result;
      // Run manual yang ditolak membawa pesan; run otomatis tidak.
      return result != null &&
          result.needsAuth &&
          result.error == null &&
          ledger.loaded &&
          ledger.transactions.isEmpty;
    }

    if (!due() || await guideDone(_sync.accountId) || !mounted) return;
    void open() {
      // Tidak pernah menimpa layar, menu, atau ketikan lain.
      if (!due() || _index != 0 || _menu != null || _typing) return;
      if (ModalRoute.of(context)?.isCurrent ?? false) openGuide(context);
    }

    if (!afterReveal(context, open)) open();
  }

  bool get _typing =>
      FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() !=
      null;

  NavigatorState? _navigator;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _navigator = Navigator.maybeOf(context);
  }

  void _onSync() {
    if (_sync.dataVersion == _dataVersion) return;
    _dataVersion = _sync.dataVersion;
    _sync.holdFirstRead(context.read<LedgerController>().load());
    if (_sync.syncedByHand) _background?.syncedByHand();
  }

  @override
  void dispose() {
    // Keluar akun: panduan di atas cangkang ikut ditutup.
    final navigator = _navigator;
    if (navigator != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (navigator.mounted) navigator.popUntil((r) => r.settings.name != guideRouteName);
      });
    }
    _background?.notifier.onTap(null);
    _sync.removeListener(_onSync);
    _lifecycle.dispose();
    _dockVisible.dispose();
    _curve.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pending = context.select<LedgerController, int>((l) => l.failures.length);
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom;
    // Ruang dok yang tidak tertutup papan ketik.
    final dockSpace = math.max(0.0, FloatingDock.reserved + mq.viewPadding.bottom - keyboard);
    final scaffold = Scaffold(
      extendBody: true,
      // Tiap tab punya Scaffold sendiri yang sudah menyisakan ruang papan ketik;
      // bila cangkang ikut menyusut, tingginya terpotong dua kali.
      resizeToAvoidBottomInset: false,
      body: Stack(children: [
        // Layar anak melihat padding bawah = ruang dok, sehingga FAB duduk di atas dok.
        // Dari mq (bukan context di bawah), agar viewPadding di bawah tidak ikut.
        MediaQuery(
          data: mq.copyWith(padding: mq.padding.copyWith(bottom: dockSpace)),
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: FadeTransition(
              opacity: _curve,
              child: ScaleTransition(
                scale: Tween(begin: 0.97, end: 1.0).animate(_curve),
                child: IndexedStack(index: _index, children: [
                  for (final (i, screen) in [
                    DashboardScreen(onSeeAll: () => _select(1)),
                    TransactionsScreen(onMenu: _menuChanged),
                    const ReviewScreen(),
                    const SettingsScreen(),
                  ].indexed)
                    HeroMode(enabled: i == _index, child: screen),
                ]),
              ),
            ),
          ),
        ),
        Positioned(
          left: FloatingDock.sideMargin,
          right: FloatingDock.sideMargin,
          bottom: FloatingDock.bottomGap + mq.viewPadding.bottom,
          child: ValueListenableBuilder<bool>(
            valueListenable: _dockVisible,
            builder: (context, visible, child) => IgnorePointer(
              ignoring: !visible,
              child: ExcludeSemantics(
                excluding: !visible,
                child: AnimatedSlide(
                  offset: visible ? Offset.zero : const Offset(0, 1.6),
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  child: AnimatedScale(
                    scale: visible ? 1 : 0.85,
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    child: child,
                  ),
                ),
              ),
            ),
            child: FloatingDock(
              selectedIndex: _index,
              onSelected: _select,
              items: [
                DockItem(icon: Icons.space_dashboard_outlined, label: tr('Ringkasan', 'Overview')),
                DockItem(icon: Icons.receipt_long_outlined, label: tr('Transaksi', 'Transactions')),
                DockItem(icon: Icons.fact_check_outlined, label: tr('Perlu dicek', 'To review'), badge: pending),
                DockItem(icon: Icons.settings_outlined, label: tr('Pengaturan', 'Settings')),
              ],
            ),
          ),
        ),
      ]),
    );
    // SnackBar menempel di Scaffold terluar ini; tanpa ini ia tertutup papan ketik.
    return PopScope(
      canPop: _index == 0 && _menu == null,
      onPopInvokedWithResult: _back,
      child: MediaQuery(
        data: mq.copyWith(
            viewPadding:
                mq.viewPadding.copyWith(bottom: math.max(mq.viewPadding.bottom, keyboard))),
        child: scaffold,
      ),
    );
  }
}
