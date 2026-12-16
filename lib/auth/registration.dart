/// Akun yang dibuat sebelum ini berasal dari versi tanpa alur Daftar.
final legacyAccountCutoff = DateTime.utc(2026, 12, 17);

const notRegisteredMessage = 'Akun belum terdaftar, silakan Daftar';
const alreadyRegisteredMessage = 'Akun sudah terdaftar, silakan Masuk';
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
