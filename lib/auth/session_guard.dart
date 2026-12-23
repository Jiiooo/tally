import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' show Session;

import '../background/isolate_lock.dart';
import 'session_store.dart';

/// Satu-satunya jalan refresh token, untuk aplikasi dan worker latar.
///
/// Refresh token Supabase sekali pakai. Memakai token yang lebih tua dari induk
/// token aktif mencabut seluruh sesi: pengguna keluar. Karena itu setiap
/// permintaan refresh di sini, di bawah kunci antar-isolate:
///  1. membaca ulang sesi tersimpan;
///  2. bila token tersimpan sudah lebih baru dari yang dipegang peminta, memakai
///     yang tersimpan (langsung dijawab bila masih berlaku, tanpa jaringan);
///  3. menyimpan hasilnya sebelum melepas kunci.
/// Permintaan lain (data, login) lewat apa adanya.
class SessionGuard extends http.BaseClient {
  SessionGuard(
    this.store, {
    http.Client? inner,
    this.lock = IsolateLock.session,
    this.wait = const Duration(seconds: 30),
    this.timeout = const Duration(seconds: 20),
  }) : _inner = inner ?? http.Client();

  final SessionStore store;
  final IsolateLock lock;
  final Duration wait;
  final Duration timeout;
  final http.Client _inner;

  static bool _isRefresh(http.BaseRequest r) =>
      r is http.Request &&
      r.url.path.endsWith('/auth/v1/token') &&
      r.url.queryParameters['grant_type'] == 'refresh_token';

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _isRefresh(request) ? _refresh(request as http.Request) : _inner.send(request);

  Future<http.StreamedResponse> _refresh(http.Request request) async {
    final release = await lock.acquire(wait: wait);
    // gotrue menganggap ini gangguan jaringan: sesi dipertahankan, dicoba lagi.
    if (release == null) throw http.ClientException('sesi sedang diperbarui', request.url);
    try {
      final asked = (jsonDecode(request.body) as Map<String, dynamic>)['refresh_token'];
      final stored = await store.session();
      var token = asked;
      final newer = stored?.refreshToken;
      if (stored != null && newer != null && newer != asked) {
        if (!stored.isExpired) return _json(utf8.encode(jsonEncode(stored.toJson())), 200);
        token = newer;
      }
      final forward = http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..bodyBytes = utf8.encode(jsonEncode({'refresh_token': token}));
      final response = await http.Response.fromStream(await _inner.send(forward).timeout(timeout))
          .timeout(timeout);
      if (stored != null && response.statusCode >= 200 && response.statusCode < 300) {
        final session = _parse(response.bodyBytes);
        // Keluar atau ganti akun selagi permintaan berjalan: jangan dihidupkan lagi.
        if (session != null && (await store.session())?.refreshToken == stored.refreshToken) {
          await store.write(jsonEncode(session.toJson()));
        }
      }
      return _json(response.bodyBytes, response.statusCode, response.headers);
    } finally {
      release();
    }
  }

  static Session? _parse(List<int> body) => SessionStore.parse(utf8.decode(body));

  static http.StreamedResponse _json(
    List<int> body,
    int status, [
    Map<String, String> headers = const {'content-type': 'application/json; charset=utf-8'},
  ]) => http.StreamedResponse(Stream.value(body), status, headers: headers);

  @override
  void close() => _inner.close();
}
