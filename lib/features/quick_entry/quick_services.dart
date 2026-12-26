import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../quick_entry/ocr_rows.dart';
import '../../core/language.dart';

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

/// Halaman pengaturan Android yang berhasil dibuka oleh `MainActivity`.
enum VoiceSettingsPage { voiceInput, settings, none }

const voiceSettingsChannel = MethodChannel('tally/voice_settings');

/// Membuka pengaturan masukan suara, atau Pengaturan umum bila halaman itu tidak ada.
Future<VoiceSettingsPage> openVoiceSettings() async {
  try {
    return switch (await voiceSettingsChannel.invokeMethod<String>('open')) {
      'voice_input' => VoiceSettingsPage.voiceInput,
      'settings' => VoiceSettingsPage.settings,
      _ => VoiceSettingsPage.none,
    };
  } on PlatformException catch (e) {
    debugPrint('voice settings: ${e.code}');
    return VoiceSettingsPage.none;
  } on MissingPluginException {
    return VoiceSettingsPage.none;
  }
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

/// Android lama memakai kode bahasa "in" untuk Indonesia. Hanya bagian bahasa dari
/// [localeId] yang dilihat, jadi "en_IN" (negara India) tidak cocok.
bool isIndonesian(String localeId) {
  final language = localeId.split(RegExp('[-_]')).first.toLowerCase();
  return language == 'id' || language == 'in';
}

/// Locale untuk `listen`; plugin mengubah "id_ID" menjadi tag "id-ID".
///
/// Bila bahasa sistem juga Indonesia, plugin (7.5.0) memakai ulang intent yang dibuat
/// tanpa EXTRA_PREFER_OFFLINE karena tagnya sama persis. Tag BCP 47 tidak peka huruf
/// besar/kecil, jadi "id_id" tetap Indonesia tetapi memaksa intent offline yang baru.
///
/// [english]: aplikasi berbahasa Inggris, jadi mendengarkan "en_US" dengan
/// siasat yang sama.
String listenLocaleId(String systemLocale, {bool english = false}) {
  if (!english) return isIndonesian(systemLocale) ? 'id_id' : 'id_ID';
  final language = systemLocale.split(RegExp('[-_]')).first.toLowerCase();
  return language == 'en' ? 'en_us' : 'en_US';
}

enum SpeechIssue { unavailable, noPermission, noOffline }

/// Pengenal suara, dibungkus agar bisa diganti di tes.
abstract class SpeechPort {
  /// null bila siap; selain itu alasannya. [onStopped] dipanggil saat pengenal berhenti
  /// merekam, dengan atau tanpa hasil; kesalahan bisa menyusul sesudahnya.
  Future<SpeechIssue?> prepare({
    required void Function(String message, bool permanent) onError,
    required void Function() onStopped,
  });
  Future<void> listen({required void Function(String words, bool isFinal) onResult});
  Future<void> stop();
  Future<void> cancel();
}

class DeviceSpeech implements SpeechPort {
  DeviceSpeech({SpeechToText? stt, String Function()? systemLocale})
    : _stt = stt ?? SpeechToText(),
      _systemLocale = systemLocale ?? _deviceLocale;

  final SpeechToText _stt;
  final String Function() _systemLocale;

  static String _deviceLocale() => ui.PlatformDispatcher.instance.locale.toLanguageTag();

  // Sengaja tidak memeriksa daftar locales(): di Android 12 ke bawah isinya bisa hanya
  // bahasa sistem, di 13 ke atas hanya bahasa yang belum diunduh dan panggilannya bisa
  // tak pernah dijawab. Mencoba mendengarkan memberi kesalahan yang sebenarnya.
  @override
  Future<SpeechIssue?> prepare({
    required void Function(String, bool) onError,
    required void Function() onStopped,
  }) async {
    void error(SpeechRecognitionError e) => onError(e.errorMsg, e.permanent);
    void status(String s) {
      if (s == SpeechToText.notListeningStatus || s == SpeechToText.doneStatus) onStopped();
    }

    final bool ok;
    try {
      ok = await _stt.initialize(onError: error, onStatus: status);
    } on PlatformException catch (e) {
      debugPrint('speech initialize: ${e.code}');
      return SpeechIssue.unavailable;
    }
    // initialize hanya memasang pendengar pada panggilan sukses pertama; tanpa ini
    // kesalahan di sesi berikutnya dikirim ke layar yang sudah ditutup.
    _stt.errorListener = error;
    _stt.statusListener = status;
    if (!ok) return await _stt.hasPermission ? SpeechIssue.unavailable : SpeechIssue.noPermission;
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
      localeId: listenLocaleId(_systemLocale(), english: isEnglish),
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
    ),
  );

  @override
  Future<void> stop() => _stt.stop();

  @override
  Future<void> cancel() => _stt.cancel();
}
