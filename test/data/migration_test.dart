import 'dart:io';

import 'package:expense_tracker/core/limits.dart';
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
      ('alias', maxAlias),
      ('pattern', maxRulePattern),
      ('subject', maxSubject),
      ('sender', maxSender),
    ]) {
      expect(sql, contains('(length($column) <= $max) not valid'));
    }
    for (final (table, max) in [
      ('transactions', 50000),
      ('merchant_rules', 500),
      ('own_aliases', 50),
      ('categories', 100),
    ]) {
      expect(sql, contains('create trigger ${table}_row_limit after insert on public.$table'));
      expect(sql, contains('enforce_user_row_limit($max)'));
    }
  });

  test('clip memotong per code point', () {
    expect(clip('ab😀cd', 3), 'ab😀');
    expect(clip('ab', 3), 'ab');
    expect(clip(null, 3), isNull);
  });
}
