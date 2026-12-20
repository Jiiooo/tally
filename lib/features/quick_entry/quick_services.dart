import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../quick_entry/ocr_rows.dart';

enum PhotoSource { camera, gallery }

/// Pintu ke kamera/galeri, OCR, dan pengenal suara. Semuanya berjalan di perangkat;
/// tidak ada gambar atau audio yang dikirim ke server Tally. Tes menggantinya.
class QuickServices {
  QuickServices({this.pickPhoto = _pickPhoto, this.recognize = _recognize, SpeechPort? speech})
    : speech = speech ?? DeviceSpeech();

  /// Jalur berkas foto, atau null bila dibatalkan. Melempar bila izin ditolak.
  final Future<String?> Function(PhotoSource source) pickPhoto;

  /// Teks struk dari berkas foto.
  final Future<String> Function(String path) recognize;
  final SpeechPort speech;

  /// Dipasang tes; produksi memakai implementasi perangkat.
  @visibleForTesting
  static QuickServices? override;
  static QuickServices get current => override ??= QuickServices();
}

/// Foto sementara dihapus segera setelah dibaca.
Future<void> deleteQuietly(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}

Future<String?> _pickPhoto(PhotoSource source) async {
  final file = await ImagePicker().pickImage(
    source: source == PhotoSource.camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 2400,
    imageQuality: 92,
  );
  return file?.path;
}

/// ML Kit salah membaca teks kecil (mis. "Coklat" menjadi "oklat" pada gambar 800 px);
/// gambar yang lebih sempit dari [_minOcrWidth] diperbesar dulu. Foto kamera sudah jauh
/// di atas batas ini. Mengembalikan jalur berkas sementara bila diperbesar, atau null.
const _minOcrWidth = 1400;

Future<String?> _upscaledCopy(String path) async {
  try {
    final bytes = await File(path).readAsBytes();
    final probe = await ui.instantiateImageCodec(bytes);
    final width = (await probe.getNextFrame()).image.width;
    probe.dispose();
    if (width >= _minOcrWidth) return null;
    final target = (width * 2).clamp(_minOcrWidth, 2400);
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: target);
    final image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    codec.dispose();
    if (png == null) return null;
    final out = '$path.ocr.png';
    await File(out).writeAsBytes(png.buffer.asUint8List());
    return out;
  } catch (_) {
    return null;
  }
}

Future<String> _recognize(String path) async {
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  final copy = await _upscaledCopy(path);
  try {
    final result = await recognizer.processImage(InputImage.fromFilePath(copy ?? path));
    return rowsText([
      for (final b in result.blocks)
        for (final l in b.lines)
          OcrLine(
            l.text,
            top: l.boundingBox.top.toDouble(),
            bottom: l.boundingBox.bottom.toDouble(),
            left: l.boundingBox.left.toDouble(),
          ),
    ]);
  } finally {
    await recognizer.close();
    if (copy != null) await deleteQuietly(copy);
  }
}

enum SpeechIssue { unavailable, noPermission, noIndonesian, noOffline }

/// Pengenal suara, dibungkus agar bisa diganti di tes.
abstract class SpeechPort {
  /// null bila siap; selain itu alasannya.
  Future<SpeechIssue?> prepare({required void Function(String message, bool permanent) onError});
  Future<void> listen({required void Function(String words, bool isFinal) onResult});
  Future<void> stop();
  Future<void> cancel();
}

class DeviceSpeech implements SpeechPort {
  final _stt = SpeechToText();
  static const _locale = 'id_ID';

  @override
  Future<SpeechIssue?> prepare({required void Function(String, bool) onError}) async {
    final ok = await _stt.initialize(
      onError: (SpeechRecognitionError e) => onError(e.errorMsg, e.permanent),
    );
    if (!ok) return await _stt.hasPermission ? SpeechIssue.unavailable : SpeechIssue.noPermission;
    final locales = await _stt.locales();
    if (!locales.any((l) => l.localeId.replaceAll('-', '_').toLowerCase() == 'id_id')) {
      return SpeechIssue.noIndonesian;
    }
    return null;
  }

  @override
  Future<void> listen({required void Function(String, bool) onResult}) => _stt.listen(
    onResult: (SpeechRecognitionResult r) => onResult(r.recognizedWords, r.finalResult),
    // Hanya di perangkat: audio tidak boleh dikirim ke server pengenal suara.
    listenOptions: SpeechListenOptions(
      onDevice: true,
      partialResults: true,
      listenMode: ListenMode.dictation,
      localeId: _locale,
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
    ),
  );

  @override
  Future<void> stop() => _stt.stop();

  @override
  Future<void> cancel() => _stt.cancel();
}
