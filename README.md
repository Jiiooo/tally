# Tally (expense_tracker)

Aplikasi Android (Flutter) pencatat pengeluaran non-tunai otomatis dari email notifikasi m-banking di Gmail. Rencana lengkap: [PLAN.md](PLAN.md). Desain: [DESIGN.md](DESIGN.md).

Status: M1–M5 selesai (desain, scaffold, login, migrasi, Gmail client, parser, sync saat app dibuka + manual, sinkron latar opsional dengan notifikasi, UI Ringkasan, Transaksi, Perlu dicek, tambah manual, Pengaturan). Fixture parser di `test/fixtures/` berasal dari email asli dengan PII disamarkan.

## Setup manual

### 1. Supabase (project BARU)
1. Buat project baru di supabase.com (jangan pakai project Pod Tracker).
2. SQL editor → jalankan semua file di `supabase/migrations/` berurutan (atau `supabase db push`). Migrasi membuat tabel, RLS, dan trigger seed 8 kategori default untuk user baru.
3. Authentication → Providers → **Google**: aktifkan, isi Web Client ID & secret (langkah 2), dan centang *Skip nonce check* bila `signInWithIdToken` menolak nonce.
4. Salin **Project URL** dan **anon key** (Settings → API).

### 2. Google Cloud
1. Buat project, aktifkan **Gmail API**.
2. OAuth consent screen: User type External, tambahkan scope `.../auth/gmail.readonly`. Project baru mulai di mode **Testing**: daftarkan emailmu sebagai Test user (izinnya kedaluwarsa tiap 7 hari), atau pindahkan ke **In production** seperti project ini (lihat "Menambah pengguna").
3. Credentials → buat **OAuth client ID tipe Web** (ini `GOOGLE_WEB_CLIENT_ID`, juga dipakai di Supabase).
4. Buat **OAuth client ID tipe Android**: package `com.jiiooo.expense_tracker`, SHA-1 debug dan release:
   ```bash
   keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android | grep SHA1
   ```

### Signing release
Build release gagal bila `android/key.properties` belum ada; debug key tidak pernah dipakai.

1. Buat kunci sekali saja, di terminal:
   ```bash
   bash tool/buat_kunci_rilis.sh
   ```
   Skrip menanyakan password (minimal 8 karakter, ASCII), membuat `~/keys/tally-release.jks` dan `android/key.properties`, lalu mencetak SHA-1 dan SHA-256. Berkas yang sudah ada tidak ditimpa. Path bisa diganti lewat `TALLY_KEYSTORE` dan `TALLY_KEY_PROPERTIES`.

   **Cadangkan file `.jks` dan passwordnya.** Bila salah satunya hilang, update tidak bisa dipasang di atas app lama. `android/key.properties` menyimpan password apa adanya dan tidak masuk git.

   Tanpa skrip: jalankan `keytool` sendiri (ia menanyakan password). Bila tidak ada di `PATH`, pakai `~/.local/share/android-studio/jbr/bin/keytool`.
   ```bash
   mkdir -p ~/keys
   keytool -genkeypair -keystore ~/keys/tally-release.jks -alias tally -keyalg RSA -keysize 2048 -validity 10000
   ```
   Lalu salin `android/key.properties.example` ke `android/key.properties` dan isi.
2. Di Google Cloud, buat **OAuth client ID Android baru** (package `com.jiiooo.expense_tracker`, SHA-1 dari langkah 1) agar login Google berjalan di build release. SHA-1 bisa dilihat lagi dengan:
   ```bash
   keytool -list -v -keystore ~/keys/tally-release.jks -alias tally | grep SHA1
   ```
3. Build APK untuk ponsel:
   ```bash
   flutter build apk --release --target-platform android-arm64 --dart-define-from-file=env.json --split-debug-info=symbols
   ```
   APK hanya memuat ABI yang disebut di `--target-platform` (build gagal bila ada ABI lain); untuk emulator pakai `android-x64`. Pustaka native dikompres, jadi file yang dibagikan kecil tetapi ukuran terpasang lebih besar. Simpan folder `symbols/` dari tiap rilis untuk membaca stack trace: `flutter symbolize -i <stack.txt> -d symbols/app.android-arm64.symbols`.

APK release tidak bisa dipasang menimpa versi debug (kunci berbeda): hapus app debug dulu.

### Mengumumkan versi baru
Aplikasi tidak memperbarui dirinya. Ia membaca `https://jiiooo.github.io/tally-site/version.json` paling banyak sekali per 24 jam dan menampilkan kartu bila `build` di sana lebih besar dari yang terpasang. Sesudah APK baru bisa diunduh, perbarui berkas itu di repo `tally-site`:

```json
{"build": 21, "versi": "1.10.0", "catatan": ["Panduan untuk pengguna baru"], "halaman": "https://jiiooo.github.io/tally-site/unduh.html"}
```

`build` = angka sesudah `+` di `pubspec.yaml`. Paling banyak 3 catatan, masing-masing 120 karakter; seluruh berkas paling besar 16 KB; `halaman` harus di bawah `https://jiiooo.github.io/tally-site/`. Naikkan `build` hanya sesudah APK-nya benar-benar tersedia.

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
OAuth consent screen sudah **In production** tanpa verifikasi Google, jadi pengguna tidak perlu didaftarkan sebagai test user.
1. Mereka memasang APK, ketuk **Daftar dengan Google**, lalu di Pengaturan ketuk **Sinkronkan** dan izinkan akses Gmail.
2. Google menampilkan peringatan aplikasi belum diverifikasi; mereka harus melewatinya untuk melanjutkan.

Batasnya **100 pengguna** seumur project. Untuk lebih dari itu, scope `gmail.readonly` (restricted) wajib lolos **verifikasi Google** termasuk penilaian keamanan **CASA**.

## Perintah
```bash
flutter analyze
flutter test
```
