import 'package:expense_tracker/auth/account_deletion.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/sync/errors.dart';
import 'package:expense_tracker/sync/searched_senders.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../parsers/parsers_test.dart' show auth;
import 'sync_service_test.dart' show FakeGmail, FakeRepo;

const account = 'saya@example.com';
const newSenders = ['bankbri@bri.co.id', 'noreply@jago.com', 'alerts@seabank.co.id'];
const oldConstraint = PostgrestException(
    message: 'new row for relation "transactions" violates check constraint "transactions_bank_check"',
    code: '23514');

/// Gmail yang menghormati `from:` dan `after:`.
class _DatedGmail extends FakeGmail {
  _DatedGmail() : super([]);

  @override
  Future<List<String>> searchIds(String query) async {
    queries.add(query);
    final after = int.parse(query.split('after:').last) * 1000;
    return [
      for (final e in emails.values)
        if (query.contains(e.senderAddress) && e.receivedAt!.millisecondsSinceEpoch >= after) e.id
    ];
  }
}

void main() {
  final now = DateTime.utc(2026, 12, 16, 3);
  final last = DateTime.utc(2026, 12, 15, 3);
  late FakeGmail gmail;
  late FakeRepo repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    gmail = FakeGmail([]);
    repo = FakeRepo();
  });

  Future<SyncResult> run() => SyncService(
          repository: repo,
          connect: ({bool interactive = false}) async => gmail,
          now: () => now)
      .run(userEmail: account);

  int epoch(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
  final window = epoch(now.subtract(const Duration(days: 90)));
  final overlap = epoch(last.subtract(const Duration(days: 2)));

  test('pemasangan lama: empat pengirim lama sudah dicari, sisanya 90 hari', () async {
    repo.synced = last;
    await run();
    expect(gmail.queries, hasLength(2));
    final [old, fresh] = gmail.queries;
    expect(old, endsWith('after:$overlap'));
    expect(old, contains('wondr@bni.co.id'));
    expect(fresh, endsWith('after:$window'));
    for (final s in newSenders) {
      expect(fresh, contains(s));
      expect(old, isNot(contains(s)));
    }
    expect(fresh, isNot(contains('wondr@bni.co.id')));
    // Sesudah berhasil, satu pencarian saja.
    gmail.queries.clear();
    await run();
    expect(gmail.queries.single, contains('alerts@seabank.co.id'));
  });

  test('HP lama memajukan waktu server: email bank baru di sela itu tetap terambil', () async {
    final mail = _DatedGmail();
    var clock = now;
    Future<SyncResult> sync() => SyncService(
            repository: repo,
            connect: ({bool interactive = false}) async => mail,
            now: () => clock)
        .run(userEmail: account);

    await sync();
    mail.emails['bri'] = EmailMessage(
        id: 'bri',
        sender: 'BankBRI@bri.co.id',
        subject: 'Pembelian QRIS Berhasil',
        body: 'Tanggal\n18 Des 2026 , 10:00:00 WIB\nJenis Transaksi\nPembelian QRIS\n'
            'Nama Merchant\nTOKO CONTOH\nNominal\nRp18.000',
        receivedAt: now.add(const Duration(days: 2)),
        authResults: auth('BankBRI@bri.co.id'),
        to: const [account]);
    // HP lama sinkron sepuluh hari kemudian tanpa mencari BRI.
    repo.synced = now.add(const Duration(days: 10));
    clock = now.add(const Duration(days: 11));
    mail.queries.clear();

    expect((await sync()).inserted, 1);
    final legacy = mail.queries.firstWhere((q) => q.contains('wondr@bni.co.id'));
    expect(legacy, endsWith('after:${epoch(now.add(const Duration(days: 8)))}'));
    expect(legacy, isNot(contains('bankbri@bri.co.id')));
    final fresh = mail.queries.firstWhere((q) => q.contains('bankbri@bri.co.id'));
    expect(fresh, endsWith('after:${epoch(now.subtract(const Duration(days: 2)))}'));
    expect((await sync()).inserted, 0);
    expect(repo.transactions.keys, ['bri']);
  });

  test('gagal pada satu email: pengirim baru tidak ditandai', () async {
    repo.synced = last;
    gmail = FakeGmail(['livin_qris'])..brokenIds.add('livin_qris');
    await run();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(SearchedSenders.key('u')), isNull);
    expect(repo.synced, last);
  });

  test('akun baru: satu pencarian 90 hari lalu ditandai; hapus akun membuangnya', () async {
    await run();
    expect(gmail.queries.single, endsWith('after:$window'));
    var prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(SearchedSenders.key('u')), containsAll(newSenders));
    expect(prefs.getString(SearchedSenders.timeKey('u')), isNotNull);
    await forgetAccountPreferences('u');
    prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SearchedSenders.timeKey('u')), isNull);
    expect(prefs.getStringList(SearchedSenders.key('u')), isNull);
  });

  test('server belum dimigrasi (23514): dicoba lagi, bukan Perlu dicek', () async {
    expect(isPermanentMessageError(oldConstraint), isFalse);
    expect(
        isPermanentMessageError(const PostgrestException(
            message: 'violates check constraint "transactions_amount_check"', code: '23514')),
        isTrue);
    gmail = FakeGmail(['livin_qris']);
    repo.insertError = oldConstraint;
    final result = await run();
    expect(result.error, isNotNull);
    expect(repo.failures, isEmpty);
    expect(repo.synced, isNull);
    repo.insertError = null;
    expect((await run()).inserted, 1);
  });

  test('email gagal baru ditebak banknya', () {
    Bank? bank(String sender) =>
        ParseFailure(id: 'f', gmailMessageId: 'g', sender: sender, subject: 's').bank;
    expect(bank('bankbri@bri.co.id'), Bank.bri);
    expect(bank('bca@bca.co.id'), Bank.bca);
    expect(bank('kartukreditbca@klikbca.com'), Bank.bca);
    expect(bank('alerts@seabank.co.id'), Bank.seabank);
    expect(bank('noreply@jago.com'), Bank.jago);
  });
}
