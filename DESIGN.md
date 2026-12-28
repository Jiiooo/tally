# DESIGN — Tally (Android, Flutter, Material 3): "Midnight Cards"

Mode: **Operate** (alat harian, dibuka sekilas) dengan kepribadian kuat di satu tempat: tumpukan kartu bank. Arah dipilih pengguna (menggantikan "buku kas" cream + pinus).

## 1. Arah visual
Dompet di malam hari: latar hampir hitam, satu kartu berwarna per bank, satu aksen lime. Warna pekat hanya untuk kartu, aksi utama, dan data; sisanya netral. Tanpa gradasi, tanpa glass/blur, tanpa grid kartu ikon seragam.

1. **Angka dulu.** Total di kartu adalah elemen terbesar; tabular figures.
2. **Kartu = filter.** Memilih kartu mengganti total, grafik, kategori, dan daftar.
3. **Aksen = tindakan.** Lime untuk tombol utama, nav aktif, chip aktif.
4. **Gerak menjelaskan.** Setiap animasi menunjukkan apa yang berubah; tidak ada loop hiasan.

## 2. Warna (`lib/core/theme.dart`)
Gelap adalah desain utama dan default. Di Pengaturan bisa dipilih "Gelap", "Terang", atau "Ikuti sistem" (disimpan di perangkat); splash selalu gelap.

| Token | Gelap | Terang | Pakai |
|---|---|---|---|
| surface | `#101114` | `#F2F3EF` | latar |
| surfaceContainerLow | `#1C1E23` | `#FFFFFF` | panel, sheet, dok navigasi |
| surfaceContainer | `#23262C` | `#E8EBE3` | input, chip |
| onSurface | `#F2F2F2` | `#15171A` | teks |
| onSurfaceVariant | `#9BA0AA` | `#545A63` | teks sekunder |
| primaryContainer / on | `#C8F560` / `#14170A` | sama | tombol utama, FAB, pil tab aktif |
| primary (teks aksen) | `#C8F560` | `#456000` | tautan, grafik "Semua" |
| secondary | `#FF9466` | `#AD3F14` | perhatian |

Teks sekunder sengaja `#9BA0AA`, bukan `#8A8F98` dari brief, agar tetap ≥ 4.5:1 di atas input/chip.

**Kartu bank** (`lib/core/bank_style.dart`, bukan warna/logo resmi): Semua lime, Mandiri `#2456E0` (teks putih), BNI `#FF7A45` (teks gelap), blu netral (`#E6E8EC` di gelap, `#23262C` di terang), Jago `#F2B705`. BRI, BCA, dan SeaBank, gelap / terang: BRI `#8FA8FF` / `#16296B`, BCA `#A9D7FF` / `#3F6E9E`, SeaBank `#F0685C` / `#B3261E` (gelap berteks gelap, terang berteks putih). Kartu selain Semua hanya muncul bila ada transaksinya. Semua pasangan teks/latar ≥ 4.5:1.
**Bank tanpa pembaca email** (hanya catatan manual; bukan warna resmi), gelap / terang: CIMB Niaga `#DDF9D2` / `#308307`, OCBC `#BEEBEF` / `#228087`, Permata `#A35AF6` / `#480D5E`, Jenius `#F1C49D` / `#660C05`, Superbank `#D5CAF2` / `#8E42FF`, Danamon `#4DE8DC` / `#155156`, UOB `#FAA3F4` / `#C91DC9`, BSI `#FCC0C4` / `#5E0D33`, BTN `#F55BD0` / `#931582`. Gelap berteks gelap, terang berteks putih.

**Pemilih sumber dana** (`lib/features/manual/source_picker.dart`): lembar bawah berkelompok "Sudah dipakai", "Bank lain", "Dompet digital", menurut abjad; pilihan sekarang dicentang dan digulir ke tampilan. Bank yang emailnya belum dibaca diberi satu baris catatan di bawah isian. Huruf besar: Sumber dana dan Jenis bertumpuk.

**Dompet digital** (hanya catatan manual; kartu/chip muncul bila ada transaksinya), gelap / terang: GoPay `#2FC7A0` / `#0A6E55`, OVO `#B69CFF` / `#5B34A8`, DANA `#5CCBF0` / `#08688F`, ShopeePay `#FF7FA8` / `#B4205A`. Gelap berteks gelap, terang berteks putih; tanpa logo. Sumber tak dikenal: abu-abu "Lainnya".

**Top-up dompet** dari bank dihitung sebagai pengeluaran; belanja dari dompet yang sama di bulan yang sama mengurangi bagian top-up yang dihitung (`lib/data/top_up.dart`). Baris tetap menampilkan nominal asli, ditambah satu baris kecil "Rp 50.000 sudah tercatat sebagai belanja GoPay".

Warna kategori dari database, diterangkan di tema gelap; selalu disertai ikon + label.

## 3. Logo
`TallyMarkPainter` (`lib/core/tally_logo.dart`): empat garis tegak dicoret satu garis miring, ujung bulat, tinta `#14170A` di kotak lime bersudut 28%. Dipakai di header, Masuk, Daftar, indikator tarik-untuk-sinkron, dan ikon launcher (adaptive + monochrome; vektor di `android/app/src/main/res/drawable/ic_launcher_foreground.xml`).

## 4. Tipografi
Bricolage Grotesque (angka & judul, `wght` 600–700) dan Plus Jakarta Sans (teks), dibundel lokal.

| Peran | Ukuran/line |
|---|---|
| displayMedium (total) | 44/48 |
| headlineMedium | 32/38 |
| titleLarge (judul seksi) | 24/30 |
| titleMedium (merchant) | 16/22 |
| amountRow | 17/22 |
| bodyMedium / labelMedium | 14/20 · 12/16 |

## 5. Bentuk
Radius: kartu 28, panel 24, tombol 18, FAB 20, input/chip filter 16, chip kategori 12. Margin layar 16. Target sentuh ≥ 48dp. Dok navigasi: pil penuh (radius 32), tinggi 64.
Daftar transaksi tanpa garis dan tanpa kartu (dipisah header hari).

## 6. Gerak
**Keputusan pengguna: animasi TIDAK dikurangi walau Android diatur "hapus/kurangi animasi".** Kode tidak membaca `MediaQuery.disableAnimations`/`accessibleNavigation` untuk mematikan animasi; `TallyBinding.disableAnimations => false` (`lib/core/motion.dart`) dan controller memakai `AnimationBehavior.preserve`. Ini bertentangan dengan panduan Android dan aksesibilitas umum; disengaja.

| Gerak | Rincian |
|---|---|
| Tumpukan kartu | pegas (stiffness 320, damping 0.78), kartu belakang mengintip 14dp dan mengecil 7%, haptic saat pindah |
| Count-up total | 900ms easeOutExpo, saat muncul, ganti kartu, ganti bulan |
| Batang harian | tumbuh berurutan, 900ms total |
| Antar tab | fade-through 320ms; rute memakai FadeForwards |
| Dok navigasi | pil lime berpindah, ~450ms, kurva `cubic-bezier(.34,1.56,.64,1)`: lebar, warna latar, warna ikon, dan label (fade + geser) bersamaan; ikon tab baru "pop"; haptic ringan; lencana angka berganti dengan skala; dok meluncur turun saat gulir turun, kembali saat naik |
| Detail | sheet `HeroSheetRoute`; nominal terbang (Hero) dari baris ke kartu |
| Tarik-untuk-sinkron | garis tally muncul sesuai tarikan, berulang selagi sinkron |
| Geser baris | buka pilihan kategori, snackbar "Urungkan" |
| Tekan | tombol mengecil ke 96% |
| Gulir | FAB menyusut saat gulir turun, muncul saat naik atau di ujung |
| Kosong | ikon memantul sekali |

Alternatif tanpa geser: chip bank di bawah kartu, dan pilihan kategori di detail.

## 6a. Splash (`lib/core/splash/`)
Satu-satunya pengecualian yang disengaja dari aturan 4 (§1): splash ini untuk dinikmati, bukan menjelaskan perubahan. Tanda Tally jadi alat musik. Hanya saat proses dimulai, selalu gelap (juga di tema terang), tanpa teks petunjuk, suara, atau tombol lewati.

| Waktu (tanpa sentuhan) | Yang terjadi |
|---|---|
| native | empat garis redup `#2C2F36` (`drawable/splash_strings.xml`), tanda 200 dp di tengah |
| 0–0,6 dtk | cahaya lime turun tiap garis berselang 110 ms, memantul sedikit, mengirim riak ke kisi titik |
| 0,6–0,9 | garis miring menyapu dan memetik tiap senar (9 Hz, reda ~0,7 dtk, 7 dp) |
| 0,8–1,2 | "Tally" naik huruf demi huruf |
| 1,4–2,0 | kotak lime tumbuh, garis jadi tinta, terbang ke logo sungguhan (`SplashTarget`), penutup membuka melingkar. Selama terbang kotak bertepi gelap (~3 dp, habis sebelum mendarat) agar tidak melebur dengan kartu lime |

Sentuhan: gesek menarik senar (sampai 28 dp, getar ringan per petikan), titik menjauh dan menyala lime/Mandiri/BNI, ketuk mengirim riak. Selagi jari menempel dan 0,7 dtk sesudahnya keluar ditunda. Jam splash maju per frame (paling banyak 40 ms), jadi frame lambat menjeda, tidak melompati; tanpa sentuhan keluar paling lambat sesudah 3,5 dtk nyata. Splash sistem Android 12+ dibuang tanpa pudar. Aplikasi memuat di bawahnya; animasi masuknya ditahan `CoverScope` sampai penutup hilang.

## 6b. Dok navigasi (`lib/core/floating_dock.dart`)
Dok melayang, bukan bilah penuh: jarak 16dp dari sisi dan 12dp + safe area dari bawah, permukaan `surfaceContainerLow`, garis tipis `outlineVariant`, bayangan lembut. Empat tab (Ringkasan, Transaksi, Perlu dicek, Pengaturan), ikon garis 24dp. Tab aktif melebar menjadi pil `primaryContainer` berisi ikon + label penuh (teks `onPrimaryContainer`); tab lain hanya ikon `onSurfaceVariant`, lebar 56dp, tinggi sentuh 48dp. Lencana "Perlu dicek" memakai `secondary`. Shell memberi layar anak padding bawah seukuran dok (`FloatingDock.reserved` + safe area): FAB duduk di atas dok dan daftar punya ruang akhir. Daftar dengan `padding:` sendiri kehilangan inset otomatis, jadi padding bawahnya wajib ditambah `MediaQuery.paddingOf(context).bottom` (juga di lembar bawah dan layar yang didorong, untuk bilah navigasi HP). Gerak dok tidak dikurangi oleh pengaturan Android (§6). Semantics: tiap tab `role: tab`, `selected`, label lengkap (lencana: "Perlu dicek, 3 belum selesai"); bilah `role: tabBar`.

## 6c. Muat pertama (`lib/core/state_views.dart`)
Selagi data pertama belum datang, di semua layar ber-`LedgerBody`: garis 2dp tak tentu tepat di bawah AppBar (sama dengan garis sinkron; di Ringkasan keduanya tidak pernah tampil bersamaan) dan skeleton. Blok besar skeleton menjadi kartu status (radius 28, `surfaceContainer`, tanda Tally digambar berulang, tidak ikut berdenyut). Waktu dihitung sejak splash hilang; teks berganti dengan pudar silang 250ms.

| Sejak terlihat | Kartu |
|---|---|
| 0–0,8 dtk | blok polos, supaya muat cepat tidak berkedip |
| 0,8 dtk | "Memuat data…" |
| 5 dtk | "Koneksinya lambat. Masih memuat…" |
| 15 dtk | "Belum berhasil juga. Periksa internetmu." + tombol "Coba lagi" (mengulang muat dan tahapannya) |

## 6d. Impor CSV (`lib/features/import/`)
Di Pengaturan > Data, di bawah Ekspor. Satu lembar bawah: pemilih berkas langsung terbuka, lalu "Membaca berkas…", pratinjau (satu kalimat besar "21 transaksi akan ditambahkan", di bawahnya hanya baris yang berlaku), simpan, dan selesai dengan "Batalkan impor". Lembar tidak bisa digeser; selagi menyimpan atau membatalkan juga tidak bisa ditutup. Selagi sinkron berjalan lembar menunggu lalu lanjut sendiri. Hanya berkas ekspor Tally yang diterima; kalimat galat tetap, tanpa teks exception.

## 6e. Tagihan rutin (`lib/features/bills/`)
Untuk orang awam: pilihan sedikit, kata biasa, dan tidak ada apa pun bila tidak ada tagihan atau saran. Di Ringkasan (hanya "Semua" dan bulan berjalan), sebelum Anggaran: satu kalimat sisa bulan ini, paling banyak empat baris (lewat, terdekat, sudah dibayar), lalu satu saran setiap kali ("Ya, ingatkan" / "Bukan", bisa diurungkan). Status selalu berupa kata, warna dan ikon hanya penguat. Nominal selalu "sekitar"; perkiraan dari pembayaran dan jumlah sebulan mulai Rp 10.000 dibulatkan ke Rp 1.000 (isian pengguna tampil persis), dan sehari lagi ditulis "Besok". Kelola ada di Pengaturan > Tagihan rutin; "Tandai sudah dibayar" tidak membuat transaksi. Aturan deteksi dan jatuh tempo ada di `lib/data/bills.dart`. Pengingat dikirim sinkron latar, 08.00–21.00 WIB, sekali per jatuh tempo; layar kunci tanpa nama dan nominal.

## 6f. Panduan memulai (`lib/features/guide/`)
Untuk orang yang sama sekali tidak teknis, sendirian saat pertama masuk. Layar penuh, empat halaman, satu gagasan per halaman: email bank, peringatan Google, izin Gmail, sinkron otomatis. Judul besar, teks 16, tombol utama tetap di bawah, penunjuk halaman di atas, "Lewati" selalu ada, Kembali mundur satu halaman. Gambar layar Google hanya bagan berwarna token Tally dengan angka 1 dan 2, tanpa logo dan bukan tiruan; labelnya mengikuti bahasa HP, gambarnya dilewati TalkBack dan kalimat di bawahnya menyebut hal yang sama. Terbuka sendiri sekali per akun per HP, hanya untuk akun kosong yang belum pernah sinkron dan belum mengizinkan Gmail; selalu bisa dibuka lagi dari Pengaturan > Sinkronisasi dan dari keadaan kosong. Masuk dengan akun belum terdaftar langsung membuka Daftar dengan satu kalimat tenang.

## 6g. Versi baru dan Tentang Tally
Kartu kabar di Ringkasan satu keluarga dengan `SyncWarning` (surfaceContainerLow, radius 24, ikon secondary). Paling banyak satu kartu sekaligus, urutannya: peringatan sinkron, versi baru, tawaran sinkron otomatis. Isinya "Tally X sudah ada", paling banyak tiga catatan, "Cara memperbarui" (membuka halaman situs, tidak pernah mengunduh) dan "Nanti saja" (7 hari, atau sampai ada build lebih baru). Panel "Tentang Tally" paling bawah di Pengaturan: versi, "Periksa versi baru" dengan jawaban di tempat, dan "Kebijakan privasi". Kegagalan pemeriksaan otomatis tidak pernah ditampilkan.

## 7. Aksesibilitas
Kontras teks ≥ 4.5:1 di kedua tema, ikuti ukuran huruf sistem, status tidak hanya warna (panah + teks), nominal punya label Semantics nilai akhir (bukan nilai yang sedang menghitung). Format Rupiah `Rp 1.234.567` di kedua bahasa, tanggal mengikuti bahasa aplikasi (§8).

## 8. Bahasa (`lib/core/language.dart`)
Indonesia (bawaan) atau Inggris, dipilih di Pengaturan (panel sesudah Akun) dan di kanan atas layar Masuk/Daftar (dua tombol teks ≥ 48dp; turun ke baris sendiri bila huruf besar). Berganti seketika tanpa kehilangan isian atau posisi layar.

- Teks ditulis `tr('Indonesia', 'English')` di tempat pakainya. Jangan simpan hasil `tr` di `const`, `final` statis, atau `late final`: pakai getter.
- Bahasa Inggris: sederhana, pendek, sentence case, tanpa tanda seru dan em dash. Istilah tetap: Overview, Transactions, To review, Settings, Recurring bills, Budget, Money in/out, Amount.
- Tanggal Inggris "Tue, 15 Dec"; angka Rupiah tetap berpemisah Indonesia, singkatannya "Rp 850K" / "Rp 5,5M".
- Kategori bawaan yang belum diganti namanya tampil dalam bahasa Inggris (`Category.label`); basis data tidak diubah. CSV mengikuti bahasa dan impor menerima keduanya.
- Nama tombol di layar Google dan menu HP mengikuti bahasa HP.
- Penjaga: `test/core/language_guard_test.dart` dan `test/features/english_screens_test.dart`.
