-- Fitur alias nama pemilik sudah dihapus dari aplikasi; tidak ada fungsi atau
-- trigger lain yang merujuk tabel ini. Drop ikut membuang policy, grant,
-- constraint, dan trigger own_aliases_row_limit. Fungsi
-- enforce_user_row_limit() tetap dipakai tabel lain.
drop table if exists public.own_aliases;
