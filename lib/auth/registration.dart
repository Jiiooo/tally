/// Akun yang dibuat sebelum ini berasal dari versi tanpa alur Daftar.
final legacyAccountCutoff = DateTime.utc(2026, 12, 17);

/// Tampil di layar Daftar, yang dibuka sendiri untuk akun yang belum dikenal.
const notRegisteredMessage = 'Akun ini belum terdaftar. Daftar dulu di sini, sekali saja.';
const alreadyRegisteredMessage = 'Akunmu sudah terdaftar. Tinggal ketuk Masuk dengan Google.';
const registrationKey = 'registration_complete';

/// Terdaftar = sudah ditandai, atau akun lama yang sudah punya data.
///
/// Data saja tidak cukup: trigger database mengisi `categories` dan
/// `sync_state` begitu akun Google baru dibuat, jadi dibatasi juga oleh
/// tanggal pembuatan akun.
Future<bool> isRegistered({
  required Map<String, dynamic>? metadata,
  required DateTime createdAt,
  required Future<bool> Function() hasData,
}) async {
  if (metadata?[registrationKey] == true) return true;
  return createdAt.isBefore(legacyAccountCutoff) && await hasData();
}
