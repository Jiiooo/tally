/// Pengirim yang sudah pernah dicari di Gmail, per akun, disimpan di HP.
///
/// Sinkron hanya melihat ke belakang sampai sinkron terakhir, jadi email bank
/// yang baru didukung tidak akan pernah terambil tanpa catatan ini.
///
/// Waktu sinkron lengkap terakhir di HP ini ikut disimpan: HP lain dengan versi
/// lama memajukan waktu di server tanpa mencari bank baru.
library;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Yang didukung sebelum catatan ini ada: pemasangan lama yang sudah pernah
/// sinkron dianggap sudah mencari pengirim ini.
const legacySenders = {
  'noreply.livin@bankmandiri.co.id',
  'wondr@bni.co.id',
  'receipts@blubybcadigital.id',
  'info@jago.com',
};

class SearchedSenders {
  const SearchedSenders();

  static String key(String userId) => 'sync_senders_$userId';

  /// Dibaca ulang dari HP karena ditulis dua isolate. Tidak terbaca dianggap
  /// belum ada: paling buruk email lama diambil lagi, dan itu tidak menggandakan.
  Future<Set<String>> read(String userId, {required bool syncedBefore}) async {
    List<String>? saved;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      saved = prefs.getStringList(key(userId));
    } catch (e) {
      debugPrint('catatan pengirim tidak terbaca: ${e.runtimeType}');
    }
    return saved?.toSet() ?? (syncedBefore ? legacySenders : const {});
  }

  static String timeKey(String userId) => 'sync_time_$userId';

  /// Waktu sinkron lengkap terakhir di HP ini; null bila belum ada.
  Future<DateTime?> readTime(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return DateTime.tryParse(prefs.getString(timeKey(userId)) ?? '');
    } catch (e) {
      debugPrint('waktu sinkron HP tidak terbaca: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> save(String userId, Set<String> senders, DateTime at) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(key(userId), senders.toList());
      await prefs.setString(timeKey(userId), at.toUtc().toIso8601String());
    } catch (e) {
      debugPrint('catatan pengirim tidak tersimpan: ${e.runtimeType}');
    }
  }
}
