-- Kategori sendiri: pengguna menambah, mengubah, dan menghapus kategori.
-- Kata kunci bawaan mengenali kategori lewat system_key, bukan nama, sehingga
-- ganti nama tidak memutus pemilahan otomatis. Aplikasi 1.4.0 tetap jalan:
-- ia hanya membaca id, name, icon, color.

alter table public.categories add column system_key text;

update public.categories set system_key = case name
    when 'Makan & Minum' then 'food'
    when 'Transportasi' then 'transport'
    when 'Belanja' then 'shopping'
    when 'Tagihan & Pulsa' then 'bills'
    when 'Transfer' then 'transfer'
    when 'Hiburan' then 'entertainment'
    when 'Langganan' then 'subscriptions'
    when 'Lainnya' then 'other'
  end
  where is_default;

alter table public.categories
  add constraint categories_system_key_check
    check (system_key in ('food','transport','shopping','bills','transfer','entertainment','subscriptions','other')),
  -- Banyak null tetap boleh.
  add constraint categories_user_system_key_unique unique (user_id, system_key),
  -- "Lainnya" adalah tempat jatuh: namanya terkunci.
  add constraint categories_fallback_locked check (system_key is distinct from 'other' or name = 'Lainnya'),
  add constraint categories_name_not_blank check (length(trim(name)) > 0) not valid;
alter table public.categories validate constraint categories_name_not_blank;

create or replace function public.seed_default_categories()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.categories (user_id, name, icon, color, is_default, system_key) values
    (new.id, 'Makan & Minum',    'restaurant',      '#D9822B', true, 'food'),
    (new.id, 'Transportasi',     'directions_car',  '#3B7EA1', true, 'transport'),
    (new.id, 'Belanja',          'shopping_bag',    '#8E5BA8', true, 'shopping'),
    (new.id, 'Tagihan & Pulsa',  'receipt_long',    '#5B8C3A', true, 'bills'),
    (new.id, 'Transfer',         'swap_horiz',      '#6B7B8C', true, 'transfer'),
    (new.id, 'Hiburan',          'movie',           '#C74375', true, 'entertainment'),
    (new.id, 'Langganan',        'autorenew',       '#2F9E9E', true, 'subscriptions'),
    (new.id, 'Lainnya',          'more_horiz',      '#8A8578', true, 'other');
  insert into public.sync_state (user_id) values (new.id) on conflict do nothing;
  return new;
end;
$$;

revoke all on function public.seed_default_categories() from public, anon, authenticated;

-- Klien tidak boleh mengisi system_key, is_default, created_at, atau mengganti
-- pemilik: hak per tabel diganti hak per kolom.
revoke insert, update on public.categories from authenticated;
grant insert (user_id, name, icon, color) on public.categories to authenticated;
grant update (name, icon, color) on public.categories to authenticated;

-- "Lainnya" tidak bisa dihapus. Hapus akun tetap jalan: aksi cascade tidak
-- melewati RLS.
drop policy "categories_delete_own" on public.categories;
create policy "categories_delete_own" on public.categories
  for delete to authenticated
  using (user_id = (select auth.uid()) and system_key is distinct from 'other');

-- Pindahkan transaksi (category_source tetap) dan aturan, lalu hapus kategori;
-- anggarannya ikut lewat cascade. Satu transaksi database. Bila tujuannya
-- "Lainnya", aturannya tidak dipindah (aturan ke Lainnya berarti "Tetap
-- Lainnya") tetapi ikut terhapus lewat cascade.
create function public.delete_category(category uuid, move_to uuid)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  caller constant uuid := auth.uid();
  found_key text;
  target_key text;
begin
  if caller is null then
    raise exception 'harus masuk untuk menghapus kategori' using errcode = '42501';
  end if;
  if category is null or move_to is null or category = move_to then
    raise exception 'kategori tujuan harus berbeda' using errcode = '22023';
  end if;
  -- Dikunci agar tidak ada baris baru yang menunjuknya selagi dipindah.
  perform 1 from public.categories c
    where c.id in (category, move_to) and c.user_id = caller
    for update;
  if (select count(*) from public.categories c
      where c.id in (category, move_to) and c.user_id = caller) <> 2 then
    raise exception 'kategori tidak ditemukan' using errcode = 'P0002';
  end if;
  select c.system_key into found_key from public.categories c
    where c.id = category and c.user_id = caller;
  if found_key = 'other' then
    raise exception 'kategori Lainnya tidak bisa dihapus' using errcode = '23514';
  end if;
  update public.transactions t set category_id = move_to
    where t.category_id = category and t.user_id = caller;
  select c.system_key into target_key from public.categories c
    where c.id = move_to and c.user_id = caller;
  if target_key is distinct from 'other' then
    update public.merchant_rules r set category_id = move_to
      where r.category_id = category and r.user_id = caller;
  end if;
  delete from public.categories c where c.id = category and c.user_id = caller;
end;
$$;

revoke all on function public.delete_category(uuid, uuid) from public, anon;
grant execute on function public.delete_category(uuid, uuid) to authenticated;
