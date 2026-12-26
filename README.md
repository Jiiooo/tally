# Tally

**Pengeluaran tercatat sendiri.** Aplikasi Android yang membaca email notifikasi bank di Gmail, lalu mencatat pengeluaran non-tunai tanpa perlu mengetik satu per satu.

[Unduh untuk Android](https://jiiooo.github.io/tally-site/unduh.html) · [Situs](https://jiiooo.github.io/tally-site/) · [Kebijakan privasi](https://jiiooo.github.io/tally-site/privacy.html)

<p>
  <img src="docs/gambar/ringkasan.png" width="24%" alt="Ringkasan bulan ini: total pengeluaran, kartu per bank, dan grafik harian">
  <img src="docs/gambar/ringkasan-bawah.png" width="24%" alt="Tagihan rutin dan anggaran per kategori">
  <img src="docs/gambar/transaksi.png" width="24%" alt="Daftar transaksi per hari dengan filter">
  <img src="docs/gambar/tren.png" width="24%" alt="Tren enam bulan, total dan per kategori">
</p>

<sub>Semua data di gambar adalah contoh fiktif.</sub>

## Masalah yang diselesaikan

Mencatat pengeluaran manual jarang bertahan lama. Padahal bank sudah mengirim email untuk hampir setiap transaksi. Tally memakai email itu sebagai sumbernya: Livin' by Mandiri, wondr by BNI, dan blu by BCA Digital.

## Fitur

- **Otomatis dari email bank**, saat dibuka atau kira-kira tiap jam di latar belakang, dengan notifikasi.
- **Catat cepat** lewat teks ("Kopi 20rb gopay"), foto struk, atau suara. Struk dan suara diproses di HP.
- **Tagihan rutin** dikenali sendiri dari pola pembayaran, lalu diingatkan sebelum tanggalnya.
- **Anggaran** per kategori, **tren** antarbulan, dan kategori buatan sendiri dengan aturan per merchant.
- **Top-up dompet digital tidak terhitung dua kali** dengan belanja dari dompet yang sama.
- **Ekspor dan impor CSV**, serta hapus akun langsung dari aplikasi.

## Cara kerja

```mermaid
flowchart LR
  G[Gmail, hanya baca] -->|email bank| P[Parser di HP]
  P -->|hasil urai saja| S[(Supabase + RLS)]
  P -->|gagal dibaca| R[Perlu dicek]
  S --> U[Ringkasan, anggaran, tagihan, tren]
```

Bagian yang paling banyak dipikirkan:

- **Isi email tidak pernah meninggalkan HP.** Token Gmail hanya ada di memori perangkat; server hanya menerima nominal, merchant, dan waktu.
- **Email palsu ditolak.** Pengirim harus lolos pemeriksaan DKIM/DMARC dari Gmail, dan email harus memang ditujukan ke akun yang tersambung.
- **Data tiap pengguna terpisah di database**, lewat Row Level Security, hak kolom, dan batas jumlah baris. Bukan hanya disaring di aplikasi.
- **Sinkron ulang tidak menggandakan data** dan tidak menimpa perubahan pengguna.
- **Aplikasi dan sinkron latar berbagi sesi dengan aman.** Refresh token sekali pakai diperbarui di bawah kunci antar-isolate, supaya pengguna tidak tiba-tiba keluar.

## Teknologi

| Bagian | Dipakai |
|---|---|
| Aplikasi | Flutter, Dart, `provider` |
| Backend | Supabase (Postgres, RLS, Auth) |
| Akses email | Gmail API, `google_sign_in` |
| Latar belakang | WorkManager |
| Struk dan suara | ML Kit di perangkat, pengenal suara Android |
| Native | Plugin Kotlin sendiri untuk notifikasi dan pemilih berkas (`packages/`) |

Struktur kode:

```
lib/parsers/      email bank menjadi transaksi (fungsi murni)
lib/sync/         ambil, urai, simpan
lib/background/   sinkron latar, kunci antar-isolate, notifikasi
lib/data/         aturan anggaran, tagihan, tren, CSV, dan akses database
lib/features/     layar
supabase/         migrasi database
```

Sistem desainnya, "Midnight Cards", dijelaskan di [DESIGN.md](DESIGN.md).

## Menjalankan

Butuh Flutter dan project Supabase serta Google Cloud milikmu sendiri. Langkahnya ada di [docs/SETUP.md](docs/SETUP.md).

```bash
flutter analyze
flutter test                                          # lebih dari 1.100 tes, tanpa jaringan
flutter run --dart-define-from-file=env.json
```

## Batasan

- Belum diverifikasi Google, jadi ada peringatan saat memberi izin Gmail dan batas 100 pengguna.
- Hanya Android 64-bit. Parser Bank Jago belum ada, karena belum ada contoh emailnya.
- Tally tidak berafiliasi dengan bank mana pun.

## Lisensi

Kode Tally memakai lisensi [MIT](LICENSE). Pengecualian: fon Bricolage Grotesque dan Plus Jakarta Sans memakai SIL Open Font License (`assets/fonts/`), dan logo "G" di tombol masuk milik Google.

## In English

Tally is an Android app (Flutter + Supabase) that turns bank notification emails in Gmail into an expense log. Emails are parsed on the device and never uploaded; only the parsed result is stored, isolated per user with Postgres Row Level Security. It also handles recurring bills, budgets, trends, receipt photos and voice entry. The interface is in Indonesian.
