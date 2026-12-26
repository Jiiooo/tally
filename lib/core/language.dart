import 'package:shared_preferences/shared_preferences.dart';

/// Bahasa aplikasi. Indonesia bawaan: pengguna lama tidak melihat perubahan.
enum AppLanguage { id, en }

/// Kunci SharedPreferences, per perangkat: tidak ikut terhapus saat keluar akun.
const languageKey = 'app_language';

/// Bahasa yang sedang dipakai di isolate ini.
AppLanguage appLanguage = AppLanguage.id;

bool get isEnglish => appLanguage == AppLanguage.en;

/// Teks sesuai bahasa sekarang. Keduanya ditulis di tempat pemakaian, jadi
/// terjemahan yang terlewat tidak bisa lolos kompilasi.
String tr(String id, String en) => isEnglish ? en : id;

/// Menjalankan [read] seolah bahasanya [language]. Hanya untuk kode sinkron.
T inLanguage<T>(AppLanguage language, T Function() read) {
  final current = appLanguage;
  appLanguage = language;
  try {
    return read();
  } finally {
    appLanguage = current;
  }
}

/// "1 transaction", "3 transactions". Hanya untuk teks bahasa Inggris.
String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';

/// 1st, 2nd, 3rd, 4th, 11th, 21st. Hanya untuk teks bahasa Inggris.
String ordinal(int n) {
  final suffix = n % 100 >= 11 && n % 100 <= 13
      ? 'th'
      : switch (n % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' };
  return '$n$suffix';
}

/// Locale `intl` untuk tanggal. Angka rupiah tidak memakainya.
String get dateLocale => isEnglish ? 'en' : 'id_ID';

AppLanguage parseLanguage(String? name) => AppLanguage.values.asNameMap()[name] ?? AppLanguage.id;

/// Baca pilihan tersimpan dari disk. Untuk isolate latar, yang tidak tahu
/// pilihan diganti di aplikasi.
Future<void> loadSavedLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  appLanguage = parseLanguage(prefs.getString(languageKey));
}
