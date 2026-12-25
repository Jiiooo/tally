import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tally_notify/tally_notify.dart';

import 'update_client.dart';
import 'update_info.dart';

typedef AppVersion = ({int build, String name});

enum UpdateAnswer { upToDate, available, failed }

const updateCheckedKey = 'update_checked';
const updateBodyKey = 'update_body';
const updateSnoozeUntilKey = 'update_snooze_until';
const updateSnoozeBuildKey = 'update_snooze_build';

Future<AppVersion?> _installed() async {
  final map = await TallyNotify.appVersion();
  return switch (map) {
    {'build': final int build, 'name': final String name} => (build: build, name: name),
    _ => null,
  };
}

/// Kabar versi baru. Per HP, bukan per akun. Tidak pernah mengunduh atau
/// memasang apa pun; semua kegagalan diam (hanya jenisnya yang dicatat).
class UpdateController extends ChangeNotifier {
  UpdateController({
    Future<List<int>> Function()? fetch,
    Future<AppVersion?> Function()? version,
    Future<bool> Function(String url)? openWeb,
    DateTime Function()? now,
  }) : _fetch = fetch ?? UpdateClient().fetch,
       _version = version ?? _installed,
       _open = openWeb ?? TallyNotify.openWeb,
       _now = now ?? DateTime.now;

  final Future<List<int>> Function() _fetch;
  final Future<AppVersion?> Function() _version;
  final Future<bool> Function(String url) _open;
  final DateTime Function() _now;

  AppVersion? installed;
  UpdateInfo? _info;
  int? _snoozedBuild;
  DateTime? _snoozedUntil;
  Future<void>? _loading;
  bool _disposed = false;

  /// Lebih baru dari yang terpasang. Versi terpasang tidak diketahui: tidak ada.
  UpdateInfo? get newer {
    final info = _info, mine = installed;
    return info != null && mine != null && info.build > mine.build ? info : null;
  }

  /// Yang tampil di Ringkasan: [newer] yang tidak sedang ditunda.
  UpdateInfo? get notice {
    final info = newer;
    if (info == null ||
        updateSnoozed(info.build,
            snoozedBuild: _snoozedBuild, until: _snoozedUntil, now: _now())) {
      return null;
    }
    return info;
  }

  /// Versi terpasang dan jawaban terakhir yang tersimpan. Tanpa jaringan.
  Future<void> load() => _loading ??= _guard(() async {
    final prefs = await SharedPreferences.getInstance();
    final body = prefs.getString(updateBodyKey);
    if (body != null) _info = parseUpdate(utf8.encode(body));
    _snoozedBuild = prefs.getInt(updateSnoozeBuildKey);
    final until = prefs.getInt(updateSnoozeUntilKey);
    if (until != null) _snoozedUntil = DateTime.fromMillisecondsSinceEpoch(until);
    installed = await _version();
    _notify();
  });

  /// Pemeriksaan otomatis. Panggil hanya sesudah muat data pertama selesai.
  Future<void> check() async {
    await load();
    await _guard(() async {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(updateCheckedKey);
      if (!checkDue(
          last == null ? null : DateTime.fromMillisecondsSinceEpoch(last), _now())) {
        // Kartu yang ditunda bisa sudah waktunya tampil lagi.
        _notify();
        return;
      }
      await _request(prefs);
    });
  }

  /// Diminta pengguna: tidak memedulikan batas 24 jam.
  Future<UpdateAnswer> checkNow() async {
    await load();
    var answered = false;
    await _guard(() async {
      answered = await _request(await SharedPreferences.getInstance());
    });
    if (!answered || installed == null) return UpdateAnswer.failed;
    return newer == null ? UpdateAnswer.upToDate : UpdateAnswer.available;
  }

  /// Dicatat sebelum meminta, agar kegagalan pun tidak diulang terus.
  Future<bool> _request(SharedPreferences prefs) async {
    await prefs.setInt(updateCheckedKey, _now().millisecondsSinceEpoch);
    final bytes = await _fetch();
    final info = parseUpdate(bytes);
    if (info == null) return false;
    _info = info;
    await prefs.setString(updateBodyKey, utf8.decode(bytes));
    _notify();
    return true;
  }

  Future<void> snooze() => _guard(() async {
    final info = newer;
    if (info == null) return;
    _snoozedBuild = info.build;
    _snoozedUntil = _now().add(snoozeUpdateFor);
    _notify();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(updateSnoozeBuildKey, info.build);
    await prefs.setInt(updateSnoozeUntilKey, _snoozedUntil!.millisecondsSinceEpoch);
  });

  /// false bila tidak ada yang bisa membukanya.
  Future<bool> open(String url) async {
    var opened = false;
    if (isSitePage(url)) await _guard(() async => opened = await _open(url));
    return opened;
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('versi baru: ${e.runtimeType}');
    }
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
