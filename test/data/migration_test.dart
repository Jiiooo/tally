import 'dart:io';

import 'package:expense_tracker/core/limits.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Pemeriksaan teks saja (tanpa database): yang diandalkan kode Dart harus ada.
  test('migrasi 0400: category_source dan unique pola untuk upsert aturan', () {
    final sql = File('supabase/migrations/20261216000400_category_source_rule_pattern.sql')
        .readAsStringSync();
    expect(sql, contains("category_source text not null default 'auto'"));
    expect(sql, contains("check (category_source in ('auto','manual'))"));
    expect(sql, contains('unique (user_id, pattern)'));
    expect(sql, contains('pattern = lower(pattern)'));
  });

  test('migrasi 0500: batas panjang sama dengan app, batas baris per user', () {
    final sql = File('supabase/migrations/20261216000500_text_and_row_limits.sql')
        .readAsStringSync();
    for (final (column, max) in [
      ('merchant', maxMerchant),
      ('note', maxNote),
      ('reference_no', maxReferenceNo),
      ('foreign_amount', maxForeignAmount),
      ('pattern', maxRulePattern),
      ('subject', maxSubject),
      ('sender', maxSender),
    ]) {
      expect(sql, contains('(length($column) <= $max) not valid'));
    }
    for (final (table, max) in [
      ('transactions', 50000),
      ('merchant_rules', 500),
      ('categories', 100),
    ]) {
      expect(sql, contains('create trigger ${table}_row_limit after insert on public.$table'));
      expect(sql, contains('enforce_user_row_limit($max)'));
    }
  });

  test('migrasi 0600: hapus hanya catatan manual milik sendiri', () {
    final sql = File('supabase/migrations/20261216000600_delete_manual_only.sql')
        .readAsStringSync();
    expect(sql, contains('grant delete on public.transactions to authenticated;'));
    expect(sql, contains('drop policy "transactions_delete_own" on public.transactions;'));
    expect(sql, contains("using (user_id = (select auth.uid()) and source = 'manual');"));
    expect(sql, contains('before update of source on public.transactions'));
  });

  test('migrasi bank catatan manual: semua sumber yang bisa dipilih diizinkan DB', () {
    final sql = File('supabase/migrations/20261229000000_manual_banks.sql').readAsStringSync();
    expect(sql, contains('drop constraint transactions_bank_check,'));
    final allowed = RegExp(r'check \(bank in \(([^)]*)\)\)').firstMatch(sql)!.group(1)!;
    expect(allowed.split(',').map((v) => v.replaceAll("'", '')),
        unorderedEquals(Bank.selectable.map((b) => b.name)));
    expect(sql.toLowerCase(), isNot(contains('update public.')));
  });

  test('migrasi anggaran: RLS per pemilik, tanpa hak anon, batas sama dengan app', () {
    final sql = File('supabase/migrations/20261223000000_budgets.sql').readAsStringSync();
    expect(sql, contains('references auth.users(id) on delete cascade'));
    expect(sql, contains('primary key (user_id, category_id)'));
    expect(sql, contains('foreign key (category_id, user_id)'));
    expect(sql, contains('references public.categories (id, user_id)'));
    expect(sql, contains('alter table public.budgets enable row level security;'));
    for (final verb in ['select', 'insert', 'update', 'delete']) {
      expect(sql, contains('create policy "budgets_${verb}_own" on public.budgets'));
    }
    expect('user_id = (select auth.uid())'.allMatches(sql), hasLength(5));
    expect(sql, contains('revoke all on public.budgets from public, anon, authenticated;'));
    expect(RegExp(r'^grant .*\banon\b', multiLine: true).hasMatch(sql), isFalse);
    expect(sql, contains('amount <= ${maxBudget.toInt()}'));
    expect(sql, contains('enforce_user_row_limit(200)'));
  });

  test('migrasi hapus akun: hanya baris sendiri, hanya authenticated, semua tabel ikut', () {
    final sql = File('supabase/migrations/20261224000000_delete_account.sql').readAsStringSync();
    expect(sql, contains('create function public.delete_account()\nreturns void'));
    expect(sql, contains('security definer'));
    expect(sql, contains("set search_path = ''"));
    expect(sql, contains('if caller is null then\n    raise exception'));
    expect(RegExp('delete from [^;]+;').allMatches(sql).map((m) => m[0]), [
      'delete from auth.users where id = caller;',
    ]);
    expect(sql, contains('revoke all on function public.delete_account() from public, anon;'));
    expect(RegExp(r'^grant .*$', multiLine: true).allMatches(sql).map((m) => m[0]), [
      'grant execute on function public.delete_account() to authenticated;',
    ]);
    // Setiap tabel yang pernah dibuat ikut terhapus lewat cascade.
    final all = [
      for (final f in Directory('supabase/migrations').listSync().whereType<File>())
        f.readAsStringSync(),
    ].join();
    final tables = RegExp(r'create table public\.\w+ \(.*?\n\);', dotAll: true).allMatches(all);
    expect(tables, hasLength(8));
    for (final table in tables) {
      expect(table[0], contains('references auth.users(id) on delete cascade'));
    }
  });

  test('migrasi kategori sendiri: kunci sistem, Lainnya terkunci, hak per kolom', () {
    final sql =
        File('supabase/migrations/20261225000000_custom_categories.sql').readAsStringSync();
    const keys = "'food','transport','shopping','bills','transfer','entertainment',"
        "'subscriptions','other'";
    expect(sql, contains('add column system_key text;'));
    expect(sql, contains('check (system_key in ($keys))'));
    expect(sql, contains('unique (user_id, system_key)'));
    expect(sql, contains('where is_default;'));
    expect(sql, contains("check (system_key is distinct from 'other' or name = 'Lainnya')"));
    expect(sql, contains('check (length(trim(name)) > 0) not valid;'));
    // Seed tetap security definer, tertutup, dan mengisi sync_state.
    expect(sql, contains('security definer\nset search_path = public\n'));
    expect(sql, contains('insert into public.sync_state (user_id) values (new.id)'));
    expect(
        sql,
        contains('revoke all on function public.seed_default_categories() '
            'from public, anon, authenticated;'));
    for (final key in keys.split(',')) {
      expect(sql, contains('true, $key)'));
    }
    expect(RegExp(r'^grant .*$', multiLine: true).allMatches(sql).map((m) => m[0]), [
      'grant insert (user_id, name, icon, color) on public.categories to authenticated;',
      'grant update (name, icon, color) on public.categories to authenticated;',
      'grant execute on function public.delete_category(uuid, uuid) to authenticated;',
    ]);
    expect(sql, contains('revoke insert, update on public.categories from authenticated;'));
    expect(
        sql,
        contains("using (user_id = (select auth.uid()) and system_key is distinct from 'other');"));
    expect(sql, contains('security invoker\nset search_path = \'\''));
    expect(
        sql,
        contains('revoke all on function public.delete_category(uuid, uuid) from public, anon;'));
    // Setiap tulis di fungsi disaring pemiliknya, bukan hanya RLS.
    for (final statement in [
      't.category_id = category and t.user_id = caller;',
      'r.category_id = category and r.user_id = caller;',
      'c.id = category and c.user_id = caller;',
    ]) {
      expect(sql, contains(statement));
    }
    expect(sql, isNot(contains('category_source =')));
    // Tujuan "Lainnya": aturan tidak dipindah, jadi terhapus lewat cascade.
    expect(sql, contains("if target_key is distinct from 'other' then\n    update public.merchant_rules"));
  });

  test('migrasi tagihan: RLS per pemilik, tanpa hak anon, batas sama dengan app', () {
    final sql = File('supabase/migrations/20261226000000_bills.sql').readAsStringSync();
    expect(sql, contains('references auth.users(id) on delete cascade'));
    expect(sql, contains('length(name) <= $maxBillName'));
    expect(sql, contains('length(pattern) between 1 and $maxRulePattern'));
    expect(sql, contains('amount <= ${maxBudget.toInt()}'));
    expect(sql, contains('due_day between 1 and 31'));
    expect(sql, contains("status in ('on', 'ignored')"));
    expect(sql, contains('unique (user_id, pattern)'));
    expect(sql, contains('pattern is not null or (amount is not null and due_day is not null)'));
    expect(sql, contains("check (status = 'on' or pattern is not null)"));
    expect(sql, contains('alter table public.bills enable row level security;'));
    for (final verb in ['select', 'insert', 'update', 'delete']) {
      expect(sql, contains('create policy "bills_${verb}_own" on public.bills'));
    }
    expect('user_id = (select auth.uid())'.allMatches(sql), hasLength(5));
    expect(sql, contains('revoke all on public.bills from public, anon, authenticated;'));
    expect(RegExp(r'^grant .*$', multiLine: true).allMatches(sql).map((m) => m[0]), [
      'grant select, insert, update, delete on public.bills to authenticated;',
    ]);
    expect(sql, contains('enforce_user_row_limit(200)'));
  });

  test('clip memotong per code point', () {
    expect(clip('ab😀cd', 3), 'ab😀');
    expect(clip('ab', 3), 'ab');
    expect(clip(null, 3), isNull);
  });
}
