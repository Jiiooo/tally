import 'package:expense_tracker/data/category_cleanup.dart';
import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/sync/category_rule.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeRepo;

const other = Category(id: 'other', name: 'Lainnya', systemKey: 'other');
const custom = Category(id: 'jalan', name: 'Jalan-jalan', icon: 'flight', color: '#3B7EA1');

Txn row(String id, String merchant, String categoryId, {String source = 'auto'}) => txn(
    id, 10000, DateTime(2026, 12, 10, 10),
    merchant: merchant, categoryId: categoryId, categorySource: source);

void main() {
  late FakeLedger repo;
  late LedgerController ledger;

  Future<void> use([List<Txn>? items]) async {
    repo = FakeLedger(items: items)..cats = [food, shop, other, custom];
    ledger = LedgerController(repo, now: () => fakeNow);
    await ledger.load();
  }

  Category byId(String id) => ledger.category(id)!;

  group('kata kunci memakai kunci sistem, bukan nama', () {
    String? pick(String merchant, Map<String, String> ids) => categoryFor(TxType.qris, merchant,
        isInternal: false, rules: const [], categoryIds: ids);

    test('kategori bawaan yang diganti nama tetap menerima; yang dihapus jatuh ke Lainnya', () {
      // Peta berasal dari system_key, jadi nama tidak ikut sama sekali.
      expect(pick('Kedai Kopi Rekaan', {'food': 'f', 'other': 'o'}), 'f');
      expect(pick('Kedai Kopi Rekaan', {'other': 'o'}), 'o');
      expect(
          categoryFor(TxType.transfer, 'BUDI FIKTIF',
              isInternal: false, rules: const [], categoryIds: {'other': 'o'}),
          'o');
    });

    test('sinkron ulang: baris kopi tetap di Lainnya bila kategori makan sudah dihapus', () async {
      final sync = _NoFood();
      await sync.insertTransaction(
          ParsedTransaction(
              bank: Bank.mandiri,
              type: TxType.qris,
              amount: 1000,
              occurredAt: DateTime.utc(2026, 12, 1),
              merchant: 'Kedai Kopi Rekaan'),
          gmailMessageId: 'a',
          categoryId: 'cat-Lainnya',
          isInternal: false);
      await recategorize(sync);
      expect(sync.transactions['a']!.category, 'cat-Lainnya');
    });

    test('Rapikan kategori mengenali Lainnya dari kuncinya', () {
      final data = cleanupGroups(
          [row('1', 'Gerai Contoh', 'other')], const [food, other], const []);
      expect(data.groups.single.key, 'gerai contoh');
    });
  });

  group('buat, ubah, hapus', () {
    setUp(use);

    test('Lainnya selalu terakhir, kategori baru sebelum Lainnya', () async {
      expect(ledger.categories.last.id, 'other');
      final result = await ledger.createCategory(name: ' Kos ', icon: 'home', color: '#5B8C3A');
      expect(result.error, isNull);
      expect(byId(result.id!).name, 'Kos');
      expect(ledger.categories.last.id, 'other');
    });

    test('nama ganda ditolak di aplikasi tanpa peduli huruf dan spasi', () async {
      for (final name in ['belanja', '  BELANJA ', 'Lainnya']) {
        final result = await ledger.createCategory(name: name, icon: 'home', color: '#5B8C3A');
        expect(result.error, contains('sudah dipakai'), reason: name);
      }
      expect(await ledger.updateCategory(byId('jalan'),
          name: 'belanja', icon: 'flight', color: '#3B7EA1'), contains('sudah dipakai'));
      expect(repo.calls, isEmpty);
      // Ganti huruf besar namanya sendiri boleh.
      expect(
          await ledger.updateCategory(byId('jalan'),
              name: 'JALAN-JALAN', icon: 'flight', color: '#3B7EA1'),
          isNull);
    });

    test('nama 1 sampai 30 huruf', () {
      expect(ledger.categoryNameError('   '), isNotNull);
      expect(ledger.categoryNameError('a' * 30), isNull);
      expect(ledger.categoryNameError('a' * 31), contains('30'));
    });

    test('23505 dan batas baris dari server diterjemahkan', () async {
      repo.categoryError = const PostgrestException(message: 'x', code: '23505');
      expect((await ledger.createCategory(name: 'Kos', icon: 'home', color: '#5B8C3A')).error,
          contains('sudah dipakai'));
      repo.categoryError = const PostgrestException(message: 'x', code: 'P0001');
      expect((await ledger.createCategory(name: 'Kos', icon: 'home', color: '#5B8C3A')).error,
          contains('Batas jumlah data'));
    });

    test('Lainnya: hanya ikon dan warna yang berubah', () async {
      expect(await ledger.updateCategory(byId('other'),
          name: 'Ganti', icon: 'savings', color: '#5B8C3A'), isNull);
      expect(repo.calls, ['updateCategory other Lainnya savings #5B8C3A']);
      expect(byId('other').isFallback, isTrue);
    });

    test('hapus memindahkan transaksi dan aturan; anggaran hilang', () async {
      await use([row('1', 'Gerai Contoh', 'jalan', source: 'manual')]);
      repo.rules.add((pattern: 'gerai contoh', categoryId: 'jalan'));
      repo.limits['jalan'] = 100000;
      await ledger.load();
      expect(await ledger.deleteCategory('jalan', 'shop'), isNull);
      expect(ledger.category('jalan'), isNull);
      expect((ledger.transactions.single.categoryId, ledger.transactions.single.categorySource),
          ('shop', 'manual'));
      expect(ledger.rulesFor('shop').single.pattern, 'gerai contoh');
      expect(ledger.budgets, isEmpty);
    });
  });

  test('hapus ke Lainnya: aturan dihapus, namanya muncul lagi di Rapikan kategori', () async {
    await use([row('1', 'Gerai Contoh', 'jalan')]);
    repo.rules.add((pattern: 'gerai contoh', categoryId: 'jalan'));
    await ledger.load();
    expect(await ledger.deleteCategory('jalan', 'other'), isNull);
    expect(repo.rules, isEmpty);
    expect(ledger.rulesFor('other'), isEmpty);
    expect(ledger.cleanup.groups.single.key, 'gerai contoh');
  });

  test('muat ulang gagal sesudah hapus: tetap hilang dari layar', () async {
    await use([row('1', 'Gerai Contoh', 'jalan')]);
    repo.readError = StateError('jaringan');
    expect(await ledger.deleteCategory('jalan', 'shop'), isNull);
    expect(ledger.category('jalan'), isNull);
    expect(ledger.transactions.single.categoryId, 'shop');
  });

  group('aturan', () {
    const rule = (pattern: 'gerai contoh', categoryId: 'shop');

    Future<void> withRows() async {
      await use([
        row('ikut', 'Gerai Contoh 87', 'shop'),
        row('manual', 'Gerai Contoh', 'shop', source: 'manual'),
        row('kalah', 'Gerai Contoh Pusat', 'shop'),
        row('lain', 'Gerai Contoh', 'food'),
      ]);
      repo.rules.addAll([rule, (pattern: 'gerai contoh pusat', categoryId: 'shop')]);
      await ledger.load();
    }

    Map<String, String?> where() =>
        {for (final t in ledger.transactions) t.id: t.categoryId};

    test('pindah hanya membawa baris auto yang dipegang aturan itu; bisa diurungkan', () async {
      await withRows();
      final (:error, :change) = await ledger.moveRule(rule, 'jalan');
      expect(error, isNull);
      expect([for (final r in change.rows) r.id], ['ikut']);
      expect(where(), {'ikut': 'jalan', 'manual': 'shop', 'kalah': 'shop', 'lain': 'food'});
      expect(ledger.rulesFor('jalan').single.pattern, 'gerai contoh');

      expect(await ledger.undoCategory(change), isNull);
      expect(where(), {'ikut': 'shop', 'manual': 'shop', 'kalah': 'shop', 'lain': 'food'});
      expect(ledger.rulesFor('jalan'), isEmpty);
    });

    test('hapus aturan tidak menyentuh transaksi; urungkan mengembalikan aturan', () async {
      await withRows();
      final before = where();
      expect(await ledger.deleteRule(rule), isNull);
      expect(ledger.rulesFor('shop').map((r) => r.pattern), ['gerai contoh pusat']);
      expect(where(), before);
      expect(await ledger.restoreRule(rule), isNull);
      expect(ledger.rulesFor('shop'), hasLength(2));
      expect(where(), before);
    });

    test('hapus "Tetap Lainnya" memunculkan lagi nama di Rapikan kategori', () async {
      await use([row('1', 'Lapak Fiktif', 'other')]);
      const keep = (pattern: 'lapak fiktif', categoryId: 'other');
      repo.rules.add(keep);
      await ledger.load();
      expect(ledger.cleanup.groups, isEmpty);
      await ledger.deleteRule(keep);
      expect(ledger.cleanup.groups.single.key, 'lapak fiktif');
    });
  });
}

/// Akun yang sudah menghapus kategori makan.
class _NoFood extends FakeRepo {
  @override
  Future<Map<String, String>> categoryIds() async => {'other': 'cat-Lainnya'};
}
