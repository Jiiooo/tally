# Buku Kas (expense_tracker)

Aplikasi Android (Flutter) pencatat pengeluaran non-tunai otomatis dari email notifikasi m-banking di Gmail. Rencana lengkap: [PLAN.md](PLAN.md). Desain: [DESIGN.md](DESIGN.md).

Status: M1–M5 selesai (desain, scaffold, login, migrasi, Gmail client, parser, sync saat app dibuka + manual, UI Ringkasan, Transaksi, Perlu dicek, tambah manual, Pengaturan). Fixture parser di `test/fixtures/` berasal dari email asli dengan PII disamarkan.

## Setup manual

### 1. Supabase (project BARU)
1. Buat project baru di supabase.com (jangan pakai project Pod Tracker).
2. SQL editor → jalankan semua file di `supabase/migrations/` berurutan (atau `supabase db push`). Migrasi membuat tabel, RLS, dan trigger seed 8 kategori default untuk user baru.
3. Authentication → Providers → **Google**: aktifkan, isi Web Client ID & secret (langkah 2), dan centang *Skip nonce check* bila `signInWithIdToken` menolak nonce.
4. Salin **Project URL** dan **anon key** (Settings → API).

### 2. Google Cloud
1. Buat project, aktifkan **Gmail API**.
2. OAuth consent screen: User type External, mode **Testing**. Tambahkan scope `.../auth/gmail.readonly` dan **tambahkan emailmu sebagai Test user** (tanpa ini login ditolak). Mode Testing: token kedaluwarsa tiap 7 hari, perlu izin ulang.
3. Credentials → buat **OAuth client ID tipe Web** (ini `GOOGLE_WEB_CLIENT_ID`, juga dipakai di Supabase).
4. Buat **OAuth client ID tipe Android**: package `com.jiiooo.expense_tracker`, SHA-1 debug dan release:
   ```bash
   keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android | grep SHA1
   ```

### Signing release
Build release gagal bila `android/key.properties` belum ada; debug key tidak pernah dipakai.

1. Buat keystore **di luar repo** (keytool akan menanyakan password):
   ```bash
   mkdir -p ~/keys
   keytool -genkeypair -v -keystore ~/keys/bukukas-release.jks -alias bukukas -keyalg RSA -keysize 2048 -validity 10000
   ```
   Cadangkan file dan passwordnya: bila hilang, update tidak bisa dipasang di atas app lama.
2. Salin `android/key.properties.example` ke `android/key.properties` dan isi.
3. Ambil SHA-1 release, lalu buat **OAuth client ID Android baru** di Google Cloud (package `com.jiiooo.expense_tracker`, SHA-1 ini) agar login Google berjalan di build release:
   ```bash
   keytool -list -v -keystore ~/keys/bukukas-release.jks -alias bukukas | grep SHA1
   ```
4. `flutter build apk --release --dart-define-from-file=env.json`

APK release tidak bisa dipasang menimpa versi debug (kunci berbeda): hapus app lama dulu.

### 3. Konfigurasi lokal (`--dart-define`)
Salin `env.example.json` ke `env.json` (sudah di-.gitignore) dan isi, lalu:
```bash
flutter run --dart-define-from-file=env.json
flutter build apk --debug --dart-define-from-file=env.json
```
Tanpa define, app menampilkan pesan "Konfigurasi belum diisi".

### 4. Bank Jago
Belum ada contoh email transaksi Jago. Aktifkan notifikasi email transaksi di aplikasi Jago, lalu tambahkan fixture asli sebelum parser dibuat (jangan menebak format).

## Menambah pengguna
Selama OAuth consent screen mode **Testing**, orang lain baru bisa membaca Gmail-nya setelah didaftarkan:
1. Google Cloud Console → project ini → **Google Auth Platform → Audience → Test users → Add users**, isi alamat Gmail mereka (maksimal **100** test user).
2. Mereka memasang APK, ketuk **Daftar dengan Google**, lalu di Pengaturan ketuk **Sinkronkan** dan izinkan akses Gmail.

Bila belum didaftarkan, Google menolak izin Gmail (`access_denied`). Izin test user kedaluwarsa tiap 7 hari. Untuk dibuka ke publik, scope `gmail.readonly` (restricted) wajib lolos **verifikasi Google** termasuk penilaian keamanan **CASA**.

## Perintah
```bash
flutter analyze
flutter test
```
