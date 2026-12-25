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
    this.accountId = '',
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
      accountId: user.id,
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

  /// Kunci catatan per akun di HP (bukan email).
  final String accountId;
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

  /// null = server belum memberi tahu akun ini punya checkpoint atau belum.
  bool? _neverSynced;
  /// Run yang sekarang (atau terakhir) dimulai saat akun belum pernah sinkron.
  bool _firstRun = false;
  /// Belum pernah sinkron dan run otomatisnya belum mulai.
  bool _awaitingRun = false;
  int _reloads = 0;

  /// true bila server sudah menjawab bahwa akun ini belum pernah sinkron.
  bool get neverSynced => _neverSynced ?? false;

  /// true bila server sudah menjawab bahwa akun ini pernah sinkron.
  bool get syncedBefore => _neverSynced == false;

  /// Selagi [load] atau [sync] belum tahu akun ini pernah sinkron atau belum.
  bool checkingHistory = false;

  /// true selagi sinkron pertama belum menghasilkan data yang bisa ditampilkan.
  bool get readingFirstTime => _awaitingRun || (_firstRun && (busy || _reloads > 0));

  /// Layar tetap "sedang membaca" sampai [reload] selesai, berhasil atau tidak.
  void holdFirstRead(Future<void> reload) {
    if (!_firstRun || !busy) return;
    _reloads++;
    reload.whenComplete(() {
      _reloads--;
      _notify();
    });
  }

  /// Impor CSV menunggu selama ini: sinkron yang berjalan bisa menambah
  /// transaksi yang sama dengan isi berkas.
  bool get importMustWait => busy || checkingHistory || readingFirstTime;

  /// false bila akun belum pernah sinkron (atau riwayatnya tidak terbaca).
  Future<bool> historyWasRead() async {
    if (lastSyncedAt == null) await _loadLastSynced();
    return lastSyncedAt != null;
  }

  /// Memegang kunci sinkron selagi impor menulis, agar run latar tidak menyela.
  /// Fungsi pelepas, atau null bila sinkron sedang berjalan.
  Future<void Function()?> holdForImport({Duration wait = const Duration(seconds: 30)}) async {
    if (importMustWait) return null;
    if (lock == null) return () {};
    return lock!.acquire(wait: wait);
  }

  Future<void> load() async {
    checkingHistory = true;
    await _loadLastSynced();
    // false: sync() sudah mulai lebih dulu dan mengambil alih.
    if (!checkingHistory) return;
    checkingHistory = false;
    _awaitingRun = _neverSynced ?? false;
    _notify();
  }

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
    // Mendahului [load], atau bacaannya gagal: tanyakan dulu, baru putuskan.
    if (_neverSynced == null) {
      checkingHistory = true;
      _notify();
      await _loadLastSynced();
    }
    // Muat ulang run pertama yang masih tertunda ikut dipertahankan.
    _firstRun = (_neverSynced ?? false) || (_firstRun && _reloads > 0);
    _awaitingRun = checkingHistory = false;
    // Ketukan selagi riwayat dibaca sudah masuk antrean: jangan hilang.
    var next = interactive || _queued;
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
      // Permintaan yang menggantung tidak boleh mengosongkan layar selamanya.
      lastSyncedAt = await repository.lastSyncedAt().timeout(const Duration(seconds: 10));
      _neverSynced = lastSyncedAt == null;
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
