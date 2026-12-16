import 'dart:io';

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
}
