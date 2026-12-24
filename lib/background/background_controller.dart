import 'package:flutter/foundation.dart';

import 'background_state.dart';
import 'background_task.dart';
import 'isolate_lock.dart';
import 'notifier.dart';

/// Pilihan sinkron latar untuk UI, milik satu akun yang sedang masuk.
class BackgroundController extends ChangeNotifier {
  BackgroundController({
    required this.userId,
    this.notifier = const PlatformNotifier(),
    this.scheduler = const WorkmanagerScheduler(),
    this.state = const BackgroundState(),
    this.now = DateTime.now,
  });

  /// Lama kartu peringatan disembunyikan oleh "Nanti saja".
  static const snoozeFor = Duration(days: 3);

  /// Disembunyikan sesudah sinkron manual berhasil selagi run otomatis gagal.
  static const handSnooze = Duration(days: 1);

  final DateTime Function() now;
  final String userId;
  final Notifier notifier;
  final WorkScheduler scheduler;
  final BackgroundState state;

  bool loaded = false;
  bool enabled = false;

  /// Tawarkan lewat kartu di Ringkasan.
  bool offer = false;
  LastRun? lastRun;

  /// Run terakhir yang berhasil; null bila belum pernah sejak dinyalakan.
  DateTime? lastOk;

  /// null = sinkron otomatis baik-baik saja.
  SyncStuck? stuck;
  bool _snoozed = false;

  /// Kartu di Ringkasan; "Nanti saja" hanya menyembunyikan kartunya.
  bool get showWarning => stuck != null && !_snoozed;
  bool _wantsNotices = false;
  bool _allowed = true;
  bool _disposed = false;

  /// Posisi sakelar: diminta pengguna dan diizinkan HP.
  bool get notifications => _wantsNotices && _allowed;

  /// Diminta, tetapi HP menolak: jelaskan cara mengizinkannya.
  bool get blocked => _wantsNotices && !_allowed;

  Future<void> load() => _guard(() async {
    // Akun lain pernah memakai HP ini: notifikasi dan jadwalnya dibuang dulu.
    if (await state.bind(userId)) {
      await notifier.cancelAll();
      await scheduler.cancel();
    }
    await _read();
    // Dijadwalkan ulang tiap dibuka, juga setelah aplikasi diperbarui.
    if (enabled) await scheduler.schedule();
  });

  /// Saat kembali ke depan: run latar dan izin HP bisa sudah berubah.
  Future<void> refresh() => _guard(_read);

  Future<void> setEnabled(bool value) => _guard(() async {
    if (value) {
      await scheduler.schedule();
      await state.offerDone(userId);
    } else {
      await scheduler.cancel();
    }
    await state.setEnabled(value, now: now());
    await _read();
  });

  /// Izin Android 13+ hanya diminta di sini.
  Future<void> setNotifications(bool value) => _guard(() async {
    await state.setNotify(value);
    if (value) await notifier.requestPermission();
    await _read();
  });

  /// Tombol "Nyalakan" di kartu: sinkron latar beserta notifikasinya.
  Future<void> acceptOffer() async {
    await setEnabled(true);
    if (enabled) await setNotifications(true);
  }

  Future<void> dismissOffer() => _guard(() async {
    await state.offerDone(userId);
    await _read();
  });

  Future<void> snoozeWarning() => _guard(() async {
    await state.snooze(now().add(snoozeFor));
    await _read();
  });

  /// Halaman auto-start pabrikan, atau info aplikasi bila tidak ada.
  Future<void> openAutoStart() => _guard(() => notifier.openAutoStart());

  /// Sinkron manual berhasil: izin Gmail beres, dan boleh menawarkan.
  Future<void> syncedByHand() => _guard(() async {
    await state.setAuthNotified(false);
    await state.offerReady();
    await _read();
    // `bg_ok` baru berubah di run latar berikutnya, tetapi datanya sudah masuk:
    // kartunya disembunyikan dulu, baris di Pengaturan tetap.
    if (stuck == SyncStuck.failing && showWarning) {
      await state.snooze(now().add(handSnooze));
      await _read();
    }
  });

  Future<void> openAppSettings() => _guard(() => notifier.openAppSettings());

  /// Hanya debug.
  Future<void> runNow() => _guard(scheduler.runNow);

  Future<void> _read() async {
    var saved = await state.read(userId);
    if (saved.enabled && saved.since == null) {
      await state.startCounting(now());
      saved = await state.read(userId);
    }
    final time = now();
    lastOk = saved.ok;
    stuck = syncStuck(
      enabled: saved.enabled,
      since: saved.since,
      ok: saved.ok,
      lastRun: saved.last?.at,
      now: time,
    );
    // Jam HP yang dimundurkan tidak boleh menunda lebih lama dari [snoozeFor].
    final until = saved.warnUntil;
    _snoozed = until != null && until.isAfter(time) && until.difference(time) <= snoozeFor;
    enabled = saved.enabled;
    _wantsNotices = saved.notify;
    offer = saved.offer;
    lastRun = saved.last;
    _allowed = !_wantsNotices || await notifier.enabled();
    loaded = true;
    if (!_disposed) notifyListeners();
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('sinkron latar: ${e.runtimeType}');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Saat keluar: jadwal, notifikasi, dan catatan akun itu dibuang. Menunggu run
/// latar yang sedang menampilkan notifikasi, agar tidak muncul sesudahnya.
Future<void> stopBackgroundWork({
  BackgroundState state = const BackgroundState(),
  Notifier notifier = const PlatformNotifier(),
  WorkScheduler scheduler = const WorkmanagerScheduler(),
  IsolateLock lock = IsolateLock.notify,
}) async {
  final release = await lock.acquire(wait: const Duration(seconds: 10));
  try {
    // Run latar dihentikan dulu, baru notifikasinya dibersihkan.
    for (final step in [state.clear, scheduler.cancel, notifier.cancelAll]) {
      try {
        await step();
      } catch (e) {
        debugPrint('hentikan sinkron latar: ${e.runtimeType}');
      }
    }
  } finally {
    release?.call();
  }
}
