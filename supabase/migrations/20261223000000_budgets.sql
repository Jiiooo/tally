-- Anggaran bulanan per kategori: satu nominal per kategori, berlaku tiap bulan.
-- Pemakaian tidak disimpan; dihitung di aplikasi dari transaksi.

create table public.budgets (
  user_id uuid not null references auth.users(id) on delete cascade,
  category_id uuid not null,
  -- Batas atas sama dengan lib/core/limits.dart; sekaligus menolak 'NaN'.
  amount numeric(14,2) not null check (amount > 0 and amount <= 100000000000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, category_id),
  -- Kategori harus milik user yang sama (pola migrasi 0100).
  constraint budgets_category_owner_fkey
    foreign key (category_id, user_id)
    references public.categories (id, user_id)
    on delete cascade
);

alter table public.budgets enable row level security;

create policy "budgets_select_own" on public.budgets
  for select to authenticated using (user_id = (select auth.uid()));
create policy "budgets_insert_own" on public.budgets
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy "budgets_update_own" on public.budgets
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
create policy "budgets_delete_own" on public.budgets
  for delete to authenticated using (user_id = (select auth.uid()));

-- Cabut dulu hak bawaan apa pun (TRUNCATE tidak dibatasi RLS), lalu beri yang
-- dipakai aplikasi saja. anon tidak mendapat apa-apa.
revoke all on public.budgets from public, anon, authenticated;
grant select, insert, update, delete on public.budgets to authenticated;

-- Fungsi dari migrasi 0500. Upsert yang hanya memperbarui tidak ikut dihitung.
create trigger budgets_row_limit after insert on public.budgets
  referencing new table as new_rows for each statement
  execute function public.enforce_user_row_limit(200);
