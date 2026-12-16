import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/gmail/v1.dart' show DetailedApiRequestError;
import 'package:googleapis_auth/googleapis_auth.dart' show AccessDeniedException;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../data/transaction_repository.dart';
import '../gmail/gmail_client.dart';
import '../parsers/bank_parser.dart';
import '../parsers/parser_registry.dart';
import 'internal_rule.dart';

typedef GmailConnector = Future<GmailClient?> Function({bool interactive});

class SyncResult {
  const SyncResult({
    this.inserted = 0,
    this.ignored = 0,
    this.failed = 0,
    this.needsAuth = false,
    this.accountMismatch,
    this.error,
  });

  final int inserted;
  final int ignored;
  final int failed;
  final bool needsAuth;

  /// Alamat Gmail yang terhubung bila berbeda dari akun aplikasi.
  final String? accountMismatch;
  final String? error;
}

enum _Outcome { inserted, duplicate, ignored, failed }

class SyncService {
  SyncService({
    required this.repository,
    GmailConnector? connect,
    this.registry = const ParserRegistry(),
    DateTime Function()? now,
  })  : _connect = connect ?? GmailClient.connect,
        _now = now ?? DateTime.now;

  final TransactionRepository repository;
  final ParserRegistry registry;
  final GmailConnector _connect;
  final DateTime Function() _now;

  static const _overlap = Duration(days: 2);
  static const _firstWindow = Duration(days: 90);
  static const _batch = 4;

  Future<SyncResult>? _running;

  /// Satu run sekaligus: panggilan selagi berjalan menerima hasil run itu.
  /// [interactive] false (sync otomatis) tidak pernah memunculkan dialog Google.
  Future<SyncResult> run({
    required String userEmail,
    String? ownerName,
    bool interactive = false,
  }) =>
      _running ??= _run(userEmail, ownerName, interactive)
          .whenComplete(() => _running = null);

  Future<SyncResult> _run(String userEmail, String? ownerName, bool interactive) async {
    final startedAt = _now().toUtc();
    var inserted = 0, ignored = 0, failed = 0;
    Object? messageError;
    SyncResult result({bool needsAuth = false, String? mismatch, String? error}) => SyncResult(
        inserted: inserted,
        ignored: ignored,
        failed: failed,
        needsAuth: needsAuth,
        accountMismatch: mismatch,
        error: error);

    GmailClient? client;
    try {
      client = await _connect(interactive: interactive);
      if (client == null) return result(needsAuth: true);

      final gmail = await client.emailAddress();
      if (gmail.toLowerCase() != userEmail.toLowerCase()) {
        return result(mismatch: gmail);
      }

      final last = await repository.lastSyncedAt();
      final after = last == null ? startedAt.subtract(_firstWindow) : last.subtract(_overlap);
      final context = _Context(
        // Aturan terpanjang (paling spesifik) menang.
        rules: (await repository.merchantRules())
          ..sort((a, b) => b.pattern.length.compareTo(a.pattern.length)),
        fallbackCategory: await repository.categoryId('Lainnya'),
        ownNames: [ownerName, ...await repository.aliases()],
      );
      final ids = await client.searchIds(GmailClient.bankQuery(registry.senders, after));

      final reader = client;
      for (var i = 0; i < ids.length; i += _batch) {
        // Tunggu seluruh batch walau satu gagal fatal, agar tidak ada tulisan
        // yang masih berjalan setelah run selesai.
        await Future.wait(ids.skip(i).take(_batch).map((id) async {
          try {
            switch (await _process(reader, id, context)) {
              case _Outcome.inserted:
                inserted++;
              case _Outcome.ignored:
                ignored++;
              case _Outcome.failed:
                failed++;
              case _Outcome.duplicate:
                break;
            }
          } catch (e) {
            if (_isAuthError(e)) rethrow;
            // Sudah dihapus sejak pencarian: tidak perlu dicoba lagi.
            if (e is DetailedApiRequestError && e.status == 404) return;
            failed++;
            messageError ??= e;
          }
        }));
      }

      // Checkpoint tidak maju bila ada email yang belum tersimpan.
      if (messageError != null) {
        return result(
            error: 'Sebagian email belum tersimpan dan akan dicoba lagi. '
                '${_describe(messageError!)}');
      }
      await repository.saveLastSyncedAt(startedAt);
      return result();
    } catch (e) {
      if (_isAuthError(e)) {
        try {
          await client?.invalidateToken();
        } catch (_) {
          // Token tetap akan ditolak dan diminta ulang pada run berikutnya.
        }
        return result(needsAuth: true);
      }
      return result(error: _describe(e));
    } finally {
      client?.close();
    }
  }

  Future<_Outcome> _process(GmailClient client, String id, _Context context) async {
    final email = await client.fetch(id);
    ParserResult parsed;
    try {
      parsed = registry.parse(email);
    } catch (e) {
      parsed = ParseFailed('${e.runtimeType}');
    }
    switch (parsed) {
      case Ignored():
        return _Outcome.ignored;
      case ParseFailed():
        await repository.insertParseFailure(
          gmailMessageId: id,
          sender: email.senderAddress,
          subject: email.subject,
          receivedAt: email.receivedAt,
        );
        return _Outcome.failed;
      case Parsed(transaction: final t):
        final merchant = t.merchant?.toLowerCase() ?? '';
        final rule = context.rules
            .where((r) => r.pattern.isNotEmpty && merchant.contains(r.pattern.toLowerCase()))
            .firstOrNull;
        final added = await repository.insertTransaction(
          t,
          gmailMessageId: id,
          categoryId: rule?.categoryId ?? context.fallbackCategory,
          isInternal: isInternalTransfer(t.type, t.merchant, context.ownNames),
        );
        return added ? _Outcome.inserted : _Outcome.duplicate;
    }
  }

  static bool _isAuthError(Object e) =>
      e is AccessDeniedException ||
      e is GoogleSignInException ||
      (e is DetailedApiRequestError && e.status == 401);

  static String _describe(Object e) => switch (e) {
        PostgrestException(:final message) => 'Server menolak data: $message',
        DetailedApiRequestError(:final status, :final message) => 'Gmail error $status: $message',
        _ => 'Gagal terhubung: $e',
      };
}

class _Context {
  const _Context({required this.rules, required this.fallbackCategory, required this.ownNames});

  final List<MerchantRule> rules;
  final String? fallbackCategory;
  final List<String?> ownNames;
}
