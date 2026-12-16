import 'dart:io';

import 'package:expense_tracker/data/totals.dart';
import 'package:expense_tracker/data/transaction_repository.dart';
import 'package:expense_tracker/gmail/gmail_client.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/sync/category_rule.dart';
import 'package:expense_tracker/sync/internal_rule.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/googleapis_auth.dart' show AccessDeniedException;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../parsers/parsers_test.dart' show fixture;

class FakeGmail implements GmailClient {
  FakeGmail(List<String> names, {this.address = 'saya@example.com'})
      : emails = {for (final n in names) n: fixture(n)};

  final Map<String, EmailMessage> emails;
  String address;
  Object? searchError;
  Object fetchError = const SocketException('putus');
  Future<void>? gate;
  final brokenIds = <String>{};
  final queries = <String>[];
  var fetched = 0;
  var invalidated = false;

  @override
  Future<String> emailAddress() async => address;

  @override
  Future<List<String>> searchIds(String query) async {
    queries.add(query);
    await gate;
    if (searchError != null) throw searchError!;
    return emails.keys.toList();
  }

  @override
  Future<EmailMessage> fetch(String id) async {
    fetched++;
    if (brokenIds.contains(id)) throw fetchError;
    return emails[id]!;
  }

  @override
  Future<void> invalidateToken() async => invalidated = true;

  @override
  void close() {}
}

class FakeRepo implements TransactionRepository {
  final transactions = <String, ({ParsedTransaction t, String? category, bool isInternal})>{};
  final failures = <String, String>{};
  final rules = <MerchantRule>[];
  final own = <String>[];
  DateTime? synced;
  final manual = <String>{};
  final manualCategory = <String>{};
  Object? insertError;

  @override
  String get userId => 'u';

  @override
  Future<bool> insertTransaction(ParsedTransaction t,
      {required String gmailMessageId,
      required String? categoryId,
      required bool isInternal}) async {
    if (insertError != null) throw insertError!;
    if (transactions.containsKey(gmailMessageId)) return false;
    transactions[gmailMessageId] = (t: t, category: categoryId, isInternal: isInternal);
    return true;
  }

  @override
  Future<void> insertParseFailure(
      {required String gmailMessageId,
      required String sender,
      required String subject,
      DateTime? receivedAt}) async {
    failures.putIfAbsent(gmailMessageId, () => '$sender|$subject');
  }

  @override
  Future<DateTime?> lastSyncedAt() async => synced;
  @override
  Future<void> saveLastSyncedAt(DateTime at) async => synced = at;
  @override
  Future<List<MerchantRule>> merchantRules() async => [...rules];
  @override
  Future<Map<String, String>> categoryIds() async => {
        for (final n in ['Makan & Minum', 'Belanja', 'Transfer', 'Lainnya']) n: 'cat-$n'
      };
  @override
  Future<List<CategoryRow>> autoCategoryRows(String categoryId) async => [
        for (final e in transactions.entries)
          if (e.value.category == categoryId && !manualCategory.contains(e.key))
            (id: e.key, type: e.value.t.type, merchant: e.value.t.merchant,
                isInternal: e.value.isInternal)
      ];
  @override
  Future<void> setAutoCategory(List<String> ids, String categoryId) async {
    for (final id in ids.where((id) => !manualCategory.contains(id))) {
      final row = transactions[id]!;
      transactions[id] = (t: row.t, category: categoryId, isInternal: row.isInternal);
    }
  }
  @override
  Future<List<String>> aliases() async => [...own];
  @override
  Future<void> addAlias(String alias) async => own.add(alias);
  @override
  Future<void> removeAlias(String alias) async => own.remove(alias);
  @override
  Future<void> setInternal(String transactionId, bool value) async {
    manual.add(transactionId);
    _set(transactionId, value);
  }

  @override
  Future<List<TransferRow>> autoTransferRows() async => [
        for (final e in transactions.entries)
          if (!manual.contains(e.key) && internalTypes.contains(e.value.t.type))
            (id: e.key, type: e.value.t.type, merchant: e.value.t.merchant,
                isInternal: e.value.isInternal)
      ];

  @override
  Future<void> setAutoInternal(List<String> ids, bool value) async {
    for (final id in ids.where((id) => !manual.contains(id))) {
      _set(id, value);
    }
  }

  void _set(String id, bool value) {
    final row = transactions[id]!;
    transactions[id] = (t: row.t, category: row.category, isInternal: value);
  }
}

void main() {
  final now = DateTime.utc(2026, 12, 16, 3);
  late FakeGmail gmail;
  late FakeRepo repo;

  setUp(() {
    gmail = FakeGmail(['livin_qris', 'livin_transfer', 'blu_masuk']);
    repo = FakeRepo();
  });

  SyncService service({GmailConnector? connect}) => SyncService(
      repository: repo,
      connect: connect ?? ({bool interactive = true}) async => gmail,
      now: () => now);

  Future<SyncResult> run({String? ownerName}) =>
      service().run(userEmail: 'Saya@Example.com', ownerName: ownerName);

  int epoch(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

  test('backfill hanya baris Lainnya yang belum diubah user', () async {
    final repo = FakeRepo();
    ParsedTransaction t(String merchant) => ParsedTransaction(
        bank: Bank.mandiri,
        type: TxType.qris,
        amount: 1000,
        merchant: merchant,
        occurredAt: DateTime.utc(2026, 12, 1));
    for (final (id, m) in [('a', 'Kopi Rekaan'), ('b', 'Kopi Pilihan'), ('c', 'Tanpa Kata')]) {
      await repo.insertTransaction(t(m),
          gmailMessageId: id, categoryId: 'cat-Lainnya', isInternal: false);
    }
    repo.manualCategory.add('b');
    await recategorize(repo);
    expect([for (final id in ['a', 'b', 'c']) repo.transactions[id]!.category],
        ['cat-Makan & Minum', 'cat-Lainnya', 'cat-Lainnya']);
  });

  test('happy path: parsed disimpan, ignored tidak, checkpoint = awal run', () async {
    repo.rules.addAll([
      (pattern: 'coffee', categoryId: 'makan'),
      (pattern: 'contoh coffee', categoryId: 'kopi'),
    ]);
    final r = await run();
    expect((r.inserted, r.ignored, r.failed, r.error), (2, 1, 0, null));
    expect(repo.transactions.keys, ['livin_qris', 'livin_transfer']);
    expect(repo.transactions['livin_qris']!.category, 'kopi');
    expect(repo.transactions['livin_transfer']!.category, 'cat-Transfer');
    expect(repo.failures, isEmpty);
    expect(repo.synced, now);
    expect(gmail.queries.single, endsWith('after:${epoch(now.subtract(const Duration(days: 90)))}'));
  });

  test('run kedua tidak menambah apa pun dan mundur 2 hari', () async {
    await run();
    final r = await run();
    expect(r.inserted, 0);
    expect(repo.transactions, hasLength(2));
    expect(gmail.queries.last, endsWith('after:${epoch(now.subtract(const Duration(days: 2)))}'));
  });

  test('gagal parse masuk parse_failures tanpa isi email', () async {
    gmail.emails['x'] = EmailMessage(
        id: 'x',
        sender: 'Livin <noreply.livin@bankmandiri.co.id>',
        subject: 'Transfer Berhasil',
        body: '',
        to: const ['saya@example.com'],
        authResults: 'mx.google.com; dmarc=pass header.from=bankmandiri.co.id');
    final r = await run();
    expect(r.failed, 1);
    expect(repo.failures, {'x': 'noreply.livin@bankmandiri.co.id|Transfer Berhasil'});
    expect(repo.synced, now);
  });

  test('error fatal: checkpoint tidak maju', () async {
    gmail.searchError = const SocketException('rahasia');
    final r = await run();
    expect(r.error, contains('internet'));
    expect(r.error, isNot(contains('rahasia')));
    expect(repo.synced, isNull);
  });

  test('satu email gagal diambil: sisanya disimpan, checkpoint tidak maju', () async {
    gmail.brokenIds.add('livin_qris');
    final r = await run();
    expect((r.inserted, r.failed), (1, 1));
    expect(r.error, isNotNull);
    expect(repo.synced, isNull);
  });

  test('email bank untuk orang lain (dikirim ulang) tidak disimpan', () async {
    final e = gmail.emails['livin_qris']!;
    gmail.emails['livin_qris'] = EmailMessage(
        id: e.id,
        sender: e.sender,
        subject: e.subject,
        body: e.body,
        authResults: e.authResults,
        to: const ['orang.lain@example.com']);
    final r = await run();
    expect((r.inserted, r.ignored, r.failed), (1, 2, 0));
    expect(repo.transactions.keys, ['livin_transfer']);
    expect(repo.failures, isEmpty);
  });

  test('akun Gmail berbeda berhenti sebelum fetch', () async {
    gmail.address = 'lain@example.com';
    final r = await run();
    expect(r.accountMismatch, 'lain@example.com');
    expect(gmail.queries, isEmpty);
    expect(gmail.fetched, 0);
    expect(repo.synced, isNull);
  });

  test('needsAuth: belum diizinkan', () async {
    final r = await service(connect: ({bool interactive = true}) async => null)
        .run(userEmail: 'saya@example.com');
    expect(r.needsAuth, isTrue);
    expect(repo.synced, isNull);
  });

  test('needsAuth: token ditolak', () async {
    gmail.searchError = AccessDeniedException('expired');
    final r = await run();
    expect(r.needsAuth, isTrue);
    expect(gmail.invalidated, isTrue);
    expect(repo.synced, isNull);
  });

  test('satu run sekaligus', () async {
    final s = service();
    final a = s.run(userEmail: 'saya@example.com');
    expect(s.run(userEmail: 'saya@example.com'), same(a));
    await a;
    expect(gmail.queries, hasLength(1));
  });

  test('transfer ke nama sendiri ditandai internal', () async {
    await run(ownerName: 'penerima  satu');
    expect(repo.transactions['livin_transfer']!.isInternal, isTrue);
    expect(repo.transactions['livin_qris']!.isInternal, isFalse);
  });

  test('alias dari pengaturan dipakai', () async {
    repo.own.add('Penerima Satu');
    await run(ownerName: 'Orang Lain');
    expect(repo.transactions['livin_transfer']!.isInternal, isTrue);
  });

  group('aturan internal', () {
    bool internal(String recipient, {TxType type = TxType.transfer, List<String>? names}) =>
        isInternalTransfer(type, recipient, names ?? ['Budi Santoso Wijaya']);

    test('persis, juga satu kata dan beda tanda baca', () {
      expect(internal('BUDI  SANTOSO WIJAYA'), isTrue);
      expect(internal('Budi', names: ['budi']), isTrue);
      expect(internal("M. NUR'AINI AL-FARIS", names: ['M Nuraini Alfaris']), isTrue);
    });

    test('nama bank terpotong minimal dua kata', () {
      expect(internal('BUDI SANTOSO WIJ'), isTrue);
      expect(internal('BUDI S'), isTrue);
      expect(internal('MUHAMMAD', names: ['Muhammad Rizki']), isFalse);
    });

    test('nama bank lebih panjang dari nama pemilik minimal dua kata', () {
      expect(internal('BUDI ARIF WIJAYA KUSUMA', names: ['Budi Arif']), isTrue);
      expect(internal('BUDI ARIF WIJAYA KUSUMA', names: ['Budi']), isFalse);
      expect(internal('BUDI ARIFIN', names: ['Budi Arif']), isFalse);
    });

    test('orang lain', () {
      expect(internal('ANDI SANTOSO'), isFalse);
      expect(internal('BUDI ANDI KUSUMA', names: ['Budi Arif']), isFalse);
    });

    test('hanya transfer, bifast, topup', () {
      for (final type in TxType.values) {
        expect(internal('Budi Santoso Wijaya', type: type), internalTypes.contains(type),
            reason: type.name);
      }
    });
  });

  test('backfill: baris auto dihitung ulang, manual dibiarkan', () async {
    gmail.emails['livin_bifast'] = fixture('livin_bifast');
    await run();
    await repo.setInternal('livin_bifast', false);
    repo.own.addAll(['Penerima Satu', 'Penerima Dua']);
    await run();
    expect(repo.transactions['livin_transfer']!.isInternal, isTrue);
    expect(repo.transactions['livin_bifast']!.isInternal, isFalse);
    repo.own.clear();
    await recomputeInternal(repo, null);
    expect(repo.transactions['livin_transfer']!.isInternal, isFalse);
  });

  test('akun tanpa email ditolak, googlemail = gmail', () async {
    gmail.address = '';
    var r = await service().run(userEmail: ' ');
    expect(r.error, isNotNull);
    expect(gmail.queries, isEmpty);
    gmail.address = 'Saya@googlemail.com';
    gmail.emails.updateAll((_, e) => EmailMessage(
        id: e.id,
        sender: e.sender,
        subject: e.subject,
        body: e.body,
        authResults: e.authResults,
        to: const ['saya@gmail.com']));
    r = await service().run(userEmail: 'saya@gmail.com');
    expect(r.inserted, 2);
  });

  test('error data permanen: dicatat, checkpoint tetap maju', () async {
    repo.insertError = const PostgrestException(message: 'rahasia', code: '23514');
    final r = await run();
    expect((r.failed, r.error), (2, null));
    expect(repo.failures.keys, ['livin_qris', 'livin_transfer']);
    expect(repo.synced, now);
  });

  test('5xx, skema, dan jaringan menahan checkpoint', () async {
    for (final error in <Object>[
      const PostgrestException(message: 'x', code: '503'),
      const PostgrestException(message: 'x', code: 'PGRST204'),
      const SocketException('x'),
    ]) {
      repo.insertError = error;
      final r = await run();
      expect(repo.failures, isEmpty, reason: '$error');
      expect(repo.synced, isNull, reason: '$error');
      expect(r.error, isNotNull);
    }
  });

  test('helper total: keluar bukan internal dikurangi refund', () {
    ({double amount, TxType type, Direction direction, bool isInternal}) item(double amount,
            {TxType type = TxType.qris,
            Direction direction = Direction.out,
            bool isInternal = false}) =>
        (amount: amount, type: type, direction: direction, isInternal: isInternal);
    expect(
        spendingTotal([
          item(100000),
          item(0.1),
          item(500000, type: TxType.transfer, isInternal: true),
          item(18319.2, type: TxType.refund, direction: Direction.inbound),
        ]),
        81680.9);
  });
}
