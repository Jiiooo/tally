import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/gmail/v1.dart' show DetailedApiRequestError;
import 'package:googleapis_auth/googleapis_auth.dart' show AccessDeniedException;
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;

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
      PostgrestException(:final code) => code != null &&
          code.length == 5 &&
          code != '23503' &&
          (code.startsWith('22') || code.startsWith('23')),
      DetailedApiRequestError(:final status) =>
        status != null && status >= 400 && status < 500 && !const {401, 403, 429}.contains(status),
      _ => !isAuthError(e) && !_isNetworkError(e),
    };

const gmailNotAllowedMessage = 'Akun ini belum diizinkan membaca Gmail. Minta pemilik aplikasi '
    'menambahkan email-mu sebagai pengguna uji.';

/// Untuk kegagalan saat meminta izin Gmail. Akun yang bukan test user ditolak
/// Google dengan access_denied/403; bila halaman "Akses diblokir" hanya ditutup,
/// yang diterima cuma "dibatalkan", jadi petunjuknya disertakan.
String describeGmailAuthError(Object e) {
  if (e is GoogleSignInException) {
    final detail = '${e.description} ${e.details}';
    if (detail.contains('access_denied') || RegExp(r'\b403\b').hasMatch(detail)) {
      return gmailNotAllowedMessage;
    }
    if (e.code == GoogleSignInExceptionCode.canceled) {
      return 'Izin Gmail belum diberikan. Bila Google menampilkan "Akses diblokir", minta '
          'pemilik aplikasi menambahkan email-mu sebagai pengguna uji.';
    }
  }
  if (e is AccessDeniedException) return gmailNotAllowedMessage;
  return describeError(e);
}

/// Pesan tetap untuk UI. Teks exception tidak pernah ditampilkan atau di-log
/// (bisa memuat data); hanya jenisnya.
String describeError(Object e) {
  debugPrint('error: ${e.runtimeType}');
  if (_isNetworkError(e)) return 'Tidak bisa terhubung. Periksa internet, lalu coba lagi.';
  if (isAuthError(e)) return 'Izin Google belum berhasil. Coba lagi dan izinkan akses.';
  // P0001 = trigger batas baris per akun (migrasi 0500).
  if (e is PostgrestException && e.code == 'P0001') {
    return 'Batas jumlah data akun sudah tercapai. Hapus sebagian, lalu coba lagi.';
  }
  if (e is PostgrestException || e is DetailedApiRequestError) {
    return 'Server sedang bermasalah. Coba lagi nanti.';
  }
  return 'Terjadi kesalahan. Coba lagi.';
}
