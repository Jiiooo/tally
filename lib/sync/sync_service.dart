import 'package:flutter/foundation.dart';
import 'package:googleapis/gmail/v1.dart' show DetailedApiRequestError;

import '../data/transaction_repository.dart';
import '../gmail/gmail_client.dart';
import '../parsers/bank_parser.dart';
import '../parsers/parser_registry.dart';
import 'errors.dart';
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

/// Huruf kecil, `googlemail.com` disamakan dengan `gmail.com`.
String normalizeEmail(String email) =>
    email.trim().toLowerCase().replaceFirst(RegExp(r'@googlemail\.com$'), '@gmail.com');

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
      final mine = normalizeEmail(userEmail), theirs = normalizeEmail(gmail);
      if (mine.isEmpty || theirs.isEmpty) {
        return result(error: 'Akun tidak bisa diverifikasi. Keluar, lalu masuk lagi.');
      }
      if (mine != theirs) return result(mismatch: gmail);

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
            if (isAuthError(e)) rethrow;
            // Sudah dihapus sejak pencarian: tidak perlu dicoba lagi.
            if (e is DetailedApiRequestError && e.status == 404) return;
            failed++;
            messageError ??= e;
          }
        }));
      }

      // Checkpoint tidak maju bila ada email yang harus dicoba lagi.
      if (messageError == null) await repository.saveLastSyncedAt(startedAt);
      await recomputeInternal(repository, ownerName);
      if (messageError != null) {
        return result(
            error: 'Sebagian email belum tersimpan dan akan dicoba lagi. '
                '${describeError(messageError!)}');
      }
      return result();
    } catch (e) {
      if (isAuthError(e)) {
        try {
          await client?.invalidateToken();
        } catch (_) {
          // Token tetap akan ditolak dan diminta ulang pada run berikutnya.
        }
        return result(needsAuth: true);
      }
      return result(error: describeError(e));
    } finally {
      client?.close();
    }
  }

  /// Error permanen pada satu email dicatat ke parse_failures (hanya metadata)
  /// agar tidak menahan checkpoint selamanya; error sementara dilempar.
  Future<_Outcome> _process(GmailClient client, String id, _Context context) async {
    EmailMessage? email;
    try {
      email = await client.fetch(id);
      return await _store(email, id, context);
    } catch (e) {
      if (e is DetailedApiRequestError && e.status == 404) rethrow;
      if (!isPermanentMessageError(e)) rethrow;
      debugPrint('email gagal permanen: ${e.runtimeType}');
      await repository.insertParseFailure(
        gmailMessageId: id,
        sender: email?.senderAddress ?? '',
        subject: email?.subject ?? '(tidak bisa dibaca)',
        receivedAt: email?.receivedAt,
      );
      return _Outcome.failed;
    }
  }

  Future<_Outcome> _store(EmailMessage email, String id, _Context context) async {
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
}

class _Context {
  const _Context({required this.rules, required this.fallbackCategory, required this.ownNames});

  final List<MerchantRule> rules;
  final String? fallbackCategory;
  final List<String?> ownNames;
}
