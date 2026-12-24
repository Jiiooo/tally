/// Panjang maksimum kolom teks; harus sama dengan CHECK di migrasi 0500.
const maxMerchant = 200;
const maxNote = 500;
const maxReferenceNo = 100;
const maxForeignAmount = 50;
const maxRulePattern = 100;
const maxSubject = 300;
const maxSender = 200;

/// Panjang nama kategori di aplikasi (database mengizinkan 50).
const maxCategoryName = 30;

/// Nominal anggaran terbesar; sama dengan CHECK di migrasi anggaran.
const maxBudget = 100000000000.0;

/// Panjang nama tagihan; sama dengan CHECK di migrasi tagihan.
const maxBillName = 60;

/// Potong per code point, sama dengan `length()` Postgres.
String? clip(String? s, int max) => s == null || s.runes.length <= max
    ? s
    : String.fromCharCodes(s.runes.take(max));
