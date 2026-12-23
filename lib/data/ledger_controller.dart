import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;

import '../core/wib.dart';
import '../sync/errors.dart';
import 'categorizer.dart';
import 'ledger_repository.dart';
import 'models.dart';
import 'top_up.dart';

/// State data untuk semua layar, hidup selama user login.
class LedgerController extends ChangeNotifier {
  LedgerController(this.repository, {DateTime Function()? now})
      : now = now ?? (() => toWib(DateTime.now()));

  final LedgerRepository repository;
  /// Jam dinding WIB.
  final DateTime Function() now;

  List<Txn> _all = const [];
  /// Tanpa baris yang sedang menunggu dihapus; top-up dompet sudah dihitung.
  List<Txn> get transactions => _view ??= applyTopUps([
        for (final t in _all)
          if (!_pending.containsKey(t.id)) t
      ]);
  List<Txn>? _view;
  final _pending = <String, ({Timer timer, Completer<String?> done})>{};

  /// Lama "Urungkan" tersedia.
  static const undoWindow = Duration(seconds: 5);
  List<Category> categories = const [];
  List<ParseFailure> failures = const [];

  /// Nominal anggaran bulanan per id kategori.
  Map<String, double> budgets = const {};

  /// false bila anggaran gagal dibaca (misalnya tabelnya belum ada); layar lain
  /// tetap jalan, anggaran hanya tidak tampil.
  bool budgetsAvailable = true;

  /// true setelah muat pertama berhasil.
  bool loaded = false;

  /// Pesan tetap bila muat terakhir gagal.
  String? error;
  int _generation = 0;
  bool _disposed = false;

  Category? category(String? id) {
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void>? _latest;

  /// Selesai setelah data termuat (atau gagal): muat yang tersusul muat lebih
  /// baru ikut menunggu yang terbaru.
  Future<void> load() => _latest = _load();

  Future<void> _load() async {
    final generation = ++_generation;
    if (error != null) {
      error = null;
      _notify();
    }
    // Dibaca terpisah: kegagalannya tidak boleh menggagalkan muat yang lain.
    final budgetsRead = _readBudgets();
    try {
      final (t, c, f) = await (
        repository.transactions(),
        repository.categories(),
        repository.parseFailures(),
      ).wait;
      final b = await budgetsRead;
      if (generation != _generation) return await _latest;
      // Gagal baca ulang: pertahankan yang terakhir, agar panel tidak hilang dan
      // ambang yang baru dilewati tidak tertelan.
      if (b != null) budgets = b;
      budgetsAvailable = b != null || budgets.isNotEmpty;
      _all = t;
      categories = c;
      failures = f;
      loaded = true;
      error = null;
    } catch (e) {
      if (generation != _generation) return await _latest;
      error = describeError(firstError(e));
    }
    _notify();
  }

  Future<Map<String, double>?> _readBudgets() async {
    try {
      // Permintaan yang menggantung tidak boleh menahan muat yang lain.
      return await repository.budgets().timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('anggaran tidak terbaca: ${e.runtimeType}');
      return null;
    }
  }

  /// Semua aksi tulis mengembalikan null bila sukses, atau pesan untuk UI.
  Future<String?> saveTransaction(
    Txn txn, {
    required String? categoryId,
    required String? note,
    required bool isInternal,
    required bool makeRule,
  }) =>
      _write(() async {
        await repository.updateTransaction(txn.id,
            categoryId: categoryId,
            note: note,
            categoryChanged: categoryId != txn.categoryId);
        // Hanya bila diubah: menandai 'manual' mengunci baris dari aturan otomatis.
        if (isInternal != txn.isInternal) await repository.setInternal(txn.id, isInternal);
        final merchant = txn.merchant?.trim() ?? '';
        if (makeRule && canBeRule(merchant) && categoryId != null) {
          await repository.addMerchantRule(merchant, categoryId);
        }
      });

  /// Ganti kategori cepat (geser baris); mengunci dari aturan otomatis.
  Future<String?> setCategory(Txn txn, String? categoryId) => _write(() => repository
      .updateTransaction(txn.id, categoryId: categoryId, note: txn.note, categoryChanged: true));

  /// Urungkan [setCategory]: [before] adalah transaksi sebelum diubah.
  Future<String?> restoreCategory(Txn before) => _write(() => repository.restoreCategory(before.id,
      categoryId: before.categoryId, source: before.categorySource));

  /// [failureId] ditandai selesai setelah transaksi tersimpan.
  Future<String?> addManual(ManualEntry entry, {String? failureId}) => _write(() async {
        await repository.addManual(entry);
        if (failureId != null) await repository.resolveFailure(failureId);
      });

  Future<String?> resolveFailure(String id) => _write(() => repository.resolveFailure(id));

  Future<String?> reopenFailure(String id) => _write(() => repository.reopenFailure(id));

  Future<String?> setBudget(String categoryId, double amount) =>
      _write(() => repository.setBudget(categoryId, amount));

  Future<String?> removeBudget(String categoryId) =>
      _write(() => repository.removeBudget(categoryId));

  /// Sembunyikan sekarang, hapus di server setelah [undoWindow]. Ditunda (bukan
  /// hapus lalu insert ulang) agar data tidak pernah hilang bila urungkan gagal
  /// atau aplikasi mati. Selesai dengan null, atau pesan bila hapus gagal.
  Future<String?> deleteLater(String id) {
    final done = Completer<String?>();
    _pending[id] = (timer: Timer(undoWindow, () => _commitDelete(id)), done: done);
    _notify();
    return done.future;
  }

  void undoDelete(String id) {
    if (_committing.contains(id)) return;
    final pending = _pending.remove(id);
    if (pending == null) return;
    pending.timer.cancel();
    pending.done.complete(null);
    _notify();
  }

  /// Dipanggil saat aplikasi ditinggalkan, agar tidak batal bila proses dimatikan.
  Future<void> flushDeletes() => Future.wait([..._pending.keys].map(_commitDelete));

  Future<void> _commitDelete(String id) async {
    final pending = _pending[id];
    if (pending == null || _committing.contains(id)) return;
    pending.timer.cancel();
    _committing.add(id);
    String? message;
    try {
      await repository.deleteManualTransaction(id);
      _all = [
        for (final t in _all)
          if (t.id != id) t
      ];
    } catch (e) {
      message = 'Belum terhapus. ${describeError(e)}';
    }
    _committing.remove(id);
    _pending.remove(id);
    _notify();
    pending.done.complete(message);
    await load();
  }

  final _committing = <String>{};

  Future<String?> _write(Future<void> Function() action) async {
    String? message;
    try {
      await action();
    } catch (e) {
      message = 'Belum tersimpan. ${describeError(e)}';
    }
    // Muat ulang juga saat gagal: sebagian langkah mungkin sudah tersimpan.
    await load();
    return message;
  }

  void _notify() {
    _view = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    // Belum dikirim = tidak dihapus.
    for (final p in _pending.values) {
      p.timer.cancel();
    }
    super.dispose();
  }
}
