import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/gmail/v1.dart' show DetailedApiRequestError;
import 'package:googleapis_auth/googleapis_auth.dart' show AccessDeniedException;
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;
import '../core/language.dart';

bool isAuthError(Object e) =>
    e is AccessDeniedException ||
    e is GoogleSignInException ||
    (e is DetailedApiRequestError && e.status == 401);

bool _isNetworkError(Object e) =>
    e is SocketException ||
    e is HandshakeException ||
    e is HttpException ||
    e is TimeoutException ||
    e is ClientException ||
    e is AuthRetryableFetchException;

/// Error asli dari `(a, b, c).wait`; selain itu [e] apa adanya.
Object firstError(Object e) {
  if (e is! ParallelWaitError) return e;
  final errors = e.errors;
  if (errors is! (AsyncError?, AsyncError?, AsyncError?)) return e;
  return (errors.$1 ?? errors.$2 ?? errors.$3)?.error ?? e;
}

/// Error yang akan terulang untuk email yang sama. Selain ini (jaringan, 5xx,
/// kuota, izin, skema database) checkpoint ditahan agar email dicoba lagi.
bool isPermanentMessageError(Object e) => switch (e) {
      // SQLSTATE 22 = data tidak sah, 23 = melanggar constraint. Kecuali 23503
      // (rujukan hilang): kategori dihapus selagi sinkron berjalan; run
      // berikutnya membaca kategori yang baru.
      // Server yang belum dimigrasi menolak bank baru lewat
      // transactions_bank_check: emailnya dicoba lagi sesudah migrasi, bukan
      // dibuang ke "Perlu dicek".
      PostgrestException(:final code, :final message) => code != null &&
          code.length == 5 &&
          code != '23503' &&
          !(code == '23514' && message.contains('transactions_bank_check')) &&
          (code.startsWith('22') || code.startsWith('23')),
      DetailedApiRequestError(:final status) =>
        status != null && status >= 400 && status < 500 && !const {401, 403, 429}.contains(status),
      _ => !isAuthError(e) && !_isNetworkError(e),
    };

String get gmailNotAllowedMessage => tr(
    'Google menolak izinnya. Coba lagi, atau hubungi yang memberimu Tally.',
    'Google refused access. Try again, or ask the person who gave you Tally.');

String get gmailCancelledMessage => tr('Izin Gmail belum diberikan. Coba lagi dan ikuti panduannya.',
    "Gmail access wasn't allowed. Try again and follow the guide.");

String get syncBusyMessage => tr('Sinkron latar masih berjalan. Coba lagi sebentar.',
    'A background sync is still running. Try again in a moment.');

String get accountUnverifiedMessage => tr('Akun tidak bisa diverifikasi. Keluar, lalu masuk lagi.',
    "Couldn't verify the account. Sign out, then sign in again.");

String get partlySavedMessage => tr('Sebagian email belum tersimpan dan akan dicoba lagi.',
    "Some emails weren't saved and will be tried again.");

String get gmailNotChangedMessage =>
    tr('Akun Gmail belum diganti.', "The Gmail account wasn't changed.");

String get accountDeletedMessage =>
    tr('Akun dan data Anda sudah dihapus.', 'Your account and data have been deleted.');
String get accountGoneMessage => tr('Akun ini sudah dihapus. Data di HP ini dibersihkan.',
    'This account was already deleted. Data on this phone has been cleared.');

String get backgroundAuthMessage => tr('Izin Google belum berhasil. Dicoba lagi.',
    "Google access didn't work. Tally will try again.");

String get _offlineMessage => tr('Tidak bisa terhubung. Periksa internet, lalu coba lagi.',
    "Can't connect. Check your internet, then try again.");
String get _authMessage => tr('Izin Google belum berhasil. Coba lagi dan izinkan akses.',
    "Google access didn't work. Try again and allow access.");
String get _quotaMessage => tr(
    'Batas jumlah data akun sudah tercapai. Hapus sebagian, lalu coba lagi.',
    'Your account reached its data limit. Delete some, then try again.');
String get _serverMessage =>
    tr('Server sedang bermasalah. Coba lagi nanti.', 'The server is having trouble. Try again later.');
String get _unknownMessage =>
    tr('Terjadi kesalahan. Coba lagi.', 'Something went wrong. Try again.');

/// Menerjemahkan pesan tetap yang sudah tersimpan (hasil sinkron, galat muat,
/// pemberitahuan di layar Masuk) ke bahasa sekarang, agar ikut berganti.
String relocalize(String message) {
  final current = appLanguage;
  final other = current == AppLanguage.id ? AppLanguage.en : AppLanguage.id;
  for (final text in <String Function()>[
    () => gmailNotAllowedMessage,
    () => gmailCancelledMessage,
    () => syncBusyMessage,
    () => accountUnverifiedMessage,
    () => partlySavedMessage,
    () => gmailNotChangedMessage,
    () => _offlineMessage,
    () => _authMessage,
    () => _quotaMessage,
    () => _serverMessage,
    () => _unknownMessage,
    () => accountDeletedMessage,
    () => accountGoneMessage,
    () => backgroundAuthMessage,
  ]) {
    appLanguage = other;
    final old = text();
    appLanguage = current;
    message = message.replaceAll(old, text());
  }
  return message;
}

/// Untuk kegagalan saat meminta izin Gmail: ditolak Google (access_denied/403)
/// atau dialognya ditutup.
String describeGmailAuthError(Object e) {
  if (e is GoogleSignInException) {
    final detail = '${e.description} ${e.details}';
    if (detail.contains('access_denied') || RegExp(r'\b403\b').hasMatch(detail)) {
      return gmailNotAllowedMessage;
    }
    if (e.code == GoogleSignInExceptionCode.canceled) return gmailCancelledMessage;
  }
  if (e is AccessDeniedException) return gmailNotAllowedMessage;
  return describeError(e);
}

/// Pesan tetap untuk UI. Teks exception tidak pernah ditampilkan atau di-log
/// (bisa memuat data); hanya jenisnya.
String describeError(Object e) {
  debugPrint('error: ${e.runtimeType}');
  if (_isNetworkError(e)) return _offlineMessage;
  if (isAuthError(e)) return _authMessage;
  // P0001 = trigger batas baris per akun (migrasi 0500).
  if (e is PostgrestException && e.code == 'P0001') {
    return _quotaMessage;
  }
  if (e is PostgrestException || e is DetailedApiRequestError) {
    return _serverMessage;
  }
  return _unknownMessage;
}
