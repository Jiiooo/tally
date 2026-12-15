-- Hasil review:
-- 1. Project dibuat dengan "auto grant API access" mati, jadi akses Data API
--    diberikan eksplisit hanya ke role authenticated (anon tidak dapat apa-apa).
-- 2. category_id harus menunjuk kategori milik user yang sama.

grant usage on schema public to authenticated;
grant select, insert, update, delete on
  public.categories,
  public.transactions,
  public.merchant_rules,
  public.sync_state,
  public.parse_failures
to authenticated;

-- Kepemilikan kategori: FK komposit (category_id, user_id) -> categories(id, user_id).
alter table public.categories
  add constraint categories_id_user_unique unique (id, user_id);

alter table public.transactions
  drop constraint transactions_category_id_fkey,
  add constraint transactions_category_owner_fkey
    foreign key (category_id, user_id)
    references public.categories (id, user_id)
    on delete set null (category_id);

alter table public.merchant_rules
  drop constraint merchant_rules_category_id_fkey,
  add constraint merchant_rules_category_owner_fkey
    foreign key (category_id, user_id)
    references public.categories (id, user_id)
    on delete cascade;
