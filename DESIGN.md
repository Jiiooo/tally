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
| surfaceContainerLow | `#1C1E23` | `#FFFFFF` | panel, sheet, nav |
| surfaceContainer | `#23262C` | `#E8EBE3` | input, chip |
| onSurface | `#F2F2F2` | `#15171A` | teks |
| onSurfaceVariant | `#9BA0AA` | `#545A63` | teks sekunder |
| primaryContainer / on | `#C8F560` / `#14170A` | sama | tombol utama, FAB, nav aktif |
| primary (teks aksen) | `#C8F560` | `#456000` | tautan, grafik "Semua" |
| secondary | `#FF9466` | `#AD3F14` | perhatian |

Teks sekunder sengaja `#9BA0AA`, bukan `#8A8F98` dari brief, agar tetap ≥ 4.5:1 di atas input/chip.

**Kartu bank** (`lib/core/bank_style.dart`, bukan warna/logo resmi): Semua lime, Mandiri `#2456E0` (teks putih), BNI `#FF7A45` (teks gelap), blu netral (`#E6E8EC` di gelap, `#23262C` di terang), Jago `#F2B705` (hanya muncul bila ada transaksinya). Semua pasangan teks/latar ≥ 4.5:1. Warna kategori dari database, diterangkan di tema gelap; selalu disertai ikon + label.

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
Radius: kartu 28, panel 24, tombol 18, FAB 20, input/chip filter 16, chip kategori 12. Margin layar 16. Target sentuh ≥ 48dp. Daftar transaksi tanpa garis dan tanpa kartu (dipisah header hari).

## 6. Gerak
**Keputusan pengguna: animasi TIDAK dikurangi walau Android diatur "hapus/kurangi animasi".** Kode tidak membaca `MediaQuery.disableAnimations`/`accessibleNavigation` untuk mematikan animasi; `TallyBinding.disableAnimations => false` (`lib/core/motion.dart`) dan controller memakai `AnimationBehavior.preserve`. Ini bertentangan dengan panduan Android dan aksesibilitas umum; disengaja.

| Gerak | Rincian |
|---|---|
| Tumpukan kartu | pegas (stiffness 320, damping 0.78), kartu belakang mengintip 14dp dan mengecil 7%, haptic saat pindah |
| Count-up total | 900ms easeOutExpo, saat muncul, ganti kartu, ganti bulan |
| Batang harian | tumbuh berurutan, 900ms total |
| Antar tab | fade-through 320ms; rute memakai FadeForwards |
| Detail | sheet `HeroSheetRoute`; nominal terbang (Hero) dari baris ke kartu |
| Tarik-untuk-sinkron | garis tally muncul sesuai tarikan, berulang selagi sinkron |
| Geser baris | buka pilihan kategori, snackbar "Urungkan" |
| Tekan | tombol mengecil ke 96% |
| Gulir | FAB menyusut saat gulir turun, muncul saat naik atau di ujung |
| Kosong | ikon memantul sekali |

Alternatif tanpa geser: chip bank di bawah kartu, dan pilihan kategori di detail.

## 7. Aksesibilitas
Kontras teks ≥ 4.5:1 di kedua tema, ikuti ukuran huruf sistem, status tidak hanya warna (panah + teks), nominal punya label Semantics nilai akhir (bukan nilai yang sedang menghitung). Format Rupiah `Rp 1.234.567`, tanggal Indonesia.
