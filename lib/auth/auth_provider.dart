import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../background/background_controller.dart';
import '../background/isolate_lock.dart';
import '../core/env.dart';
import '../gmail/gmail_client.dart';
import '../sync/errors.dart';
import 'account_deletion.dart';
import 'google_sign_in_init.dart';
import 'registration.dart';
import 'session_store.dart';
import '../core/language.dart';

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

  /// Kabar untuk layar login (misalnya akun sudah dihapus).
  String? get notice => _notice;
  String? _notice;
  bool _deleting = false;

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
    _notice = null;
    _setLoading(true);
    try {
      final gsi = GoogleSignIn.instance;
      await ensureGoogleSignInInitialized();
      final googleUser = await gsi.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null) throw tr('ID Token tidak ditemukan!', 'No ID token.');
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

  /// null bila akun terhapus; selain itu pesan, dan pengguna tetap masuk.
  Future<String?> deleteAccount() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return tr('Sesi habis. Masuk lagi, lalu coba hapus akun.', 'Your session ended. Sign in again, then try deleting the account.');
    if (_deleting) return deleteBusyMessage;
    _deleting = true;
    try {
      return await runAccountDeletion(
        userId: userId,
        remove: () => _supabase.rpc<void>('delete_account'),
        exists: _accountExists,
        cleanUp: () => _removeDeletedAccount(userId, accountDeletedMessage),
      );
    } finally {
      _deleting = false;
    }
  }

  /// Akun bisa dihapus dari HP lain: HP ini ikut keluar, bukan menampilkan data
  /// kosong sampai token habis. Gagal memeriksa tidak mengubah apa pun.
  /// `true` bila akun ternyata sudah hilang dan HP ini dikeluarkan.
  Future<bool> checkAccount() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null || _checking || _deleting) return false;
    if (await _accountExists() != false) return false;
    if (_supabase.auth.currentUser?.id != userId) return false;
    await _removeDeletedAccount(userId, accountGoneMessage);
    return true;
  }

  Future<bool?> _accountExists() => accountExists(_supabase.auth.getUser);

  Future<void> _removeDeletedAccount(String userId, String notice) async {
    _notice = notice;
    await _leave(revoke: true);
    try {
      await forgetAccountPreferences(userId);
    } catch (e) {
      debugPrint('catatan akun belum terbuang: ${e.runtimeType}');
    }
    notifyListeners();
  }

  /// [revoke] juga mencabut izin Google (akun dihapus).
  Future<void> _leave({bool revoke = false}) async {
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
      if (revoke) {
        try {
          await GoogleSignIn.instance.disconnect();
          return;
        } catch (e) {
          debugPrint('izin Google belum dicabut: ${e.runtimeType}');
        }
      }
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
