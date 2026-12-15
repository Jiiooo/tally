# DESIGN — Expense Tracker (Android, Material 3)

Mode: **Operate** (alat harian, dibuka sekilas). Keunggulan = keterbacaan angka, kecepatan scan, detail presisi — bukan dekorasi.

> Catatan proses: `ui-ux-pro-max --design-system` mengembalikan rekomendasi generik (glassmorphism biru + font tulisan tangan, berorientasi landing page) yang tidak cocok untuk app pencatat pengeluaran; hanya dipakai untuk checklist (kontras 4.5:1, target sentuh ≥48dp, tanpa emoji sebagai ikon, reduced motion). Arah visual di bawah adalah keputusan sendiri dengan acuan `impeccable`/`frontend-design`: hindari template "biru-fintech + kartu gradasi + glass".

## 1. Arah visual: "Buku Kas"

Metafora buku kas / struk kertas yang dirapikan: latar kertas hangat, tinta hijau-pinus sebagai warna merek, satu aksen terakota untuk uang keluar. Angka adalah tokoh utama (besar, tabular, rapat). Tidak ada gradasi, tidak ada blur, tidak ada bayangan besar; kedalaman lewat tonal surface + garis tipis (hairline) seperti garis buku.

Prinsip:
1. **Angka dulu.** Nominal selalu elemen terbesar di kartunya; Rupiah ditulis `Rp` kecil + angka besar, tabular figures.
2. **Satu aksen.** Terakota = pengeluaran/perhatian. Pinus = merek/aksi utama. Sisanya netral hangat.
3. **Hairline, bukan kotak.** Daftar dipisah garis 1dp & grup per hari, bukan kartu bertumpuk.
4. **Tenang saat kosong.** Empty state informatif dengan satu aksi, bukan ilustrasi lucu.

## 2. Warna (ColorScheme M3, seed manual — jangan `fromSeed` mentah)

### Terang
| Token | Hex | Pakai |
|---|---|---|
| primary | `#14574A` | tombol utama, FAB, nav aktif |
| onPrimary | `#FFFFFF` | |
| primaryContainer | `#CFE8DF` | chip terpilih, indikator nav |
| onPrimaryContainer | `#06201A` | |
| secondary (aksen uang keluar) | `#B8472A` | nominal pengeluaran penting, bar grafik hari ini |
| onSecondary | `#FFFFFF` | |
| secondaryContainer | `#F6DDD3` | badge "perlu dicek" |
| onSecondaryContainer | `#3A1308` | |
| surface (kertas) | `#FAF7F2` | latar layar |
| surfaceContainerLow | `#F3EFE7` | kartu ringkasan |
| surfaceContainer | `#EDE8DE` | chip tidak terpilih, input |
| onSurface (tinta) | `#1C1B18` | teks utama |
| onSurfaceVariant | `#5E5A52` | teks sekunder (4.5:1 di surface) |
| outlineVariant | `#D9D3C6` | hairline |
| error | `#B3261E` | error teknis (beda dari terakota) |

### Gelap (bukan hitam murni; kertas malam)
| Token | Hex |
|---|---|
| primary | `#8FD0BC` |
| onPrimary | `#00382E` |
| primaryContainer | `#1F4A3F` |
| onPrimaryContainer | `#CFE8DF` |
| secondary | `#F0A58C` |
| onSecondary | `#4A1A0B` |
| secondaryContainer | `#6B2C18` |
| surface | `#16150F` |
| surfaceContainerLow | `#1E1D16` |
| surfaceContainer | `#26251D` |
| onSurface | `#ECE8DE` |
| onSurfaceVariant | `#B5B0A3` |
| outlineVariant | `#3A382E` |
| error | `#F2B8B5` |

Warna kategori (untuk titik/ikon chip & grafik, 8 kategori default, tersedia terang/gelap dengan kecerahan disesuaikan; jangan andalkan warna saja — selalu sertakan ikon + label):
Makan & Minum `#D9822B`, Transportasi `#3B7EA1`, Belanja `#8E5BA8`, Tagihan & Pulsa `#5B8C3A`, Transfer `#6B7B8C`, Hiburan `#C74375`, Langganan `#2F9E9E`, Lainnya `#8A8578`.

Warna bank (hanya sebagai penanda kecil/monogram, bukan logo resmi): Mandiri `#1F5FA8`, BNI `#E5762B`, blu `#1E5BFF`, Jago `#F2B705`.

## 3. Tipografi

- **Angka & judul besar:** *Bricolage Grotesque* (w600–700) — karakter hangat, bukan Inter/Roboto. `fontFeatures: tabular figures` untuk semua nominal.
- **UI & teks:** *Plus Jakarta Sans* (w400/500/600) — bagus untuk teks Indonesia, terbaca di ukuran kecil.
- Dimuat lewat paket `google_fonts` (fallback ke font sistem bila offline; bundel aset font bisa menyusul di M5).

| Peran | Font | Ukuran/line | Berat |
|---|---|---|---|
| displayAmount (total bulan) | Bricolage | 44/48 | 700, tracking −0.5 |
| headlineAmount (nominal detail) | Bricolage | 32/38 | 600 |
| titleLarge (judul layar) | Plus Jakarta | 22/28 | 600 |
| titleMedium (merchant) | Plus Jakarta | 16/22 | 600 |
| bodyMedium | Plus Jakarta | 14/20 | 400 |
| labelMedium (meta, chip) | Plus Jakarta | 12/16 | 500, tracking +0.2 |
| amountRow (nominal di daftar) | Bricolage | 16/22 | 600, tabular |

Minimum teks 12sp; hormati text scale sistem (uji 1.3×, tidak boleh terpotong pada nominal — pakai `FittedBox` hanya di kartu total).

## 4. Spacing, bentuk, elevasi

- Skala 4dp: `4 · 8 · 12 · 16 · 24 · 32 · 48`. Margin layar 16dp. Jarak antar-seksi 24dp.
- Target sentuh ≥ 48×48dp. Baris transaksi tinggi min 64dp.
- Radius: kartu 20dp, chip 12dp (bukan pil penuh), tombol 14dp, bottom sheet 28dp atas. Input 14dp.
- Elevasi: 0 hampir di mana-mana; pemisah = hairline `outlineVariant` 1dp. Hanya FAB & bottom sheet memakai tonal elevation M3.
- Gerak: 150–250ms, easing `easeOutCubic` masuk / lebih cepat keluar; angka total menghitung naik ≤400ms; hormati `MediaQuery.disableAnimations`.

## 5. Komponen kunci

**Kartu ringkasan bulan ini** (surfaceContainerLow, radius 20, padding 20)
```
BULAN INI · DESEMBER 2026                 (labelMedium, onSurfaceVariant, caps)
Rp 3.482.500                               (displayAmount; "Rp" 18sp, tidak tabular-besar)
▲ 12% lebih tinggi dari November           (secondary bila naik, primary bila turun; + ikon panah)
────────────────────────────────────────  (bar tersegmentasi proporsi kategori, tinggi 8dp, jeda 2dp)
● Makan 38%   ● Transport 21%   ● Belanja 17%
```
**Item transaksi** (tanpa kartu; hairline di bawah; tinggi 64+)
```
[ikon kategori 40dp, bg = warna kategori 14% opasitas]  Warung Bu Tini            Rp 37.000
                                                         QRIS · Mandiri · 19:07   (label)
```
Nominal rata kanan, tabular. Badge kecil "Perlu dicek" (secondaryContainer) bila kategori kosong. Transfer menampilkan biaya sebagai baris label "+ biaya Rp 2.500".
Header grup hari: `Hari ini · Sel, 15 Des` kiri, total hari kanan, labelMedium sticky.

**Chip kategori** (FilterChip M3, radius 12, tinggi 40; ikon 18dp + label). Terpilih: primaryContainer + centang; tidak terpilih: surfaceContainer, tanpa border. Baris chip scroll horizontal dengan fade tepi.

**Empty state**: ikon garis 48dp (outline, bukan ilustrasi), judul titleMedium, satu kalimat penjelas bodyMedium onSurfaceVariant, satu tombol tonal. Contoh Transaksi kosong: "Belum ada transaksi" / "Hubungkan Gmail agar pengeluaran dari m-banking tercatat otomatis." / [Hubungkan Gmail].

**Nav bawah**: NavigationBar M3, 4 tujuan (Ringkasan, Transaksi, Perlu dicek [badge angka], Pengaturan). Tambah manual = FAB di Ringkasan & Transaksi (bukan tab). Label selalu tampil.

**Tombol**: FilledButton (pinus) aksi utama; FilledButton.tonal sekunder; TextButton tersier. Satu aksi utama per layar. Tombol Google: tombol outline netral dengan logo "G" ikon (bukan aset berhak cipta tambahan; pakai ikon sederhana) sesuai pedoman branding Google.

**Grafik harian** (fl_chart): bar vertikal tipis (radius 4), hari ini = secondary, lainnya = primaryContainer (kontras dengan surface ≥3:1 via outline); tanpa grid vertikal, 3 garis horizontal hairline; sentuh bar → tooltip nominal; sumbu hanya 1, 8, 15, 22, 29. Sediakan ringkasan teks untuk aksesibilitas.

## 6. Wireframe teks (7 layar)

### 1. Login
```
┌──────────────────────────┐
│                          │
│  Buku Kas                │  logo teks Bricolage 28 (tanpa ikon generik)
│  Catat pengeluaran       │
│  non-tunai otomatis      │  headline 32, 2 baris
│  dari email m-banking.   │
│                          │
│  ▢ Livin'  ▢ wondr       │  4 monogram bank kecil (info, bukan tombol)
│  ▢ blu     ▢ Jago        │
│                          │
│ [ G  Masuk dengan Google]│  tombol lebar penuh, 56dp
│  Email dibaca di HP-mu.  │
│  Tidak disimpan di server│  label, onSurfaceVariant (janji privasi)
└──────────────────────────┘
```
### 2. Onboarding (3 langkah, stepper teks "1/3")
```
1/3  Izinkan akses Gmail
     Hanya-baca. Token tetap di perangkat. [Izinkan]   [Nanti]
2/3  Pilih bank   ☑ Livin' Mandiri ☑ wondr BNI ☑ blu ☐ Jago (catatan: belum ada contoh email)
3/3  Sync pertama · 90 hari terakhir  ▓▓▓▓░░ 62%  "Menemukan 41 transaksi"  [Selesai]
```
### 3. Ringkasan (Dashboard)
```
Desember 2026 ▾                          [↻ sync]
┌ Kartu ringkasan (lihat §5) ┐
Pengeluaran harian   (bar chart 31 hari)
Kategori teratas     (3 baris: ikon, nama, bar tipis, nominal)
Transaksi terbaru    (5 item) [Lihat semua]
                                        (FAB +)
[Ringkasan][Transaksi][Perlu dicek ②][Pengaturan]
```
### 4. Transaksi
```
Transaksi                       🔍  ⚙filter
[Semua][Makan][Transport][Belanja] →   (chip kategori)
Bank: Semua ▾   Bulan: Des 2026 ▾
Hari ini · Sel 15 Des             Rp 184.000
 item… item…
Kemarin · Sen 14 Des              Rp 47.500
 item…
Detail (bottom sheet penuh): nominal besar, merchant, tanggal/jam, bank+jenis, no. referensi,
 [Kategori ▾] [Catatan…] [Simpan]  — tombol "Buat aturan untuk merchant ini" (switch)
```
### 5. Perlu dicek
```
Perlu dicek (3)
"Email ini belum bisa dibaca otomatis."
┌ Transfer Berhasil · Livin' · 15 Des 19:07 ┐
│ [Isi manual]            [Abaikan]          │
└────────────────────────────────────────────┘
Kosong: ikon centang, "Semuanya beres" / "Tidak ada email yang perlu dicek."
```
### 6. Tambah manual (bottom sheet penuh)
```
Tambah pengeluaran                         ✕
Rp [ 0            ]   (input angka besar, keypad numerik)
Merchant / penerima  [__________]
Kategori  (chip scroll)
Bank [Tunai-lain ▾]  Jenis [Lainnya ▾]
Tanggal [15 Des 2026]  Jam [19:07]
Catatan (opsional)
[ Simpan ]  (disabled sampai nominal > 0)
```
### 7. Pengaturan
```
Akun            saya… (avatar)  [Keluar]
Gmail           Terhubung ✓ · Sync terakhir 2 jam lalu   [Sync sekarang] [Cabut akses]
Bank aktif      switch ×4  (Jago: "menunggu contoh email")
Kategori        Kelola kategori ›
Aturan merchant Kelola ›
Tampilan        Tema: Sistem / Terang / Gelap
Tentang         versi, privasi
```

## 7. Aksesibilitas & kualitas (checklist)
- Kontras teks ≥ 4.5:1 terang & gelap (nilai di atas dipilih dengan itu); status tidak hanya warna (panah/ikon + teks).
- `Semantics` untuk nominal ("tiga puluh tujuh ribu rupiah" via label Rupiah lengkap), badge nav, grafik.
- Tema gelap = skema terpisah, bukan inversi.
- Format: Rupiah `Rp 1.234.567` (tanpa desimal bila `,00`), tanggal Indonesia ("15 Des 2026"), locale `id_ID`.
- Hindari: gradasi, glass/blur, ikon emoji, kartu di dalam kartu, side-stripe border, teks abu di atas abu.
