import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart'
    show
        AuthorizationRequestDetails,
        ClientAuthorizationTokensForScopesParameters,
        GoogleSignInPlatform;
import 'package:googleapis/gmail/v1.dart';
import 'package:googleapis_auth/googleapis_auth.dart' show AuthClient;

import '../auth/google_sign_in_init.dart';
import '../parsers/bank_parser.dart';
import 'mime_text.dart';

const gmailReadonlyScope = 'https://www.googleapis.com/auth/gmail.readonly';

/// Akses Gmail hanya-baca. Access token hanya hidup di memori perangkat:
/// jangan dikirim/disimpan ke Supabase dan jangan di-log.
class GmailClient {
  GmailClient._(this._http, this._accessToken) : _api = GmailApi(_http);

  final AuthClient _http;
  final String _accessToken;
  final GmailApi _api;

  /// Akun yang dipilih lewat [switchAccount]; null = biarkan platform memilih.
  static GoogleSignInAccount? _account;

  static GoogleSignInAuthorizationClient get _authorization =>
      _account?.authorizationClient ?? GoogleSignIn.instance.authorizationClient;

  /// Minta scope Gmail (terpisah dari login). Dengan [interactive] false tidak
  /// pernah memunculkan dialog: mengembalikan null bila izin belum ada.
  static Future<GmailClient?> connect({bool interactive = true}) async {
    await ensureGoogleSignInInitialized();
    const scopes = [gmailReadonlyScope];
    final auth = _authorization;
    var authz = await auth.authorizationForScopes(scopes);
    if (authz == null && interactive) authz = await auth.authorizeScopes(scopes);
    if (authz == null) return null;
    return GmailClient._(authz.authClient(scopes: scopes), authz.accessToken);
  }

  /// Untuk sync latar: tanpa Activity dan tanpa dialog. [email] disebut agar di
  /// HP dengan beberapa akun Google yang diminta tepat akun Tally. null = izin
  /// belum ada.
  static Future<GmailClient?> connectInBackground(String email) async {
    await ensureGoogleSignInInitialized();
    const scopes = [gmailReadonlyScope];
    final tokens = await GoogleSignInPlatform.instance.clientAuthorizationTokensForScopes(
      ClientAuthorizationTokensForScopesParameters(
        request: AuthorizationRequestDetails(
          scopes: scopes,
          userId: null,
          email: email,
          promptIfUnauthorized: false,
        ),
      ),
    );
    if (tokens == null) return null;
    final authz = GoogleSignInClientAuthorization(accessToken: tokens.accessToken);
    return GmailClient._(authz.authClient(scopes: scopes), tokens.accessToken);
  }

  /// Cabut izin akun sekarang, lalu minta user memilih akun lain.
  static Future<void> switchAccount() async {
    await ensureGoogleSignInInitialized();
    await GoogleSignIn.instance.disconnect();
    _account = null;
    final account = await GoogleSignIn.instance.authenticate();
    await account.authorizationClient.authorizeScopes([gmailReadonlyScope]);
    _account = account;
  }

  /// Panggil saat logout aplikasi.
  static void forgetAccount() => _account = null;

  /// Alamat akun Gmail yang sedang diotorisasi.
  Future<String> emailAddress() async {
    final profile = await withBackoff(() => _api.users.getProfile('me'));
    return profile.emailAddress ?? '';
  }

  static String bankQuery(List<String> senders, DateTime after) =>
      'from:(${senders.join(' OR ')}) after:${after.millisecondsSinceEpoch ~/ 1000}';

  /// Semua ID pesan yang cocok, terbaru dulu.
  Future<List<String>> searchIds(String query) async {
    final ids = <String>[];
    String? page;
    do {
      // Spam ikut dicari, trash tidak.
      final res = await withBackoff(() => _api.users.messages.list('me',
          q: '$query -in:trash',
          includeSpamTrash: true,
          maxResults: 500,
          pageToken: page));
      ids.addAll([for (final m in res.messages ?? const <Message>[]) m.id!]);
      page = res.nextPageToken;
    } while (page != null);
    return ids;
  }

  Future<EmailMessage> fetch(String id) async {
    final msg = await withBackoff(() => _api.users.messages.get('me', id, format: 'full'));
    await inlineAttachmentBodies(msg.payload, (attachmentId) async {
      final part = await withBackoff(
          () => _api.users.messages.attachments.get('me', id, attachmentId));
      return part.data;
    });
    String header(String name) =>
        msg.payload?.headers
            ?.where((h) => h.name?.toLowerCase() == name)
            .firstOrNull
            ?.value ??
        '';
    final ms = int.tryParse(msg.internalDate ?? '');
    return EmailMessage(
      id: id,
      sender: header('from'),
      subject: header('subject'),
      body: extractPlainText(msg.payload),
      // Yang pertama = tambahan Gmail; header di bawahnya bisa dipalsukan.
      authResults: header('authentication-results'),
      to: [
        for (final h in msg.payload?.headers ?? const <MessagePartHeader>[])
          if (h.name?.toLowerCase() == 'to') h.value ?? ''
      ],
      receivedAt: ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
    );
  }

  /// Panggil bila API menolak token (401), agar percobaan berikutnya meminta
  /// token baru.
  Future<void> invalidateToken() => _authorization
      .clearAuthorizationToken(accessToken: _accessToken);

  void close() => _http.close();
}

/// Kuota Gmail dihitung per menit per user. Bila habis (429, atau 403 kuota),
/// tunggu lalu ulangi; total tunggu cukup untuk melewati satu jendela menit.
Future<T> withBackoff<T>(
  Future<T> Function() request, {
  Future<void> Function(Duration) wait = Future<void>.delayed,
}) async {
  for (var seconds = 5;; seconds *= 2) {
    try {
      return await request();
    } on DetailedApiRequestError catch (e) {
      final message = (e.message ?? '').toLowerCase();
      final limited = e.status == 429 ||
          (e.status == 403 && (message.contains('quota') || message.contains('rate limit')));
      if (!limited || seconds > 40) rethrow;
      await wait(Duration(seconds: seconds));
    }
  }
}
