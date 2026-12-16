/// Panjang maksimum kolom teks; harus sama dengan CHECK di migrasi 0500.
const maxMerchant = 200;
const maxNote = 500;
const maxReferenceNo = 100;
const maxForeignAmount = 50;
const maxAlias = 100;
const maxRulePattern = 100;
const maxSubject = 300;
const maxSender = 200;

/// Potong per code point, sama dengan `length()` Postgres.
String? clip(String? s, int max) => s == null || s.runes.length <= max
    ? s
    : String.fromCharCodes(s.runes.take(max));
