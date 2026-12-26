import '../../core/language.dart';

import 'dart:convert';

const updateSite = 'https://jiiooo.github.io/tally-site/';
const versionUrl = '${updateSite}version.json';
const privacyUrl = '${updateSite}privacy.html';

const maxUpdateBytes = 16 * 1024;
const checkEvery = Duration(hours: 24);
const snoozeUpdateFor = Duration(days: 7);

/// Isi `version.json` yang sudah disaring.
class UpdateInfo {
  const UpdateInfo({required this.build, required this.version, required this.notes, this.notesEn, this.page});

  final int build;
  final String version;
  final List<String> notes;

  /// `catatan_en`, opsional; null bila tidak ada atau bentuknya salah.
  final List<String>? notesEn;

  /// Catatan sesuai bahasa; bahasa Inggris jatuh ke [notes] bila perlu.
  List<String> get localizedNotes => isEnglish && (notesEn?.isNotEmpty ?? false) ? notesEn! : notes;

  /// Halaman cara memperbarui; null bila alamatnya tidak lolos [isSitePage].
  final String? page;
}

/// Isinya tidak dipercaya: satu bidang salah tipe atau di luar batas membatalkan
/// semuanya, kecuali alamat halaman yang hanya menghilangkan tombolnya.
UpdateInfo? parseUpdate(List<int> bytes) {
  if (bytes.length > maxUpdateBytes) return null;
  try {
    final json = jsonDecode(utf8.decode(bytes));
    if (json
        case {
          'build': final int build,
          'versi': final String version,
          'catatan': final List<Object?> raw,
        }
        when build >= 1 &&
            build <= 999999 &&
            version.length <= 20 &&
            RegExp(r'^\d+(\.\d+){1,2}$').hasMatch(version) &&
            raw.every((n) => n is String)) {
      final page = json['halaman'];
      return UpdateInfo(
        build: build,
        version: version,
        notes: _notes(raw),
        notesEn: switch (json['catatan_en']) {
          final List<Object?> en when en.every((n) => n is String) => _notes(en),
          _ => null,
        },
        page: page is String && isSitePage(page) ? page : null,
      );
    }
  } catch (_) {
    // Bukan UTF-8 atau bukan JSON.
  }
  return null;
}

List<String> _notes(List<Object?> raw) =>
    raw.cast<String>().map(_clean).where((n) => n.isNotEmpty).take(3).toList();

/// Karakter kendali, pemisah baris, dan pembalik arah tulisan dibuang.
bool _hidden(int c) =>
    c < 0x20 ||
    (c >= 0x7f && c <= 0x9f) ||
    c == 0x061c ||
    (c >= 0x200b && c <= 0x200f) ||
    (c >= 0x2028 && c <= 0x202e) ||
    (c >= 0x2066 && c <= 0x2069) ||
    c == 0xfeff;

String _clean(String note) =>
    String.fromCharCodes(String.fromCharCodes(note.runes.where((c) => !_hidden(c)))
            .trim()
            .runes
            .take(120))
        .trim();

/// Hanya halaman di situs Tally. Aturan yang sama ditegakkan lagi di Kotlin.
bool isSitePage(String url) {
  if (!url.startsWith(updateSite) || url.contains('..')) return false;
  if (url.codeUnits.any((c) => c <= 0x20 || c > 0x7e || c == 0x25 /* % */ || c == 0x5c /* \ */)) {
    return false;
  }
  final uri = Uri.tryParse(url);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host == 'jiiooo.github.io' &&
      !uri.hasPort &&
      uri.userInfo.isEmpty &&
      uri.path.startsWith('/tally-site/');
}

/// Paling banyak sekali per 24 jam. Waktu di masa depan (jam HP diubah) basi.
bool checkDue(DateTime? last, DateTime now) =>
    last == null || last.isAfter(now) || now.difference(last) >= checkEvery;

/// "Nanti saja" menyembunyikan 7 hari, atau sampai ada build yang lebih baru.
bool updateSnoozed(int build, {int? snoozedBuild, DateTime? until, required DateTime now}) =>
    snoozedBuild != null &&
    until != null &&
    snoozedBuild >= build &&
    now.isBefore(until) &&
    until.difference(now) <= snoozeUpdateFor;
