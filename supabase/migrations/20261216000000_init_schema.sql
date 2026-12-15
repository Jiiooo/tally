-- Skema awal Expense Tracker. Jalankan manual (supabase db push / SQL editor).
-- Catatan privasi: tidak menyimpan body email maupun nomor rekening tujuan.

create table public.categories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  icon text,
  color text,
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  unique (user_id, name)
);

create table public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  bank text not null check (bank in ('mandiri','bni','blu','jago')),
  type text not null check (type in ('qris','transfer','bifast','topup','card','other')),
  amount numeric(14,2) not null check (amount >= 0),
  fee numeric(14,2) not null default 0 check (fee >= 0),
  merchant text,
  occurred_at timestamptz not null,
  reference_no text,
  foreign_amount text,
  category_id uuid references public.categories(id) on delete set null,
  note text,
  source text not null default 'email' check (source in ('email','manual')),
  gmail_message_id text,
  created_at timestamptz not null default now(),
  unique (user_id, gmail_message_id)
);
create index transactions_user_occurred_idx on public.transactions (user_id, occurred_at desc);
create index transactions_category_idx on public.transactions (category_id);

create table public.merchant_rules (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  pattern text not null,
  category_id uuid not null references public.categories(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index merchant_rules_user_idx on public.merchant_rules (user_id);

create table public.sync_state (
  user_id uuid primary key references auth.users(id) on delete cascade,
  last_synced_at timestamptz,
  last_history_id text
);

create table public.parse_failures (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  gmail_message_id text not null,
  sender text,
  subject text,
  received_at timestamptz,
  resolved boolean not null default false,
  unique (user_id, gmail_message_id)
);

-- RLS: setiap tabel hanya bisa diakses pemiliknya.
alter table public.categories enable row level security;
alter table public.transactions enable row level security;
alter table public.merchant_rules enable row level security;
alter table public.sync_state enable row level security;
alter table public.parse_failures enable row level security;

do $$
declare t text;
begin
  foreach t in array array['categories','transactions','merchant_rules','sync_state','parse_failures']
  loop
    execute format('create policy "%1$s_select_own" on public.%1$s for select to authenticated using (user_id = (select auth.uid()))', t);
    execute format('create policy "%1$s_insert_own" on public.%1$s for insert to authenticated with check (user_id = (select auth.uid()))', t);
    execute format('create policy "%1$s_update_own" on public.%1$s for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t);
    execute format('create policy "%1$s_delete_own" on public.%1$s for delete to authenticated using (user_id = (select auth.uid()))', t);
  end loop;
end $$;

-- Seed kategori default untuk user baru.
create or replace function public.seed_default_categories()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.categories (user_id, name, icon, color, is_default) values
    (new.id, 'Makan & Minum',    'restaurant',      '#D9822B', true),
    (new.id, 'Transportasi',     'directions_car',  '#3B7EA1', true),
    (new.id, 'Belanja',          'shopping_bag',    '#8E5BA8', true),
    (new.id, 'Tagihan & Pulsa',  'receipt_long',    '#5B8C3A', true),
    (new.id, 'Transfer',         'swap_horiz',      '#6B7B8C', true),
    (new.id, 'Hiburan',          'movie',           '#C74375', true),
    (new.id, 'Langganan',        'autorenew',       '#2F9E9E', true),
    (new.id, 'Lainnya',          'more_horiz',      '#8A8578', true);
  insert into public.sync_state (user_id) values (new.id) on conflict do nothing;
  return new;
end;
$$;

revoke all on function public.seed_default_categories() from public, anon, authenticated;

create trigger on_auth_user_created_seed_categories
  after insert on auth.users
  for each row execute function public.seed_default_categories();
