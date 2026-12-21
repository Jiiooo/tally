-- Dompet digital sebagai sumber dana catatan manual. Hanya memperluas nilai
-- yang boleh: baris lama tidak diubah dan aplikasi lama tetap bisa menulis.
-- transactions_bank_check = nama bawaan Postgres untuk check kolom di
-- 20261216000000_init_schema.sql. Tanpa `if exists`: nama salah harus gagal.
alter table public.transactions
  drop constraint transactions_bank_check,
  add constraint transactions_bank_check
    check (bank in ('mandiri','bni','blu','jago','gopay','ovo','dana','shopeepay'));
