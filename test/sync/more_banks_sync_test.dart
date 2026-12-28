import 'package:expense_tracker/auth/account_deletion.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/sync/errors.dart';
import 'package:expense_tracker/sync/searched_senders.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'sync_service_test.dart' show FakeGmail, FakeRepo;

const account = 'saya@example.com';
const newSenders = ['bankbri@bri.co.id', 'noreply@jago.com', 'alerts@seabank.co.id'];
const oldConstraint = PostgrestException(
    message: 'new row for relation "transactions" violates check constraint "transactions_bank_check"',
    code: '23514');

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
    await forgetAccountPreferences('u');
    prefs = await SharedPreferences.getInstance();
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
