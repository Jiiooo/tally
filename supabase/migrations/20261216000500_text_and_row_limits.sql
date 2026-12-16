-- M7 (F-aecf396415): batas panjang teks dan jumlah baris per user.
-- Panjang harus sama dengan lib/core/limits.dart.

alter table public.transactions
  add constraint transactions_merchant_length check (length(merchant) <= 200) not valid,
  add constraint transactions_note_length check (length(note) <= 500) not valid,
  add constraint transactions_reference_no_length check (length(reference_no) <= 100) not valid,
  add constraint transactions_foreign_amount_length check (length(foreign_amount) <= 50) not valid,
  add constraint transactions_gmail_message_id_length check (length(gmail_message_id) <= 100) not valid;
alter table public.categories
  add constraint categories_name_length check (length(name) <= 50) not valid,
  add constraint categories_icon_length check (length(icon) <= 50) not valid,
  add constraint categories_color_length check (length(color) <= 20) not valid;
alter table public.own_aliases
  add constraint own_aliases_alias_length check (length(alias) <= 100) not valid;
alter table public.merchant_rules
  add constraint merchant_rules_pattern_max_length check (length(pattern) <= 100) not valid;
alter table public.parse_failures
  add constraint parse_failures_subject_length check (length(subject) <= 300) not valid,
  add constraint parse_failures_sender_length check (length(sender) <= 200) not valid,
  add constraint parse_failures_gmail_message_id_length check (length(gmail_message_id) <= 100) not valid;
alter table public.sync_state
  add constraint sync_state_last_history_id_length check (length(last_history_id) <= 100) not valid;

alter table public.transactions validate constraint transactions_merchant_length;
alter table public.transactions validate constraint transactions_note_length;
alter table public.transactions validate constraint transactions_reference_no_length;
alter table public.transactions validate constraint transactions_foreign_amount_length;
alter table public.transactions validate constraint transactions_gmail_message_id_length;
alter table public.categories validate constraint categories_name_length;
alter table public.categories validate constraint categories_icon_length;
alter table public.categories validate constraint categories_color_length;
alter table public.own_aliases validate constraint own_aliases_alias_length;
alter table public.merchant_rules validate constraint merchant_rules_pattern_max_length;
alter table public.parse_failures validate constraint parse_failures_subject_length;
alter table public.parse_failures validate constraint parse_failures_sender_length;
alter table public.parse_failures validate constraint parse_failures_gmail_message_id_length;
alter table public.sync_state validate constraint sync_state_last_history_id_length;

-- Batas baris per user. AFTER ... FOR EACH STATEMENT dengan transition table:
-- hanya baris yang benar-benar masuk yang dihitung, jadi upsert duplikat
-- (ON CONFLICT DO NOTHING) pada akun yang sudah penuh tidak gagal.
-- Dua insert bersamaan bisa sedikit melewati batas; cukup untuk mencegah
-- penyalahgunaan. SQLSTATE P0001 dikenali aplikasi.
create or replace function public.enforce_user_row_limit()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  max_rows constant bigint := tg_argv[0]::bigint;
  full_user uuid;
begin
  execute format(
    'select t.user_id from public.%I t
      where t.user_id in (select user_id from new_rows)
      group by t.user_id having count(*) > $1 limit 1', tg_table_name)
    into full_user using max_rows;
  if full_user is not null then
    raise exception 'Batas % baris per akun untuk tabel % sudah tercapai', max_rows, tg_table_name
      using errcode = 'P0001';
  end if;
  return null;
end;
$$;

revoke all on function public.enforce_user_row_limit() from public, anon, authenticated;

create trigger transactions_row_limit after insert on public.transactions
  referencing new table as new_rows for each statement
  execute function public.enforce_user_row_limit(50000);
create trigger merchant_rules_row_limit after insert on public.merchant_rules
  referencing new table as new_rows for each statement
  execute function public.enforce_user_row_limit(500);
create trigger own_aliases_row_limit after insert on public.own_aliases
  referencing new table as new_rows for each statement
  execute function public.enforce_user_row_limit(50);
create trigger categories_row_limit after insert on public.categories
  referencing new table as new_rows for each statement
  execute function public.enforce_user_row_limit(100);
create trigger parse_failures_row_limit after insert on public.parse_failures
  referencing new table as new_rows for each statement
  execute function public.enforce_user_row_limit(10000);
