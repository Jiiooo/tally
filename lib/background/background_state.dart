import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/budget_watch.dart';

/// Hasil run latar terakhir. Hanya waktu, status, jumlah, dan pesan tetap.
enum RunStatus { ok, problem, needsGmail, mismatch, needsOpen }

class LastRun {
  const LastRun(this.at, this.status, {this.count = 0, this.message});

  final DateTime at;
  final RunStatus status;

  /// Transaksi baru yang masuk.
  final int count;

  /// Pesan tetap dari `describeError`; tidak pernah teks exception.
  final String? message;

  /// Satu kalimat untuk Pengaturan.
  String get summary => switch (status) {
    RunStatus.ok => count == 0 ? 'Tidak ada transaksi baru' : '$count transaksi baru',
    RunStatus.problem => message ?? 'Gagal. Dicoba lagi nanti.',
    RunStatus.needsGmail => 'Izin Gmail perlu diperbarui',
    RunStatus.mismatch => 'Akun Gmail tidak cocok dengan akun Tally',
    RunStatus.needsOpen => 'Sesi habis. Buka Tally untuk memperbaruinya',
  };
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

  Future<({bool enabled, bool notify, bool offer, LastRun? last})> read(String userId) async {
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
    );
  }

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

  Future<void> setEnabled(bool value) async => (await _prefs()).setBool(_enabled, value);
  Future<void> setNotify(bool value) async => (await _prefs()).setBool(_notify, value);

  Future<bool> notify() async => (await _prefs()).getBool(_notify) ?? false;

  Future<void> offerReady() async => (await _prefs()).setBool(_offerReady, true);
  Future<void> offerDone(String userId) async =>
      (await _prefs()).setBool('$_offerDone$userId', true);

  Future<void> record(LastRun run) async => (await _prefs()).setString(
    _last,
    jsonEncode({
      'at': run.at.toUtc().toIso8601String(),
      'status': run.status.name,
      'count': run.count,
      'message': run.message,
    }),
  );

  Future<bool> authNotified() async => (await _prefs()).getBool(_authNotified) ?? false;
  Future<void> setAuthNotified(bool value) async => (await _prefs()).setBool(_authNotified, value);

  /// Saat keluar atau ganti akun. Titik awal anggaran (berisi angka belanja) ikut
  /// dibuang; catatan "sudah diberitahukan" dan "tawaran sudah dijawab" tetap.
  Future<void> clear() async {
    final p = await _prefs();
    final previous = p.getString(_owner);
    if (previous != null) await p.remove(BudgetWatch.baselineKey(previous));
    for (final key in const [_owner, _enabled, _notify, _last, _authNotified, _offerReady]) {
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
      );
    } catch (_) {
      return null;
    }
  }
}
