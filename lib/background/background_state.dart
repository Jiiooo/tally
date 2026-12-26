import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/language.dart';
import '../data/budget_watch.dart';
import '../sync/errors.dart';

/// Hasil run latar terakhir. Hanya waktu, status, jumlah, dan pesan tetap.
enum RunStatus { ok, problem, needsGmail, mismatch, needsOpen }

class LastRun {
  const LastRun(this.at, this.status, {this.count = 0, this.message, this.language});

  final DateTime at;
  final RunStatus status;

  /// Transaksi baru yang masuk.
  final int count;

  /// Pesan tetap dari `describeError`; tidak pernah teks exception.
  final String? message;

  /// Bahasa saat [message] ditulis; catatan lama tidak punya (Indonesia).
  final AppLanguage? language;

  /// [message] dalam bahasa sekarang; null bila dari bahasa lain dan tidak dikenali.
  String? get _translated {
    final saved = message;
    if (saved == null || (language ?? AppLanguage.id) == appLanguage) return saved;
    final text = relocalize(saved);
    return text == saved ? null : text;
  }

  /// Satu kalimat untuk Pengaturan.
  String get summary => switch (status) {
    RunStatus.ok => count == 0
        ? tr('Tidak ada transaksi baru', 'No new transactions')
        : tr('$count transaksi baru', plural(count, 'new transaction')),
    RunStatus.problem =>
      _translated ?? tr('Gagal. Dicoba lagi nanti.', "Didn't work. Tally will try again later."),
    RunStatus.needsGmail => tr('Izin Gmail perlu diperbarui', 'Gmail access needs updating'),
    RunStatus.mismatch => tr('Akun Gmail tidak cocok dengan akun Tally', "The Gmail account doesn't match your Tally account"),
    RunStatus.needsOpen => tr('Sesi habis. Buka Tally untuk memperbaruinya', 'Session ended. Open Tally to renew it'),
  };
}

/// Kenapa sinkron otomatis macet.
enum SyncStuck {
  /// Tidak ada run sama sekali: HP menghentikan Tally.
  killed,

  /// Run berjalan, tetapi tidak ada yang berhasil.
  failing,
}

/// Batas macet: lebih dari ini tanpa keberhasilan.
const stuckAfter = Duration(hours: 24);

/// null = baik-baik saja. Waktu di masa depan (jam HP diubah) tidak dianggap macet.
SyncStuck? syncStuck({
  required bool enabled,
  required DateTime? since,
  required DateTime? ok,
  required DateTime? lastRun,
  required DateTime now,
}) {
  final reference = ok ?? since;
  if (!enabled || reference == null || now.difference(reference) <= stuckAfter) return null;
  return lastRun == null || now.difference(lastRun) > stuckAfter
      ? SyncStuck.killed
      : SyncStuck.failing;
}

/// Pilihan dan catatan sinkron latar. Milik satu akun ([owner]) pada satu waktu;
/// dibaca ulang dari HP karena ditulis dua isolate.
class BackgroundState {
  const BackgroundState();

  static const _owner = 'bg_owner';
  static const _enabled = 'bg_enabled';
  static const _notify = 'bg_notify';
  static const _last = 'bg_last';
  static const _authNotified = 'bg_auth_notified';
  static const _offerReady = 'bg_offer_ready';
  static const _offerDone = 'bg_offer_done_';
  static const _since = 'bg_since';
  static const _ok = 'bg_ok';
  static const _warnUntil = 'bg_warn_until';

  Future<SharedPreferences> _prefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs;
  }

  Future<String?> owner() async => (await _prefs()).getString(_owner);

  /// true bila sinkron latar menyala untuk [userId].
  Future<bool> isOn(String userId) async {
    final p = await _prefs();
    return p.getString(_owner) == userId && (p.getBool(_enabled) ?? false);
  }

  Future<
    ({
      bool enabled,
      bool notify,
      bool offer,
      LastRun? last,
      DateTime? since,
      DateTime? ok,
      DateTime? warnUntil,
    })
  >
  read(String userId) async {
    final p = await _prefs();
    final mine = p.getString(_owner) == userId;
    final enabled = mine && (p.getBool(_enabled) ?? false);
    return (
      enabled: enabled,
      notify: mine && (p.getBool(_notify) ?? false),
      offer:
          mine &&
          !enabled &&
          (p.getBool(_offerReady) ?? false) &&
          !(p.getBool('$_offerDone$userId') ?? false),
      last: mine ? _decode(p.getString(_last)) : null,
      since: mine ? _time(p.getString(_since)) : null,
      ok: mine ? _time(p.getString(_ok)) : null,
      warnUntil: mine ? _time(p.getString(_warnUntil)) : null,
    );
  }

  static DateTime? _time(String? text) => text == null ? null : DateTime.tryParse(text);
  static String _text(DateTime time) => time.toUtc().toIso8601String();

  /// Jadikan [userId] pemilik. true bila sebelumnya milik akun lain (atau kosong)
  /// sehingga sisa catatannya dibuang.
  Future<bool> bind(String userId) async {
    final p = await _prefs();
    final previous = p.getString(_owner);
    if (previous == userId) return false;
    if (previous != null) await clear();
    await p.setString(_owner, userId);
    return true;
  }

  /// Menyalakan dari keadaan mati memulai hitungan macet dari [now].
  Future<void> setEnabled(bool value, {DateTime? now}) async {
    final p = await _prefs();
    if (value && !(p.getBool(_enabled) ?? false)) {
      await p.setString(_since, _text(now ?? DateTime.now()));
      await p.remove(_ok);
      await p.remove(_warnUntil);
    }
    await p.setBool(_enabled, value);
  }

  /// Pemasangan lama yang sudah menyala belum punya titik awal: diisi sekali.
  Future<void> startCounting(DateTime now) async {
    final p = await _prefs();
    if (p.getString(_since) != null) return;
    await p.setString(_since, _text(now));
    final last = _decode(p.getString(_last));
    if (p.getString(_ok) == null && last?.status == RunStatus.ok) {
      await p.setString(_ok, _text(last!.at));
    }
  }

  Future<void> snooze(DateTime until) async =>
      (await _prefs()).setString(_warnUntil, _text(until));
  Future<void> setNotify(bool value) async => (await _prefs()).setBool(_notify, value);

  Future<bool> notify() async => (await _prefs()).getBool(_notify) ?? false;

  Future<void> offerReady() async => (await _prefs()).setBool(_offerReady, true);
  Future<void> offerDone(String userId) async =>
      (await _prefs()).setBool('$_offerDone$userId', true);

  Future<void> record(LastRun run) async {
    final p = await _prefs();
    await p.setString(
      _last,
      jsonEncode({
        'at': _text(run.at),
        'status': run.status.name,
        'count': run.count,
        'message': run.message,
        'lang': (run.language ?? appLanguage).name,
      }),
    );
    if (run.status == RunStatus.ok) await p.setString(_ok, _text(run.at));
  }

  Future<bool> authNotified() async => (await _prefs()).getBool(_authNotified) ?? false;
  Future<void> setAuthNotified(bool value) async => (await _prefs()).setBool(_authNotified, value);

  /// Saat keluar atau ganti akun. Titik awal anggaran (berisi angka belanja) ikut
  /// dibuang; catatan "sudah diberitahukan" dan "tawaran sudah dijawab" tetap.
  Future<void> clear() async {
    final p = await _prefs();
    final previous = p.getString(_owner);
    if (previous != null) await p.remove(BudgetWatch.baselineKey(previous));
    for (final key in const [
      _owner,
      _enabled,
      _notify,
      _last,
      _authNotified,
      _offerReady,
      _since,
      _ok,
      _warnUntil,
    ]) {
      await p.remove(key);
    }
  }

  /// Akun dihapus: semua catatan miliknya ikut, juga "tawaran sudah dijawab".
  Future<void> forget(String userId) async {
    final p = await _prefs();
    if (p.getString(_owner) == userId) await clear();
    await p.remove('$_offerDone$userId');
  }

  static LastRun? _decode(String? json) {
    if (json == null) return null;
    try {
      final map = jsonDecode(json) as Map<String, dynamic>;
      return LastRun(
        DateTime.parse(map['at'] as String),
        RunStatus.values.byName(map['status'] as String),
        count: map['count'] as int,
        message: map['message'] as String?,
        language: AppLanguage.values.asNameMap()[map['lang']],
      );
    } catch (_) {
      return null;
    }
  }
}
