import 'dart:async';
import 'dart:io';

import 'package:expense_tracker/auth/session_guard.dart';
import 'package:expense_tracker/auth/session_store.dart';
import 'package:expense_tracker/background/isolate_lock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/auth_server.dart';

const _key = 'sb-uji-auth-token';
const _url = 'https://uji.example.com';

void main() {
  const store = SessionStore(_key);
  late AuthServer server;
  var lockNumber = 0;
  late IsolateLock lock;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = AuthServer();
    lock = IsolateLock('uji.sesi.${lockNumber++}');
  });

  SessionGuard guard({Duration wait = const Duration(seconds: 5)}) =>
      SessionGuard(store, inner: server.client, lock: lock, wait: wait);

  /// GoTrueClient asli seperti di aplikasi, memegang sesi [json] di memori.
  Future<({GoTrueClient auth, List<AuthChangeEvent> events})> app(
    String json, {
    http.Client? client,
  }) async {
    final auth = GoTrueClient(
      url: '$_url/auth/v1',
      httpClient: client ?? guard(),
      autoRefreshToken: false,
      flowType: AuthFlowType.implicit,
    );
    final events = <AuthChangeEvent>[];
    auth.onAuthStateChange.listen((s) => events.add(s.event), onError: (_) {});
    await auth.setInitialSession(json);
    return (auth: auth, events: events);
  }

  /// Worker latar: refresh lewat guard sendiri dengan token yang tersimpan.
  Future<http.Response> background() async {
    final token = (await store.session())!.refreshToken;
    return guard().post(
      Uri.parse('$_url/auth/v1/token?grant_type=refresh_token'),
      body: '{"refresh_token":"$token"}',
    );
  }

  Future<String?> storedToken() async => (await store.session())?.refreshToken;

  test('TANPA guard: dua rotasi di latar lalu refresh aplikasi = keluar (bahayanya)', () async {
    final start = server.sessionJson(0, life: const Duration(seconds: -60));
    await store.write(start);
    final a = await app(start, client: server.client);
    await background();
    await background();
    await expectLater(a.auth.refreshSession(), throwsA(isA<AuthException>()));
    expect(a.auth.currentSession, isNull);
    expect(server.revoked, isTrue);
  });

  test('dengan guard: aplikasi memakai sesi tersimpan, tanpa refresh ke server', () async {
    await store.write(server.sessionJson(0));
    final a = await app(server.sessionJson(0));
    await background();
    await background();
    expect(server.calls, 2);
    await a.auth.refreshSession();
    expect(server.calls, 2);
    expect(a.auth.currentSession!.refreshToken, 'r2');
    expect(server.revoked, isFalse);
    expect(a.events, isNot(contains(AuthChangeEvent.signedOut)));
  });

  test('sesi tersimpan kedaluwarsa: diteruskan dengan token tersimpan lalu disimpan', () async {
    await store.write(server.sessionJson(0));
    final a = await app(server.sessionJson(0));
    server.chain.addAll(['r1', 'r2']);
    await store.write(server.sessionJson(2, life: const Duration(seconds: -60)));
    await a.auth.refreshSession();
    expect(a.auth.currentSession!.refreshToken, 'r3');
    expect(await storedToken(), 'r3');
    expect(server.revoked, isFalse);
  });

  test('aplikasi dan latar bersamaan: server hanya diminta sekali', () async {
    await store.write(server.sessionJson(0));
    final a = await app(server.sessionJson(0));
    server.gate = Completer<void>();
    final both = Future.wait([background(), a.auth.refreshSession()]);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    server.gate!.complete();
    await both;
    expect(server.calls, 1);
    expect(a.auth.currentSession!.refreshToken, 'r1');
    expect(await storedToken(), 'r1');
    expect(server.revoked, isFalse);
  });

  test('kunci tidak didapat: dianggap gangguan jaringan, sesi tetap ada', () async {
    await store.write(server.sessionJson(0));
    final a = await app(server.sessionJson(0), client: guard(wait: Duration.zero));
    final release = await lock.acquire();
    await expectLater(a.auth.refreshSession(), throwsA(isA<AuthRetryableFetchException>()));
    release!();
    expect(a.auth.currentSession, isNotNull);
    expect(server.calls, 0);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('jaringan putus: sesi tersimpan tidak berubah, kunci dilepas', () async {
    await store.write(server.sessionJson(0));
    server.error = const SocketException('putus');
    await expectLater(background(), throwsA(isA<SocketException>()));
    expect(await storedToken(), 'r0');
    expect(await lock.isHeld(), isFalse);
  });

  test('ditolak server: guard tidak menghapus sesi', () async {
    await store.write(server.sessionJson(0));
    server.status = 400;
    expect((await background()).statusCode, 400);
    expect(await storedToken(), 'r0');
  });

  test('keluar selagi refresh berjalan: sesi tidak hidup lagi', () async {
    await store.write(server.sessionJson(0));
    server.gate = Completer<void>();
    final running = background();
    await server.received.future;
    await store.remove();
    server.gate!.complete();
    await running;
    expect(await store.read(), isNull);
  });

  test('akun berganti selagi refresh berjalan: akun baru tidak tertimpa', () async {
    await store.write(server.sessionJson(0));
    server.gate = Completer<void>();
    final running = background();
    await server.received.future;
    final other = AuthServer(userId: 'u2').sessionJson(9);
    await store.write(other);
    server.gate!.complete();
    await running;
    expect((await store.session())!.user.id, 'u2');
  });

  test('permintaan selain refresh lewat apa adanya tanpa kunci', () async {
    final release = await lock.acquire();
    final response = await guard(wait: Duration.zero).get(Uri.parse('$_url/rest/v1/transactions'));
    expect(response.statusCode, 200);
    release!();
  });

  group('penyimpanan', () {
    const storage = GuardedSessionStorage(store);

    test('kunci sama dengan bawaan supabase_flutter', () {
      expect(supabaseSessionKey('https://abcd.supabase.co'), 'sb-abcd-auth-token');
    });

    test('sesi lebih lama tidak menimpa yang lebih baru', () async {
      await storage.persistSession(server.sessionJson(2));
      await storage.persistSession(server.sessionJson(1));
      expect(await storedToken(), 'r2');
      await storage.persistSession(server.sessionJson(3));
      expect(await storedToken(), 'r3');
    });

    test('akun lain selalu menggantikan; hapus menghapus', () async {
      await storage.persistSession(server.sessionJson(5));
      await storage.persistSession(server.sessionJson(0, user: 'u2'));
      expect((await store.session())!.user.id, 'u2');
      await storage.removePersistedSession();
      expect(await storage.hasAccessToken(), isFalse);
    });
  });
}
