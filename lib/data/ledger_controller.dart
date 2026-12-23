import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;

import '../core/wib.dart';
import '../sync/errors.dart';
import 'categorizer.dart';
import 'category_cleanup.dart';
import 'ledger_repository.dart';
import 'models.dart';
import 'top_up.dart';
import 'transaction_repository.dart' show MerchantRule;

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

  List<MerchantRule>? _rules;

  /// false bila aturan merchant belum pernah terbaca: "Tetap Lainnya" tidak bisa
  /// dikenali, jadi "Rapikan kategori" tidak ditawarkan.
  bool get rulesAvailable => _rules != null;

  /// Nama yang masih di "Lainnya", dari semua bulan dan sumber.
  Cleanup get cleanup => _cleanup ??= _rules == null
      ? (groups: const [], nameless: 0)
      : cleanupGroups(transactions, categories, _rules!);
  Cleanup? _cleanup;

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
    final budgetsRead = _readOptional('anggaran', repository.budgets);
    final rulesRead = _readOptional('aturan', repository.merchantRules);
    try {
      final (t, c, f) = await (
        repository.transactions(),
        repository.categories(),
        repository.parseFailures(),
      ).wait;
      final b = await budgetsRead;
      final r = await rulesRead;
      if (generation != _generation) return await _latest;
      // Gagal baca ulang: pertahankan yang terakhir, agar panel tidak hilang dan
      // ambang yang baru dilewati tidak tertelan.
      if (b != null) budgets = b;
      budgetsAvailable = b != null || budgets.isNotEmpty;
      _rules = r ?? _rules;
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

  Future<T?> _readOptional<T>(String what, Future<T> Function() read) async {
    try {
      // Permintaan yang menggantung tidak boleh menahan muat yang lain.
      return await read().timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('$what tidak terbaca: ${e.runtimeType}');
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

  /// Baris yang akan berubah bila [group] diberi [categoryId] sekarang.
  CategoryChange planCategory(CleanupGroup group, String categoryId) => planAssignment(
      group.key, categoryId,
      transactions: transactions, categories: categories, rules: _rules ?? const []);

  /// Antre: rencana tiap pilihan dibuat setelah yang sebelumnya termuat.
  Future<({String? error, CategoryChange change})> assignCategory(
          CleanupGroup group, String categoryId) =>
      _queued(() async {
        final change = planCategory(group, categoryId);
        final error = await _write(() async {
          await repository.assignCategory(change);
          _apply(change);
        });
        return (error: error, change: change);
      });

  Future<String?> undoCategory(CategoryChange change) => _queued(() => _write(() async {
        await repository.undoCategory(change);
        _apply(change, undo: true);
      }));

  /// Yang sudah tersimpan di server diterapkan juga di sini: bila muat ulang
  /// gagal, rencana berikutnya tidak memakai aturan dan baris yang basi.
  void _apply(CategoryChange change, {bool undo = false}) {
    if (change.pattern case final pattern?) {
      final rule = undo ? change.previousRule : change.categoryId;
      _rules = [
        for (final r in _rules ?? const <MerchantRule>[])
          if (r.pattern != pattern) r,
        if (rule != null) (pattern: pattern, categoryId: rule),
      ];
    }
    final rows = {for (final r in change.rows) r.id: r};
    final set = change.manual ? 'manual' : 'auto';
    _all = [
      for (final t in _all)
        if (rows[t.id] case final before?)
          undo
              ? (t.categoryId == change.categoryId && t.categorySource == set
                  ? t.withCategory(before.categoryId, before.source)
                  : t)
              : (t.categorySource == 'auto' ? t.withCategory(change.categoryId, set) : t)
        else
          t
    ];
    _notify();
  }

  Future<void>? _tail;

  Future<T> _queued<T>(Future<T> Function() job) {
    final result = _tail?.then((_) => job()) ?? job();
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }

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
    _cleanup = null;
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
