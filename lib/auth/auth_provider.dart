import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../background/background_controller.dart';
import '../background/isolate_lock.dart';
import '../core/env.dart';
import '../gmail/gmail_client.dart';
import '../sync/errors.dart';
import 'google_sign_in_init.dart';
import 'registration.dart';
import 'session_store.dart';

/// Pola Pod Tracker (google_sign_in v7 + signInWithIdToken, Masuk dan Daftar
/// terpisah), tetapi client ID dibaca dari --dart-define. Penanda terdaftar:
/// metadata `registration_complete` (lihat registration.dart).
class AuthProvider extends ChangeNotifier {
  AuthProvider() {
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((change) {
      // Juga bila Supabase sendiri yang mengeluarkan (sesi dicabut dari server).
      if (change.event == AuthChangeEvent.signedOut) stopBackgroundWork();
      notifyListeners();
    });
  }

  late final dynamic _sub;
  SupabaseClient get _supabase => Supabase.instance.client;
  bool _isLoading = false;
  /// true selagi status pendaftaran diperiksa: sesi sudah ada, tetapi layar
  /// aplikasi belum boleh tampil.
  bool _checking = false;

  bool get isLoading => _isLoading;
  Session? get session => _supabase.auth.currentSession;
  User? get user => _checking ? null : _supabase.auth.currentUser;
  bool get isSignedIn => session != null;

  void _setLoading(bool v) {
    _isLoading = v;
    notifyListeners();
  }

  /// Mengembalikan null bila sukses, 'SILENT_CANCEL' bila dibatalkan user,
  /// atau pesan untuk ditampilkan.
  Future<String?> signInWithGoogle() => _authenticate(register: false);

  Future<String?> registerWithGoogle() => _authenticate(register: true);

  Future<String?> _authenticate({required bool register}) async {
    _checking = true;
    _setLoading(true);
    try {
      final gsi = GoogleSignIn.instance;
      await ensureGoogleSignInInitialized();
      final googleUser = await gsi.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null) throw 'ID Token tidak ditemukan!';
      final res = await _supabase.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      );
      final account = res.user!;
      final flagged = account.userMetadata?[registrationKey] == true;
      final registered = await isRegistered(
        metadata: account.userMetadata,
        createdAt: DateTime.parse(account.createdAt),
        hasData: () => _hasData(account.id),
      );
      // Akun lama yang belum bertanda ditandai sekarang.
      if (registered && !flagged) await _markRegistered();
      if (register == registered) {
        await _leave();
        return register ? alreadyRegisteredMessage : notRegisteredMessage;
      }
      if (register) await _markRegistered();
      return null;
    } catch (e) {
      // Gagal di tengah: jangan tinggalkan sesi yang belum diperiksa.
      if (session != null) await _leave();
      final s = e.toString();
      if (s.contains('canceled') || s.contains('Cancelled by user')) {
        return 'SILENT_CANCEL';
      }
      return describeError(e);
    } finally {
      _checking = false;
      _setLoading(false);
    }
  }

  Future<bool> _hasData(String userId) async {
    for (final table in const ['categories', 'sync_state']) {
      final rows = await _supabase.from(table).select('user_id').eq('user_id', userId).limit(1);
      if (rows.isNotEmpty) return true;
    }
    return false;
  }

  Future<void> _markRegistered() =>
      _supabase.auth.updateUser(UserAttributes(data: {registrationKey: true}));

  Future<void> signOut() async {
    _setLoading(true);
    try {
      await _leave();
    } finally {
      _setLoading(false);
    }
  }

  Future<void> _leave() async {
    // Tiap langkah berdiri sendiri: akses Gmail tetap dibuang walau offline.
    Future<void> step(Future<void> Function() action) async {
      try {
        await action();
      } catch (e) {
        debugPrint('Error sign out: ${e.runtimeType}');
      }
    }

    await step(stopBackgroundWork);
    // Menunggu refresh latar yang sedang berjalan, agar tidak menulis sesi lagi.
    final release = await IsolateLock.session.acquire(wait: const Duration(seconds: 25));
    try {
      await step(_supabase.auth.signOut);
      await step(SessionStore(supabaseSessionKey(Env.supabaseUrl)).remove);
    } finally {
      release?.call();
    }
    await step(() async {
      await ensureGoogleSignInInitialized();
      await GoogleSignIn.instance.signOut();
    });
    GmailClient.forgetAccount();
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
