import 'package:flutter/widgets.dart';

import 'isolate_lock.dart';

/// Memegang [IsolateLock.ui] selama aplikasi tampil, supaya run latar tidak
/// menyinkronkan atau memberi notifikasi di atasnya.
class AppPresence with WidgetsBindingObserver {
  AppPresence({this.lock = IsolateLock.ui});

  final IsolateLock lock;

  /// Aplikasi tampil di layar. null = belum dilaporkan, hanya saat baru dibuka.
  static bool isVisible(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  void Function()? _release;
  Future<void> _queue = Future.value();

  /// Selesai setelah perubahan terakhir diterapkan.
  Future<void> get settled => _queue;

  void start() {
    final binding = WidgetsBinding.instance..addObserver(this);
    _apply(binding.lifecycleState);
  }

  void stop() {
    WidgetsBinding.instance.removeObserver(this);
    _apply(AppLifecycleState.detached);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _apply(state);

  void _apply(AppLifecycleState? state) {
    final visible = isVisible(state);
    _queue = _queue.then((_) async {
      if (visible) {
        _release ??= await lock.acquire(wait: const Duration(seconds: 5));
      } else {
        _release?.call();
        _release = null;
      }
    });
  }
}
