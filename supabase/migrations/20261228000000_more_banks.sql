-- BRI, BCA, dan SeaBank sebagai sumber dana. Hanya memperluas nilai yang boleh:
-- baris lama tidak diubah dan aplikasi lama tetap bisa menulis.
-- Tanpa `if exists`: nama constraint yang salah harus gagal.
alter table public.transactions
  drop constraint transactions_bank_check,
  add constraint transactions_bank_check
    check (bank in ('mandiri','bni','blu','jago','gopay','ovo','dana','shopeepay','bri','bca','seabank'));
