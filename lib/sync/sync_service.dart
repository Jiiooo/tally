import 'package:flutter/foundation.dart';
import 'package:googleapis/gmail/v1.dart' show DetailedApiRequestError;

import '../data/transaction_repository.dart';
import '../gmail/gmail_client.dart';
import '../parsers/bank_parser.dart';
import '../parsers/parser_registry.dart';
import 'category_rule.dart';
import 'errors.dart';
import 'internal_rule.dart';
import 'searched_senders.dart';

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
    this.searched = const SearchedSenders(),
    DateTime Function()? now,
  })  : _connect = connect ?? GmailClient.connect,
        _now = now ?? DateTime.now;

  final TransactionRepository repository;
  final ParserRegistry registry;
  final SearchedSenders searched;
  final GmailConnector _connect;
  final DateTime Function() _now;

  static const _overlap = Duration(days: 2);
  static const firstWindow = Duration(days: 90);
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
        return result(error: accountUnverifiedMessage);
      }
      if (mine != theirs) return result(mismatch: gmail);

      final last = await repository.lastSyncedAt();
      // Pengirim yang belum pernah dicari (bank baru) diambil sejauh sinkron
      // pertama; sisanya sejak sinkron terakhir.
      final done = await searched.read(repository.userId, syncedBefore: last != null);
      final known = [for (final s in registry.senders) if (done.contains(s)) s];
      final unseen = [for (final s in registry.senders) if (!done.contains(s)) s];
      final since = startedAt.subtract(firstWindow);
      final here = await searched.readTime(repository.userId);
      // Bank baru: dari waktu yang lebih lama antara HP ini dan server, agar
      // email di sela sinkron HP berversi lama tidak hilang. Dalam kasus langka
      // itu email "Perlu dicek" yang sudah dihapus bisa muncul lagi; lebih baik
      // daripada email hilang. Transaksi tidak ganda (ID pesan Gmail).
      final own = last != null && here != null && here.isBefore(last) ? here : last;
      DateTime from(String sender) =>
          (legacySenders.contains(sender) ? last! : own!).subtract(_overlap);
      final searches = [
        if (last == null)
          (registry.senders, since)
        else ...[
          for (final after in {for (final s in known) from(s)})
            ([for (final s in known) if (from(s) == after) s], after),
          if (unseen.isNotEmpty) (unseen, since),
        ],
      ];
      final context = _Context(
        account: gmail,
        rules: await repository.merchantRules(),
        categoryIds: await repository.categoryIds(),
        ownNames: [ownerName],
      );
      final ids = <String>{
        for (final (senders, after) in searches)
          ...await client.searchIds(GmailClient.bankQuery(senders, after)),
      }.toList();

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
      if (messageError == null) {
        await repository.saveLastSyncedAt(startedAt);
        await searched.save(repository.userId, {...done, ...registry.senders}, startedAt);
      }
      await recomputeInternal(repository, ownerName);
      await recategorize(repository);
      if (messageError != null) {
        return result(
            error: '$partlySavedMessage ${describeError(messageError!)}');
      }
      return result();
    } catch (e) {
      if (isAuthError(e)) {
        try {
          await client?.invalidateToken();
        } catch (_) {
          // Token tetap akan ditolak dan diminta ulang pada run berikutnya.
        }
        // Gagal saat user diminta memberi izin: beri tahu sebabnya.
        return result(
            needsAuth: true,
            error: interactive && client == null ? describeGmailAuthError(e) : null);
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
      parsed = registry.parse(email, account: context.account);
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
      case Parsed(:final transaction):
        var t = transaction;
        // Dompet orang lain: nama ikut di merchant, jadi `applyTopUps` tidak
        // mengurangi top-up itu dengan belanja dompet sendiri.
        final wallet = t.walletRecipient;
        if (wallet != null && !isOwnWalletName(wallet, context.ownNames)) {
          t = t.withMerchant('${t.merchant} $wallet');
        }
        final internal = isInternalTransfer(t.type, t.merchant, context.ownNames);
        final added = await repository.insertTransaction(
          t,
          gmailMessageId: id,
          categoryId: categoryFor(t.type, t.merchant,
              isInternal: internal, rules: context.rules, categoryIds: context.categoryIds),
          isInternal: internal,
        );
        return added ? _Outcome.inserted : _Outcome.duplicate;
    }
  }
}

class _Context {
  const _Context({required this.account, required this.rules, required this.categoryIds, required this.ownNames});

  final String account;
  final List<MerchantRule> rules;
  final Map<String, String> categoryIds;
  final List<String?> ownNames;
}
