-- M4 (review): bedakan is_internal hasil aturan ('auto', boleh dihitung ulang)
-- dari koreksi user ('manual', tidak pernah ditimpa).
alter table public.transactions
  add column internal_source text not null default 'auto'
    check (internal_source in ('auto','manual'));
