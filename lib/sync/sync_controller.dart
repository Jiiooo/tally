import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../background/isolate_lock.dart';
import '../data/transaction_repository.dart';
import '../gmail/gmail_client.dart';
import 'errors.dart';
import 'sync_service.dart';

/// State sync untuk UI, hidup selama user login.
class SyncController extends ChangeNotifier {
  SyncController({
    required this.repository,
    required this.userEmail,
    this.ownerName,
    SyncService? service,
    Future<void> Function()? switchAccount,
    this.lock,
    this.lockWait = const Duration(minutes: 5),
  })  : _service = service ?? SyncService(repository: repository),
        _switchAccount = switchAccount ?? GmailClient.switchAccount;

  factory SyncController.forUser(SupabaseClient db, User user) {
    final meta = user.userMetadata;
    return SyncController(
      repository: TransactionRepository(db, user.id),
      userEmail: user.email ?? '',
      ownerName: (meta?['full_name'] ?? meta?['name']) as String?,
      lock: IsolateLock.sync,
    );
  }

  /// Satu sinkron sekaligus, bersama run latar. null di tes yang tidak butuh.
  final IsolateLock? lock;
  final Duration lockWait;
  static const busyMessage = 'Sinkron latar masih berjalan. Coba lagi sebentar.';

  /// true bila run terakhir adalah sync manual yang berhasil.
  bool syncedByHand = false;

  final TransactionRepository repository;
  final String userEmail;
  final String? ownerName;
  final SyncService _service;
  final Future<void> Function() _switchAccount;

  bool busy = false;
  bool _runningInteractive = false;
  bool _queued = false;

  /// false selagi run manual berjalan atau sudah diantrekan.
  bool get canSync => !busy || (!_runningInteractive && !_queued);

  /// true selagi hanya sync otomatis yang berjalan.
  bool get autoRunning => busy && canSync;
  SyncResult? result;
  DateTime? lastSyncedAt;
  bool _disposed = false;

  /// Naik setiap kali sync atau hitung ulang mungkin mengubah data.
  int dataVersion = 0;

  Future<void> load() => _loadLastSynced();

  /// Permintaan manual selagi sync otomatis berjalan diantrekan, lalu
  /// dijalankan interaktif setelahnya.
  Future<void> sync({bool interactive = false}) async {
    if (busy) {
      if (interactive && !_runningInteractive) {
        _queued = true;
        _notify();
      }
      return;
    }
    busy = true;
    var next = interactive;
    do {
      _runningInteractive = next;
      _queued = false;
      _notify();
      syncedByHand = false;
      try {
        final done = result = await _run(next);
        syncedByHand =
            next && done.error == null && !done.needsAuth && done.accountMismatch == null;
      } finally {
        // Run yang gagal di tengah tetap bisa sudah menyimpan sebagian.
        dataVersion++;
      }
      await _loadLastSynced();
      next = true;
    } while (_queued && !_disposed);
    busy = false;
    _runningInteractive = false;
    _notify();
  }

  Future<SyncResult> _run(bool interactive) async {
    final release = await lock?.acquire(wait: lockWait);
    // Dibuang selagi menunggu (keluar akun): jangan jalankan untuk akun lama.
    if (lock != null && (release == null || _disposed)) {
      release?.call();
      return const SyncResult(error: busyMessage);
    }
    try {
      return await _service.run(
          userEmail: userEmail, ownerName: ownerName, interactive: interactive);
    } finally {
      release?.call();
    }
  }

  Future<void> changeGmailAccount() async {
    if (busy) return;
    try {
      await _switchAccount();
    } catch (e) {
      result = SyncResult(error: 'Akun Gmail belum diganti. ${describeGmailAuthError(e)}');
      _notify();
      return;
    }
    await sync(interactive: true);
  }

  Future<void> _loadLastSynced() async {
    try {
      lastSyncedAt = await repository.lastSyncedAt();
    } catch (e) {
      debugPrint('Gagal membaca sync_state: ${e.runtimeType}');
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
