-- Tagihan rutin bulanan. Jatuh tempo dan status tidak disimpan; dihitung di
-- aplikasi dari transaksi. 'ignored' = saran yang dijawab "Bukan" atau tagihan
-- berpola yang dihapus, agar tidak disarankan lagi.

create table public.bills (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (length(trim(name)) > 0 and length(name) <= 60),
  -- Kunci merchant (`ruleKey` di aplikasi); null untuk tagihan isian sendiri.
  pattern text check (length(pattern) between 1 and 100 and pattern = lower(pattern)),
  -- Batas atas sama dengan lib/core/limits.dart; sekaligus menolak 'NaN'.
  amount numeric(14,2) check (amount > 0 and amount <= 100000000000),
  due_day smallint check (due_day between 1 and 31),
  status text not null default 'on' check (status in ('on', 'ignored')),
  last_paid_on date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, pattern),
  constraint bills_shape_check
    check (pattern is not null or (amount is not null and due_day is not null)),
  constraint bills_ignored_check check (status = 'on' or pattern is not null)
);

alter table public.bills enable row level security;

create policy "bills_select_own" on public.bills
  for select to authenticated using (user_id = (select auth.uid()));
create policy "bills_insert_own" on public.bills
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy "bills_update_own" on public.bills
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
create policy "bills_delete_own" on public.bills
  for delete to authenticated using (user_id = (select auth.uid()));

-- Cabut dulu hak bawaan apa pun (TRUNCATE tidak dibatasi RLS), lalu beri yang
-- dipakai aplikasi saja. anon tidak mendapat apa-apa.
revoke all on public.bills from public, anon, authenticated;
grant select, insert, update, delete on public.bills to authenticated;

-- Fungsi dari migrasi 0500. Upsert yang hanya memperbarui tidak ikut dihitung.
create trigger bills_row_limit after insert on public.bills
  referencing new table as new_rows for each statement
  execute function public.enforce_user_row_limit(200);
