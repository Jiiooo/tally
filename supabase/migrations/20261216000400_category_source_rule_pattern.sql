-- M5 (review): kategori pilihan user ('manual') tidak pernah ditimpa oleh
-- kategorisasi otomatis; satu aturan per pola merchant (disimpan huruf kecil).
alter table public.transactions
  add column category_source text not null default 'auto'
    check (category_source in ('auto','manual'));

update public.merchant_rules
  set pattern = lower(trim(regexp_replace(pattern, '\s+', ' ', 'g')));

-- Sisakan aturan terbaru per pola.
delete from public.merchant_rules a
  using public.merchant_rules b
  where a.user_id = b.user_id and a.pattern = b.pattern
    and (a.created_at, a.id) < (b.created_at, b.id);

alter table public.merchant_rules
  add constraint merchant_rules_user_pattern_unique unique (user_id, pattern),
  add constraint merchant_rules_pattern_lower check (pattern = lower(pattern)),
  add constraint merchant_rules_pattern_length check (length(pattern) >= 4) not valid;
