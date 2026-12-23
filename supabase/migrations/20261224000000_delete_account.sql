-- Hapus akun oleh pemiliknya sendiri, tanpa Edge Function dan tanpa service key.
--
-- Semua tabel milik pengguna (categories, transactions, merchant_rules,
-- sync_state, parse_failures, budgets) merujuk auth.users(id) dengan
-- `on delete cascade`, jadi cukup menghapus baris auth.users. FK komposit ke
-- categories (id, user_id) tidak menahan: aksinya `set null (category_id)`
-- atau `cascade`. Tidak ada trigger saat delete, dan RLS tidak berlaku untuk
-- aksi referensial (kebijakan "hanya hapus manual" tidak menahan cascade).

create function public.delete_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller constant uuid := auth.uid();
begin
  if caller is null then
    raise exception 'harus masuk untuk menghapus akun' using errcode = '42501';
  end if;
  delete from auth.users where id = caller;
end;
$$;

revoke all on function public.delete_account() from public, anon;
grant execute on function public.delete_account() to authenticated;
