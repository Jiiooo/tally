import 'dart:convert';

import 'package:expense_tracker/auth/account_deletion.dart';
import 'package:expense_tracker/auth/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/auth_server.dart';

/// AuthProvider asli dengan server dan Google palsu.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Google google;
  final requests = <String>[];
  var rpcStatus = 204;
  var gone = false;

  http.Response json(Object body, int status) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://uji.example.com',
      // ignore: deprecated_member_use
      anonKey: 'anon-uji',
      httpClient: MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        final path = request.url.path;
        if (path.endsWith('/rpc/delete_account')) {
          if (rpcStatus == 204) return http.Response('', 204, request: request);
          return http.Response(
            '{"message":"gagal","code":"XX000"}',
            rpcStatus,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (path.endsWith('/auth/v1/user')) {
          return gone
              ? json({'code': 403, 'error_code': 'user_not_found', 'msg': 'tidak ada'}, 403)
              : json((jsonDecode(AuthServer().sessionJson(1)) as Map)['user'] as Object, 200);
        }
        return http.Response('', 204, request: request);
      }),
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
    );
    google = _Google();
    GoogleSignInPlatform.instance = google;
  });

  setUp(() async {
    requests.clear();
    rpcStatus = 204;
    gone = false;
    google.calls.clear();
    google.disconnectError = null;
    SharedPreferences.setMockInitialValues({'bg_offer_done_u1': true});
    await Supabase.instance.client.auth.setInitialSession(AuthServer().sessionJson(1));
  });

  Future<bool> offerKept() async =>
      (await SharedPreferences.getInstance()).containsKey('bg_offer_done_u1');

  test('sukses: RPC, keluar, izin Google dicabut, catatan dibuang, kabar di login', () async {
    final auth = AuthProvider();
    addTearDown(auth.dispose);
    expect(await auth.deleteAccount(), isNull);
    expect(requests, contains('POST /rest/v1/rpc/delete_account'));
    expect((auth.isSignedIn, auth.notice), (false, accountDeletedMessage));
    expect(google.calls, ['disconnect']);
    expect(await offerKept(), isFalse);
  });

  test('cabut izin gagal: tetap keluar dari Google', () async {
    google.disconnectError = StateError('x');
    final auth = AuthProvider();
    addTearDown(auth.dispose);
    expect(await auth.deleteAccount(), isNull);
    expect(google.calls, ['disconnect', 'signOut']);
  });

  test('server gagal: tetap masuk, tidak ada yang dibuang', () async {
    rpcStatus = 500;
    final auth = AuthProvider();
    addTearDown(auth.dispose);
    expect(await auth.deleteAccount(), startsWith('Akun belum terhapus.'));
    expect((auth.isSignedIn, auth.notice), (true, null));
    expect(google.calls, isEmpty);
    expect(await offerKept(), isTrue);
  });

  test('akun dihapus dari HP lain: HP ini keluar dengan pesan jelas', () async {
    final auth = AuthProvider();
    addTearDown(auth.dispose);
    await auth.checkAccount();
    expect(auth.isSignedIn, isTrue);
    gone = true;
    await auth.checkAccount();
    expect((auth.isSignedIn, auth.notice), (false, accountGoneMessage));
    expect(await offerKept(), isFalse);
    // Tidak ada putaran: sesudah keluar tidak diperiksa lagi.
    requests.clear();
    await auth.checkAccount();
    expect(requests, isEmpty);
  });
}

class _Google extends GoogleSignInPlatform {
  final calls = <String>[];
  Object? disconnectError;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Stream<AuthenticationEvent>? get authenticationEvents => null;

  @override
  Future<void> disconnect(DisconnectParams params) async {
    calls.add('disconnect');
    if (disconnectError != null) throw disconnectError!;
  }

  @override
  Future<void> signOut(SignOutParams params) async => calls.add('signOut');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
