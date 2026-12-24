import 'package:flutter/services.dart';

/// Kanal ke `TallyFilesPlugin`.
class TallyFiles {
  static const channel = MethodChannel('tally/files');

  /// Membuka pemilih berkas Android lalu menulis [bytes] ke tempat yang dipilih.
  /// false bila dibatalkan. Melempar [PlatformException] berkode `busy`,
  /// `no_picker`, atau `write_failed`.
  static Future<bool> save({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) async =>
      await channel.invokeMethod<bool>('save', {
        'name': name,
        'mimeType': mimeType,
        'bytes': bytes,
      }) ??
      false;

  /// Membuka pemilih berkas Android dan mengembalikan isinya; null bila
  /// dibatalkan. Melempar [PlatformException] berkode `busy`, `no_picker`,
  /// `too_large` (di atas 5 MB), atau `read_failed`.
  static Future<Uint8List?> open() => channel.invokeMethod<Uint8List>('open');
}
