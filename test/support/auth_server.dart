import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Meniru rotasi refresh token Supabase. Semua data fiktif.
///  * token aktif: dirotasi;
///  * induk dari token aktif: dijawab token aktif;
///  * yang lebih tua: seluruh sesi dicabut.
class AuthServer {
  AuthServer({this.userId = 'u1'}) : chain = ['r0'];

  final String userId;
  final List<String> chain;

  /// Dasar iat: satu nilai, agar urutan sesi tidak bergantung pada detik berjalan.
  final _born = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  bool revoked = false;

  /// Jumlah permintaan refresh yang sampai ke server.
  int calls = 0;
  int? status;
  Object? error;

  /// Menahan jawaban server.
  Completer<void>? gate;

  /// Selesai saat permintaan refresh pertama sampai.
  final received = Completer<void>();

  late final client = MockClient((request) async {
    if (!request.url.path.endsWith('/token')) return http.Response('[]', 200);
    calls++;
    if (!received.isCompleted) received.complete();
    await gate?.future;
    if (error != null) throw error!;
    if (status != null) return http.Response('{"message":"gagal"}', status!);
    final token = (jsonDecode(request.body) as Map)['refresh_token'] as String;
    final at = chain.indexOf(token);
    if (!revoked && at == chain.length - 1) {
      chain.add('r${chain.length}');
    } else if (revoked || at != chain.length - 2) {
      revoked = true;
      return http.Response(
        jsonEncode({
          'code': 'refresh_token_already_used',
          'error_code': 'refresh_token_already_used',
          'msg': 'Invalid Refresh Token: Already Used',
        }),
        400,
      );
    }
    return http.Response(sessionJson(chain.length - 1), 200);
  });

  /// Sesi ke-[n]; [life] negatif = sudah kedaluwarsa.
  String sessionJson(int n, {Duration life = const Duration(hours: 1), String? user}) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    String part(Map<String, Object> m) => base64Url.encode(utf8.encode(jsonEncode(m)));
    final expiresAt = now + life.inSeconds;
    final jwt = [
      part({'alg': 'HS256', 'typ': 'JWT'}),
      // iat naik bersama n agar urutan sesi jelas.
      part({'sub': user ?? userId, 'iat': _born - 1000 + n, 'exp': expiresAt}),
      'tanda',
    ].join('.');
    return jsonEncode({
      'access_token': jwt,
      'token_type': 'bearer',
      'expires_in': life.inSeconds,
      'expires_at': expiresAt,
      'refresh_token': 'r$n',
      'user': {
        'id': user ?? userId,
        'aud': 'authenticated',
        'email': 'saya@example.com',
        'app_metadata': <String, Object>{},
        'user_metadata': {'full_name': 'Saya Fiktif'},
        'created_at': '2026-01-01T00:00:00Z',
      },
    });
  }
}
