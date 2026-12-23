import 'dart:async';
import 'dart:convert';

import 'package:expense_tracker/data/categorizer.dart';
import 'package:expense_tracker/data/category_cleanup.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/ledger_repository.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/data/top_up.dart';
import 'package:expense_tracker/data/transaction_repository.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/sync/category_rule.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeRepo;

const other = Category(id: 'other', name: 'Lainnya');
const cats = [food, shop, other];

/// Baris belum berkategori.
Txn row(String id, double amount, int day, String? merchant,
        {String? categoryId = 'other',
        TxType type = TxType.qris,
        Bank bank = Bank.mandiri,
        bool internal = false,
        String source = 'auto'}) =>
    txn(id, amount, DateTime(2026, 12, day, 10),
        merchant: merchant,
        categoryId: categoryId,
        type: type,
        bank: bank,
        internal: internal,
        categorySource: source);

FakeLedger fakeLedger(List<Txn> items) => FakeLedger(items: items)..cats = cats;

void main() {
  group('pengelompokan', () {
    test('ejaan disatukan, refund mengurangi, yang bukan calon diabaikan', () {
      final data = cleanupGroups([
        row('1', 50000, 1, 'gerai  contoh'),
        row('2', 30000, 3, 'Gerai Contoh '),
        row('3', 10000, 2, 'GERAI CONTOH', type: TxType.refund),
        row('4', 900000, 4, 'Gerai Contoh', internal: true),
        row('5', 900000, 4, 'Gerai Contoh', source: 'manual'),
        row('6', 900000, 4, 'Gerai Contoh', categoryId: 'food'),
        row('7', 20000, 5, 'Lapak Fiktif', categoryId: null),
        row('8', 25000, 5, 'Pos Rekaan', categoryId: 'sudah-dihapus'),
        row('9', 1000, 5, null),
        row('10', 1000, 5, '  '),
        row('11', 5000, 5, 'Hanya Refund', type: TxType.refund),
      ], cats, const []);
      expect([for (final g in data.groups) (g.key, g.count, g.total)], [
        ('gerai contoh', 3, 70000.0),
        ('pos rekaan', 1, 25000.0),
        ('lapak fiktif', 1, 20000.0),
      ]);
      expect(data.groups.first.name, 'Gerai Contoh');
      expect([for (final t in data.groups.first.transactions) t.id], ['2', '3', '1']);
      expect(data.nameless, 2);
    });

    test('total sama besar: urut nama', () {
      final data = cleanupGroups(
          [row('1', 10, 1, 'Zeta Fiktif'), row('2', 10, 1, 'Alfa Fiktif')], cats, const []);
      expect([for (final g in data.groups) g.key], ['alfa fiktif', 'zeta fiktif']);
    });

    test('top-up yang sudah tercatat di dompet tidak dihitung dua kali', () {
      final data = cleanupGroups(
          applyTopUps([
            row('1', 100000, 1, 'GoPay Top Up'),
            row('2', 40000, 2, 'Lapak Fiktif', bank: Bank.gopay, categoryId: 'food'),
          ]),
          cats,
          const []);
      expect(data.groups.single.total, 60000);
    });

    test('aturan ke Lainnya menyembunyikan; pola terpanjang yang menang', () {
      final items = [row('1', 10, 1, 'Warung Contoh 87'), row('2', 10, 1, 'Warung Contoh')];
      Set<String> keys(List<MerchantRule> rules) =>
          {for (final g in cleanupGroups(items, cats, rules).groups) g.key};
      const short = (pattern: 'warung contoh', categoryId: 'other');
      expect(keys([short]), isEmpty);
      expect(keys([short, (pattern: 'warung contoh 87', categoryId: 'food')]),
          {'warung contoh 87'});
      expect(
          keys([
            (pattern: 'warung contoh', categoryId: 'food'),
            (pattern: 'warung contoh 87', categoryId: 'other'),
          ]),
          {'warung contoh'});
    });
  });

  test('aturan pemenang: terpanjang, lalu abjad, urutan masukan bebas', () {
    const rules = [
      (pattern: 'contoh', categoryId: 'a'),
      (pattern: 'gerai contoh', categoryId: 'b'),
      (pattern: 'contoh utara', categoryId: 'c'),
      (pattern: 'tidak cocok sama sekali', categoryId: 'd'),
    ];
    for (var shift = 0; shift < rules.length; shift++) {
      final turned = [...rules.skip(shift), ...rules.take(shift)];
      for (final order in [turned, turned.reversed.toList()]) {
        // "contoh utara" dan "gerai contoh" sama panjang.
        expect(winningRule('Gerai  Contoh Utara', order)?.categoryId, 'c');
        expect(winningRule('Gerai Contoh', order)?.categoryId, 'b');
        expect(winningRule('Lapak', order), isNull);
      }
    }
  });

  group('rencana', () {
    CategoryChange plan(String key, List<Txn> items, [List<MerchantRule> rules = const []]) =>
        planAssignment(key, 'food', transactions: items, categories: cats, rules: rules);
    final items = [
      row('1', 10, 1, 'Warung Contoh'),
      row('2', 10, 1, 'Warung Contoh 87'),
      row('3', 10, 1, 'Warung Contohnya'),
      row('4', 10, 1, 'Warung Contoh', source: 'manual'),
      row('5', 10, 1, 'Warung Contoh Raya'),
    ];

    test('per kata, kecuali yang dimenangkan aturan lebih panjang', () {
      final change =
          plan('warung contoh', items, [(pattern: 'warung contoh raya', categoryId: 'shop')]);
      expect([for (final r in change.rows) r.id], ['1', '2']);
      expect((change.pattern, change.previousRule, change.manual),
          ('warung contoh', null, false));
    });

    test('nama pendek: hanya kelompoknya, tanpa aturan', () {
      final change = plan('abc', [row('1', 10, 1, 'ABC'), row('2', 10, 1, 'ABC Fiktif')]);
      expect([for (final r in change.rows) r.id], ['1']);
      expect((change.pattern, change.manual), (null, true));
    });
  });

  group('server', () {
    final requests = <http.Request>[];
    String? failOn;
    late SupabaseLedgerRepository repo;

    setUp(() {
      requests.clear();
      failOn = null;
      repo = SupabaseLedgerRepository(
          SupabaseClient('http://localhost', 'kunci-uji',
              authOptions: const AuthClientOptions(autoRefreshToken: false),
              httpClient: MockClient((r) async {
                requests.add(r);
                final failed = r.url.path.endsWith('/$failOn');
                return http.Response(failed ? '{"message":"gagal","code":"X"}' : '[]',
                    failed ? 400 : 200,
                    request: r, headers: {'content-type': 'application/json'});
              })),
          'u1');
    });

    CategoryChange change({String? pattern = 'warung contoh', String? previous, int n = 1}) =>
        CategoryChange(
            pattern: pattern,
            previousRule: previous,
            categoryId: 'food',
            rows: [for (var i = 0; i < n; i++) (id: 't$i', categoryId: 'other', source: 'auto')]);
    List<String> log() =>
        [for (final r in requests) '${r.method} ${r.url.pathSegments.last}'];

    test('aturan dulu, baris per 100 dengan filter user dan auto', () async {
      await repo.assignCategory(change(n: 101));
      expect(log(), ['POST merchant_rules', 'PATCH transactions', 'PATCH transactions']);
      final q = requests[1].url.queryParameters;
      expect(q['user_id'], 'eq.u1');
      expect(q['category_source'], 'eq.auto');
      expect(q['id'], startsWith('in.('));
      expect(jsonDecode(requests[1].body), {'category_id': 'food'});
    });

    test('nama pendek: tanpa aturan, baris dikunci manual', () async {
      await repo.assignCategory(change(pattern: null));
      expect(log(), ['PATCH transactions']);
      expect(jsonDecode(requests.single.body),
          {'category_id': 'food', 'category_source': 'manual'});
    });

    test('aturan gagal: baris tidak disentuh', () async {
      failOn = 'merchant_rules';
      await expectLater(repo.assignCategory(change()), throwsA(isA<PostgrestException>()));
      expect(log(), ['POST merchant_rules']);
    });

    test('baris gagal: aturannya sudah tersimpan', () async {
      failOn = 'transactions';
      await expectLater(repo.assignCategory(change()), throwsA(isA<PostgrestException>()));
      expect(log(), ['POST merchant_rules', 'PATCH transactions']);
    });

    test('urungkan tanpa aturan lama: hapus pola, hanya baris yang masih sama', () async {
      await repo.undoCategory(change());
      expect(log(), ['DELETE merchant_rules', 'PATCH transactions']);
      expect(requests[0].url.queryParameters,
          {'user_id': 'eq.u1', 'pattern': 'eq.warung contoh'});
      final q = requests[1].url.queryParameters;
      expect(q['category_id'], 'eq.food');
      expect(q['category_source'], 'eq.auto');
      expect(jsonDecode(requests[1].body), {'category_id': 'other', 'category_source': 'auto'});
    });

    test('urungkan dengan aturan lama: dikembalikan, bukan dihapus', () async {
      await repo.undoCategory(change(previous: 'shop'));
      expect(log().first, 'POST merchant_rules');
      expect(jsonDecode(requests.first.body)['category_id'], 'shop');
    });
  });

  group('ledger', () {
    Future<LedgerController> start(FakeLedger repo) async {
      final ledger = LedgerController(repo, now: () => fakeNow);
      await ledger.load();
      return ledger;
    }

    test('aturan tidak terbaca: tidak ada kelompok, sisanya tetap termuat', () async {
      final repo = fakeLedger([row('1', 10, 1, 'Gerai Contoh')])
        ..rulesError = Exception('tidak ada');
      final ledger = await start(repo);
      expect((ledger.loaded, ledger.error, ledger.rulesAvailable), (true, null, false));
      expect(ledger.cleanup.groups, isEmpty);
    });

    test('urungkan tidak menyentuh baris yang diubah sesudahnya', () async {
      final repo = fakeLedger(
          [row('1', 10, 1, 'Gerai Contoh'), row('2', 20, 2, 'Gerai Contoh', categoryId: null)]);
      final ledger = await start(repo);
      final saved = await ledger.assignCategory(ledger.cleanup.groups.single, 'food');
      expect(saved.error, isNull);
      expect(ledger.cleanup.groups, isEmpty);
      repo.items = [
        for (final t in repo.items)
          t.id == '1' ? row('1', 10, 1, 'Gerai Contoh', categoryId: 'shop', source: 'manual') : t
      ];
      expect(await ledger.undoCategory(saved.change), isNull);
      expect({for (final t in repo.items) t.id: t.categoryId}, {'1': 'shop', '2': null});
      expect(repo.rules, isEmpty);
    });

    test('muat ulang gagal: rencana berikutnya tetap memakai yang baru disimpan', () async {
      final repo = fakeLedger([row('1', 10, 1, 'Gerai Contoh')]);
      final ledger = await start(repo);
      final group = ledger.cleanup.groups.single;
      repo.readError = Exception('putus');
      await ledger.assignCategory(group, 'food');
      expect(ledger.cleanup.groups, isEmpty);
      final next = ledger.planCategory(group, 'shop');
      expect(next.previousRule, 'food');
      expect(next.rows, isEmpty);
    });

    test('pilihan beruntun diantre, tidak hilang dan tidak tertukar', () async {
      final repo = fakeLedger(
          [row('1', 20, 1, 'Gerai Contoh'), row('2', 10, 1, 'Lapak Fiktif')])
        ..assignGate = Completer<void>();
      final ledger = await start(repo);
      final [a, b] = ledger.cleanup.groups;
      final first = ledger.assignCategory(a, 'food');
      final second = ledger.assignCategory(b, 'shop');
      await Future<void>.delayed(Duration.zero);
      expect(repo.calls, isEmpty);
      repo.assignGate!.complete();
      await Future.wait([first, second]);
      expect(repo.calls,
          ['assign gerai contoh food 1', 'assign lapak fiktif shop 2']);
    });
  });

  group('kata kunci baru', () {
    test('beberapa nama', () {
      String? of(String m) => defaultCategoryName(TxType.qris, m, isInternal: false);
      expect(of('Sushi Fiktif'), 'Makan & Minum');
      expect(of('Rumah Makan Rekaan'), 'Makan & Minum');
      expect(of('Fiktif Mart'), 'Belanja');
      expect(of('Pertashop Rekaan'), 'Transportasi');
      expect(of('Karaoke Rekaan'), 'Hiburan');
      expect(of('MyTelkomsel'), 'Tagihan & Pulsa');
      expect(of('Smartfiktif'), isNull);
      expect(of('RM Fiktif'), isNull);
    });

    test('sinkron memilah ulang baris lama; "Tetap Lainnya" mengalahkan kata kunci', () async {
      final repo = FakeRepo()..rules.add((pattern: 'seafood tetap', categoryId: 'cat-Lainnya'));
      for (final (id, merchant) in [('a', 'Seafood Rekaan'), ('b', 'Seafood Tetap')]) {
        await repo.insertTransaction(
            ParsedTransaction(
                bank: Bank.mandiri,
                type: TxType.qris,
                amount: 1000,
                merchant: merchant,
                occurredAt: DateTime.utc(2026, 12, 1)),
            gmailMessageId: id,
            categoryId: 'cat-Lainnya',
            isInternal: false);
      }
      await recategorize(repo);
      expect(repo.transactions['a']!.category, 'cat-Makan & Minum');
      expect(repo.transactions['b']!.category, 'cat-Lainnya');
    });
  });
}
