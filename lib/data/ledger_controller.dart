import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../core/category_style.dart' show categorySwatches;
import '../core/limits.dart';

import '../core/wib.dart';
import '../sync/errors.dart';
import 'categorizer.dart';
import 'category_cleanup.dart';
import 'csv_import.dart';
import 'ledger_repository.dart';
import 'models.dart';
import 'top_up.dart';
import 'transaction_repository.dart' show MerchantRule;
import 'trends.dart';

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

  /// Tren [months] bulan yang berakhir di bulan ini; dihitung ulang hanya bila
  /// datanya atau tanggalnya berganti.
  Trends trends(int months) {
    final today = now();
    final key = (months, today.year, today.month, today.day);
    return _trends[key] ??= Trends.of(transactions, today, months);
  }

  final _trends = <(int, int, int, int), Trends>{};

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
      // "Lainnya" selalu terakhir, juga sesudah ada kategori buatan sendiri.
      categories = [
        for (final x in c)
          if (!x.isFallback) x,
        for (final x in c)
          if (x.isFallback) x,
      ];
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
      _setRule(pattern, undo ? change.previousRule : change.categoryId);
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

  /// Aturan merchant yang menuju [categoryId], urut abjad.
  List<MerchantRule> rulesFor(String categoryId) => [
        for (final r in _rules ?? const <MerchantRule>[])
          if (r.categoryId == categoryId) r
      ]..sort((a, b) => a.pattern.compareTo(b.pattern));

  /// Pesan bila [name] tidak boleh dipakai, null bila boleh.
  String? categoryNameError(String name, {String? exceptId}) {
    final wanted = name.trim().toLowerCase();
    if (wanted.isEmpty) return 'Isi nama kategori.';
    if (wanted.runes.length > maxCategoryName) return 'Paling panjang $maxCategoryName huruf.';
    final taken = categories
        .any((c) => c.id != exceptId && c.name.trim().toLowerCase() == wanted);
    return taken ? _duplicateName : null;
  }

  static const _duplicateName = 'Nama ini sudah dipakai kategori lain.';

  static String _categoryError(Object e) => e is PostgrestException && e.code == '23505'
      ? _duplicateName
      : describeError(e);

  /// [id] terisi bila kategori tersimpan.
  Future<({String? error, String? id})> createCategory(
      {required String name, required String icon, required String color}) async {
    final invalid = categoryNameError(name);
    if (invalid != null) return (error: invalid, id: null);
    String? id;
    final error = await _write(() async {
      final created = await repository.createCategory(
          name: name.trim(), icon: icon, color: color);
      id = created;
      // Langsung tampil, juga bila muat ulang gagal.
      final at = categories.indexWhere((c) => c.isFallback);
      categories = [...categories]..insert(at < 0 ? categories.length : at,
          Category(id: created, name: name.trim(), icon: icon, color: color));
    }, _categoryError);
    return (error: error, id: id);
  }

  Future<String?> updateCategory(Category category,
      {required String name, required String icon, required String color}) async {
    // Nama "Lainnya" terkunci.
    final next = category.isFallback ? category.name : name.trim();
    if (!category.isFallback) {
      final invalid = categoryNameError(next, exceptId: category.id);
      if (invalid != null) return invalid;
    }
    return _write(
        () => repository.updateCategory(category.id, name: next, icon: icon, color: color),
        _categoryError);
  }

  /// Aturannya ikut pindah, kecuali tujuannya "Lainnya": aturan ke sana berarti
  /// "Tetap Lainnya", jadi aturannya dihapus agar namanya tampil lagi.
  Future<String?> deleteCategory(String id, String moveTo) => _queued(() => _write(() async {
        final dropRules = category(moveTo)?.isFallback ?? false;
        await repository.deleteCategory(id, moveTo);
        // Diterapkan juga di sini: bila muat ulang gagal, yang sudah hilang tidak
        // tetap bisa dipilih.
        categories = [
          for (final c in categories)
            if (c.id != id) c
        ];
        budgets = {...budgets}..remove(id);
        _all = [
          for (final t in _all)
            t.categoryId == id ? t.withCategory(moveTo, t.categorySource) : t
        ];
        // Juga bila muat ulang aturan gagal, tidak ada aturan yang menunjuk yang sudah hilang.
        _rules = _rules == null
            ? null
            : [
                for (final r in _rules!)
                  if (!dropRules || r.categoryId != id)
                    r.categoryId == id ? (pattern: r.pattern, categoryId: moveTo) : r
              ];
      }));

  /// Rencana dan tulis antre seperti [assignCategory]; urungkan dengan [undoCategory].
  Future<({String? error, CategoryChange change})> moveRule(MerchantRule rule, String categoryId) =>
      _queued(() async {
        final change = planRuleMove(rule, categoryId,
            transactions: transactions, rules: _rules ?? const []);
        final error = await _write(() async {
          await repository.assignCategory(change);
          _apply(change);
        });
        return (error: error, change: change);
      });

  Future<String?> deleteRule(MerchantRule rule) => _queued(() => _write(() async {
        await repository.deleteRule(rule.pattern);
        _setRule(rule.pattern, null);
      }));

  Future<String?> restoreRule(MerchantRule rule) => _queued(() => _write(() async {
        await repository.saveRule(rule.pattern, rule.categoryId);
        _setRule(rule.pattern, rule.categoryId);
      }));

  void _setRule(String pattern, String? categoryId) => _rules = [
        for (final r in _rules ?? const <MerchantRule>[])
          if (r.pattern != pattern) r,
        if (categoryId != null) (pattern: pattern, categoryId: categoryId),
      ];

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

  /// true sesudah keluar akun: tidak ada tulisan impor lagi.
  bool get isDisposed => _disposed;

  /// Rencana impor terhadap data yang baru dibaca dari server, bukan dari layar.
  /// Hapus yang masih ditunda diselesaikan dulu agar tidak dihitung "sudah ada".
  Future<ImportPlan> previewImport(ParsedCsv parsed) => _queued(() async {
        await flushDeletes();
        final (t, c) = await (repository.transactions(), repository.categories()).wait;
        return planImport(parsed, t, c);
      });

  /// Menulis dan memuat ulang sekali. Duplikat dinilai ulang di sini, jadi
  /// mengulang sesudah gagal sebagian aman.
  Future<({List<String> ids, int total, String? error})> importRows(ParsedCsv parsed) =>
      _queued(() async {
        final ids = <String>[];
        var total = 0;
        String? message;
        try {
          await flushDeletes();
          final (t, c) = await (repository.transactions(), repository.categories()).wait;
          final plan = planImport(parsed, t, c);
          total = plan.rows.length;
          final all = [...c];
          for (final name in plan.newCategories) {
            _checkAlive();
            const icon = 'more_horiz';
            final color = categorySwatches.first.hex;
            final id = await repository.createCategory(name: name, icon: icon, color: color);
            all.add(Category(id: id, name: name, icon: icon, color: color));
          }
          final rows = assignImportCategories(plan.rows, all);
          for (var i = 0; i < rows.length; i += importBatch) {
            _checkAlive();
            ids.addAll(await repository.insertImported(rows.skip(i).take(importBatch).toList()));
          }
        } catch (e) {
          message = ids.isEmpty
              ? 'Belum tersimpan. ${describeError(firstError(e))}'
              : '${ids.length} dari $total transaksi masuk. Coba lagi untuk sisanya.';
          if (ids.isNotEmpty) describeError(firstError(e));
        }
        if (!_disposed) await load();
        return (ids: ids, total: total, error: message);
      });

  /// "Batalkan impor". [left] = id yang belum terhapus.
  Future<({List<String> left, String? error})> undoImport(List<String> ids) => _queued(() async {
        var done = 0;
        String? message;
        try {
          while (done < ids.length) {
            _checkAlive();
            final batch = ids.skip(done).take(deleteBatch).toList();
            await repository.deleteImported(batch);
            done += batch.length;
          }
        } catch (e) {
          describeError(e);
          message = 'Belum semua terhapus. Periksa internet, lalu coba lagi.';
        }
        if (!_disposed) await load();
        return (left: ids.sublist(done), error: message);
      });

  void _checkAlive() {
    if (_disposed) throw StateError('akun sudah keluar');
  }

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

  Future<String?> _write(Future<void> Function() action,
      [String Function(Object) describe = describeError]) async {
    String? message;
    try {
      await action();
    } catch (e) {
      message = 'Belum tersimpan. ${describe(e)}';
    }
    // Muat ulang juga saat gagal: sebagian langkah mungkin sudah tersimpan.
    await load();
    return message;
  }

  void _notify() {
    _view = null;
    _cleanup = null;
    _trends.clear();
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
