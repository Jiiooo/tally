-- M4: transfer ke rekening sendiri (D3), refund (D4), alias nama pemilik.

alter table public.transactions
  add column is_internal boolean not null default false,
  add column direction text not null default 'out' check (direction in ('out','in')),
  drop constraint transactions_type_check,
  add constraint transactions_type_check
    check (type in ('qris','transfer','bifast','topup','card','other','refund')),
  add constraint transactions_refund_direction_check
    check ((type = 'refund') = (direction = 'in'));

create table public.own_aliases (
  user_id uuid not null references auth.users(id) on delete cascade,
  alias text not null check (length(trim(alias)) > 0),
  primary key (user_id, alias)
);

alter table public.own_aliases enable row level security;
create policy "own_aliases_select_own" on public.own_aliases for select to authenticated using (user_id = (select auth.uid()));
create policy "own_aliases_insert_own" on public.own_aliases for insert to authenticated with check (user_id = (select auth.uid()));
create policy "own_aliases_update_own" on public.own_aliases for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "own_aliases_delete_own" on public.own_aliases for delete to authenticated using (user_id = (select auth.uid()));

grant select, insert, update, delete on public.own_aliases to authenticated;
