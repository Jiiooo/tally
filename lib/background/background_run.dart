import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' hide Category;
import 'package:google_sign_in/google_sign_in.dart' show GoogleSignInException;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' show Session;

import '../auth/session_store.dart';
import '../core/category_style.dart';
import '../core/language.dart';
import '../core/wib.dart';
import '../data/bill_watch.dart';
import '../data/bills.dart';
import '../data/budget_watch.dart';
import '../data/ledger_repository.dart';
import '../data/models.dart';
import '../data/top_up.dart';
import '../data/transaction_repository.dart';
import '../gmail/gmail_client.dart';
import '../parsers/bank_parser.dart';
import '../sync/errors.dart';
import '../sync/sync_service.dart';
import 'background_state.dart';
import 'isolate_lock.dart';
import 'notices.dart';
import 'notifier.dart';

/// Akses data satu run, memakai satu access token.
typedef Backend = ({
  TransactionRepository sync,
  LedgerRepository ledger,
  Future<void> Function() close,
});

typedef _Snapshot = ({
  List<Txn> transactions,
  List<Category> categories,
  List<ParseFailure> failures,
});

/// Satu sinkron saat aplikasi tidak tampil. Aturannya:
///  * tidak pernah memunculkan dialog, keluar akun, atau menghapus sesi;
///  * tidak berjalan bersama aplikasi ([ui], [syncLock]);
///  * hanya untuk akun yang menyalakannya, diperiksa lagi sebelum memberi tahu;
///  * log hanya berisi jenis error.
class BackgroundRun {
  BackgroundRun({
    required this.store,
    required this.refresher,
    required this.supabaseUrl,
    required this.anonKey,
    required this.open,
    required this.connect,
    required this.notifier,
    this.state = const BackgroundState(),
    this.ui = IsolateLock.ui,
    this.syncLock = IsolateLock.sync,
    this.notifyLock = IsolateLock.notify,
    this.deadline = const Duration(minutes: 3),
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final SessionStore store;

  /// `SessionGuard`: refresh di bawah kunci yang sama dengan aplikasi.
  final http.Client refresher;
  final String supabaseUrl;
  final String anonKey;
  final Backend Function(Session session) open;

  /// Gmail tanpa dialog untuk satu alamat; null = izin belum ada.
  final Future<GmailClient?> Function(String email) connect;
  final Notifier notifier;
  final BackgroundState state;
  final IsolateLock ui, syncLock, notifyLock;

  /// Sesudah ini tidak ada email baru yang diambil; checkpoint ditahan.
  final Duration deadline;
  final DateTime Function() now;

  /// Sisa umur access token yang cukup untuk satu run.
  static const _margin = Duration(minutes: 10);

  /// false = coba lagi nanti (back-off WorkManager). [force] hanya untuk debug:
  /// jalan walau aplikasi sedang tampil.
  Future<bool> run({bool force = false}) async {
    // Notifikasi dibuat di sini, jadi bahasanya dibaca ulang tiap run.
    await loadSavedLanguage();
    // Aplikasi yang tampil menyinkronkan sendiri.
    if (!force && await ui.isHeld()) return true;
    final session = await store.session();
    if (session == null || !await state.isOn(session.user.id)) return true;
    final release = await syncLock.acquire();
    if (release == null) return true;
    final userId = session.user.id;
    Backend? backend;
    try {
      final fresh = await _fresh(session);
      if (fresh.session == null) {
        await _record(
          userId,
          fresh.retry
              ? LastRun(now(), RunStatus.problem, message: _offline)
              : LastRun(now(), RunStatus.needsOpen),
        );
        return !fresh.retry;
      }
      // Akun berganti selagi refresh: run ini milik akun sebelumnya.
      if (fresh.session!.user.id != userId) return true;
      backend = open(fresh.session!);
      return await _sync(fresh.session!, backend, force);
    } catch (e) {
      debugPrint('sync latar gagal: ${e.runtimeType}');
      await _record(
        userId,
        LastRun(now(), RunStatus.problem, message: describeError(firstError(e))),
      );
      return false;
    } finally {
      await backend?.close();
      release();
    }
  }

  static String get _offline => tr('Tidak bisa terhubung. Periksa internet, lalu coba lagi.',
      "Can't connect. Check your internet, then try again.");

  /// Refresh hanya bila token hampir habis. Sesi tidak pernah dibuang di sini.
  Future<({Session? session, bool retry})> _fresh(Session session) async {
    final expiresAt = session.expiresAt;
    if (expiresAt != null &&
        DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000).difference(now()) > _margin) {
      return (session: session, retry: false);
    }
    if (session.refreshToken == null) return (session: null, retry: false);
    try {
      final response = await refresher.post(
        Uri.parse('$supabaseUrl/auth/v1/token?grant_type=refresh_token'),
        headers: {
          'apikey': anonKey,
          'Authorization': 'Bearer $anonKey',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode({'refresh_token': session.refreshToken}),
      );
      final status = response.statusCode;
      if (status >= 200 && status < 300) {
        final fresh = SessionStore.parse(utf8.decode(response.bodyBytes));
        if (fresh != null) return (session: fresh, retry: false);
      }
      // Ditolak: hanya aplikasi yang boleh memutuskan pengguna harus masuk lagi.
      return (session: null, retry: status < 400 || status == 429 || status >= 500);
    } catch (e) {
      debugPrint('refresh latar gagal: ${e.runtimeType}');
      return (session: null, retry: true);
    }
  }

  Future<bool> _sync(Session session, Backend backend, bool force) async {
    final userId = session.user.id, email = session.user.email ?? '';
    final metadata = session.user.userMetadata;
    final before = await _load(backend.ledger);
    var unauthorized = false;
    final service = SyncService(
      repository: backend.sync,
      connect: ({bool interactive = false}) async {
        final GmailClient? client;
        try {
          client = await connect(email);
        } on GoogleSignInException {
          // Gangguan Play Services atau jaringan, bukan "izin belum ada".
          throw TimeoutException('gmail');
        }
        if (client == null) {
          unauthorized = true;
          return null;
        }
        return _DeadlineGmail(client, now().add(deadline), now);
      },
    );
    final result = await service.run(
      userEmail: email,
      ownerName: (metadata?['full_name'] ?? metadata?['name']) as String?,
    );

    final mismatch = result.accountMismatch != null;
    if (unauthorized || mismatch) {
      await _record(userId, LastRun(now(), mismatch ? RunStatus.mismatch : RunStatus.needsGmail));
      await _deliver(userId, force, () async {
        if (await state.authNotified()) return;
        if (await notifier.show(gmailNotice(mismatch: mismatch))) {
          await state.setAuthNotified(true);
        }
      });
      return true;
    }
    // Diambil sebelum kunci notifikasi: keluar akun tidak boleh menunggu jaringan.
    final budgets = await _budgets(backend.ledger);
    // Tanpa baris baru dan tanpa anggaran, riwayat tidak perlu diunduh dua kali.
    // Dengan anggaran tetap dibaca ulang: sync juga menghitung ulang transfer
    // internal dan kategori.
    final reload = result.inserted + result.failed > 0 || (budgets?.isNotEmpty ?? false);
    final after = reload ? await _load(backend.ledger) : before;
    final known = {for (final t in before.transactions) t.id};
    final knownFailures = {for (final f in before.failures) f.id};
    final fresh = [
      for (final t in after.transactions)
        if (!t.manual && !known.contains(t.id)) t,
    ];
    final toReview = after.failures.where((f) => !knownFailures.contains(f.id)).length;

    // Pengingat hanya sesudah sinkron yang berhasil: pembayaran yang belum masuk
    // tidak boleh ditagih.
    final bills = result.error == null && !result.needsAuth
        ? await _bills(backend.ledger)
        : null;

    await _deliver(userId, force, () async {
      final notice = transactionsNotice(fresh, toReview);
      if (notice != null) await notifier.show(notice);
      if (budgets != null) await _announceBudgets(userId, budgets, after);
      if (bills != null) await _remindBills(userId, bills, after);
    });

    // Token ditolak (401) di tengah run dan sudah dibuang; run berikutnya meminta
    // yang baru. Diperiksa sesudah notifikasi: baris yang sudah tersimpan tidak
    // akan terhitung baru lagi.
    if (result.needsAuth) {
      await _record(
        userId,
        LastRun(now(), RunStatus.problem, message: tr('Izin Google belum berhasil. Dicoba lagi.', "Google access didn't work. Tally will try again.")),
      );
      return false;
    }

    await _record(
      userId,
      result.error == null
          ? LastRun(now(), RunStatus.ok, count: fresh.where((t) => !t.isInternal).length)
          : LastRun(now(), RunStatus.problem, message: result.error),
    );
    if (result.error == null) await state.setAuthNotified(false);
    return result.error == null;
  }

  /// null = tidak terbaca: titik awal tidak digeser, dinilai lagi nanti.
  Future<Map<String, double>?> _budgets(LedgerRepository ledger) async {
    try {
      return await ledger.budgets().timeout(const Duration(seconds: 30));
    } catch (e) {
      debugPrint('anggaran tidak terbaca: ${e.runtimeType}');
      return null;
    }
  }

  /// null = tidak terbaca (atau tabelnya belum ada): tanpa pengingat.
  Future<List<Bill>?> _bills(LedgerRepository ledger) async {
    try {
      return await ledger.bills().timeout(const Duration(seconds: 30));
    } catch (e) {
      debugPrint('tagihan tidak terbaca: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> _remindBills(String userId, List<Bill> bills, _Snapshot data) =>
      BillWatch(userId).evaluate(
        bills: bills,
        transactions: data.transactions,
        now: toWib(now()),
        deliver: (due) => notifier.show(billNotice(due)),
      );

  Future<void> _announceBudgets(String userId, Map<String, double> budgets, _Snapshot data) async {
    Category? category(String id) => data.categories.where((c) => c.id == id).firstOrNull;
    await BudgetWatch(userId).evaluate(
      transactions: data.transactions,
      budgets: budgets,
      known: (id) => category(id) != null,
      now: toWib(now()),
      deliver: (alerts) => notifier.show(budgetNotice(alerts, (id) => categoryName(category(id)))),
    );
  }

  static Future<_Snapshot> _load(LedgerRepository ledger) async {
    final (transactions, categories, failures) = await (
      ledger.transactions(),
      ledger.categories(),
      ledger.parseFailures(),
    ).wait;
    return (
      transactions: applyTopUps(transactions),
      categories: markBuiltInTwins(categories),
      failures: failures,
    );
  }

  Future<bool> _stillMine(String userId) async =>
      await state.isOn(userId) && (await store.session())?.user.id == userId;

  /// Menampilkan notifikasi hanya bila masih akun yang sama, sakelar notifikasi
  /// menyala, dan aplikasi tidak tampil. Keluar akun menunggu kunci yang sama.
  Future<void> _deliver(String userId, bool force, Future<void> Function() action) async {
    final release = await notifyLock.acquire(wait: const Duration(seconds: 10));
    if (release == null) return;
    try {
      if (!await _stillMine(userId) || !await state.notify()) return;
      if (!force && await ui.isHeld()) return;
      await action();
    } finally {
      release();
    }
  }

  Future<void> _record(String userId, LastRun run) async {
    if (await state.isOn(userId)) await state.record(run);
  }
}

/// Membatasi lama run: sesudah [_end], email berikutnya gagal seperti jaringan
/// putus, sehingga `SyncService` selesai rapi dan checkpoint tidak maju.
class _DeadlineGmail implements GmailClient {
  _DeadlineGmail(this._inner, this._end, this._now);

  final GmailClient _inner;
  final DateTime _end;
  final DateTime Function() _now;

  @override
  Future<EmailMessage> fetch(String id) async {
    if (!_now().isBefore(_end)) throw TimeoutException('batas waktu run latar');
    return _inner.fetch(id);
  }

  @override
  Future<String> emailAddress() => _inner.emailAddress();

  @override
  Future<List<String>> searchIds(String query) => _inner.searchIds(query);

  @override
  Future<void> invalidateToken() => _inner.invalidateToken();

  @override
  void close() => _inner.close();
}
