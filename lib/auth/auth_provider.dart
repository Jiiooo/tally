import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../gmail/gmail_client.dart';
import '../sync/errors.dart';
import 'google_sign_in_init.dart';

/// Pola sama dengan Pod Tracker (google_sign_in v7 + signInWithIdToken),
/// tetapi client ID dibaca dari --dart-define. Satu tombol Google: user baru
/// otomatis terdaftar (Supabase membuat akun saat pertama kali login).
class AuthProvider extends ChangeNotifier {
  AuthProvider() {
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((_) => notifyListeners());
  }

  late final dynamic _sub;
  SupabaseClient get _supabase => Supabase.instance.client;
  bool _isLoading = false;

  bool get isLoading => _isLoading;
  Session? get session => _supabase.auth.currentSession;
  User? get user => _supabase.auth.currentUser;
  bool get isSignedIn => session != null;

  void _setLoading(bool v) {
    _isLoading = v;
    notifyListeners();
  }

  /// Mengembalikan null bila sukses, 'SILENT_CANCEL' bila dibatalkan user,
  /// atau pesan error.
  Future<String?> signInWithGoogle() async {
    _setLoading(true);
    try {
      final gsi = GoogleSignIn.instance;
      await ensureGoogleSignInInitialized();
      final googleUser = await gsi.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null) throw 'ID Token tidak ditemukan!';
      await _supabase.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      );
      return null;
    } catch (e) {
      final s = e.toString();
      if (s.contains('canceled') || s.contains('Cancelled by user')) {
        return 'SILENT_CANCEL';
      }
      return describeError(e);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> signOut() async {
    _setLoading(true);
    // Tiap langkah berdiri sendiri: akses Gmail tetap dibuang walau offline.
    Future<void> step(Future<void> Function() action) async {
      try {
        await action();
      } catch (e) {
        debugPrint('Error sign out: ${e.runtimeType}');
      }
    }

    try {
      await step(_supabase.auth.signOut);
      await step(() async {
        await ensureGoogleSignInInitialized();
        await GoogleSignIn.instance.signOut();
      });
    } finally {
      GmailClient.forgetAccount();
      _setLoading(false);
    }
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
