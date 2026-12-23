import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Kunci yang sama dengan penyimpanan bawaan supabase_flutter, agar pengguna
/// lama tetap masuk.
String supabaseSessionKey(String url) => 'sb-${Uri.parse(url).host.split(".").first}-auth-token';

/// Sesi Supabase tersimpan. Selalu dibaca ulang dari HP: isolate lain (aplikasi
/// atau worker latar) bisa baru saja menulisnya. Isinya tidak pernah di-log.
class SessionStore {
  const SessionStore(this.key);

  final String key;

  Future<SharedPreferences> _prefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs;
  }

  Future<String?> read() async => (await _prefs()).getString(key);

  Future<Session?> session() async => parse(await read());

  static Session? parse(String? json) {
    if (json == null) return null;
    try {
      return Session.fromJson(jsonDecode(json) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String json) async => (await _prefs()).setString(key, json);

  /// Sesi yang lebih lama tidak pernah menimpa yang lebih baru untuk akun yang
  /// sama (supabase_flutter menyimpan belakangan, lewat event).
  Future<void> writeIfNotOlder(String json) async {
    final prefs = await _prefs();
    final stored = parse(prefs.getString(key)), incoming = parse(json);
    if (stored != null && incoming != null && stored.user.id == incoming.user.id) {
      final a = _issuedAt(stored), b = _issuedAt(incoming);
      if (a != null && b != null && b < a) return;
    }
    await prefs.setString(key, json);
  }

  Future<void> remove() async => (await _prefs()).remove(key);

  static int? _issuedAt(Session session) {
    try {
      final payload = session.accessToken.split('.')[1];
      final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(payload))));
      return ((claims as Map<String, dynamic>)['iat'] as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }
}

/// Pengganti penyimpanan bawaan supabase_flutter, di kunci yang sama.
class GuardedSessionStorage extends LocalStorage {
  const GuardedSessionStorage(this.store);

  final SessionStore store;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => await store.read() != null;

  @override
  Future<String?> accessToken() => store.read();

  @override
  Future<void> removePersistedSession() => store.remove();

  @override
  Future<void> persistSession(String persistSessionString) =>
      store.writeIfNotOlder(persistSessionString);
}
