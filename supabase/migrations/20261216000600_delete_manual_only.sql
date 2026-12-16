-- Hapus transaksi hanya untuk catatan manual milik sendiri.
grant delete on public.transactions to authenticated;

drop policy "transactions_delete_own" on public.transactions;
create policy "transactions_delete_own_manual" on public.transactions
  for delete to authenticated
  using (user_id = (select auth.uid()) and source = 'manual');

-- Tanpa ini baris email bisa diubah jadi 'manual' lalu dihapus.
create or replace function public.keep_transaction_source()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.source is distinct from old.source then
    raise exception 'source transaksi tidak boleh diubah' using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke all on function public.keep_transaction_source() from public, anon, authenticated;

create trigger transactions_keep_source before update of source on public.transactions
  for each row execute function public.keep_transaction_source();
