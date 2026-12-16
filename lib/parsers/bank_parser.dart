/// Model dan antarmuka parser email bank. Semua parser adalah pure function.
library;

enum Bank { mandiri, bni, blu, jago }

enum TxType { qris, transfer, bifast, topup, card, other, refund }

/// `inbound` = uang kembali (refund), disimpan sebagai `in`.
enum Direction {
  out('out'),
  inbound('in');

  const Direction(this.db);
  final String db;
}

class EmailMessage {
  const EmailMessage({
    required this.id,
    required this.sender,
    required this.subject,
    required this.body,
    this.receivedAt,
    this.authResults,
  });

  final String id;

  /// Header `From`, boleh berbentuk `Nama <alamat>`.
  final String sender;
  final String subject;

  /// Body plaintext (HTML sudah di-strip).
  final String body;
  final DateTime? receivedAt;

  /// Header `Authentication-Results` teratas (ditambahkan Gmail).
  final String? authResults;

  /// Alamat pengirim, ketat: `<...>` harus di akhir header, atau seluruh header
  /// berupa satu alamat. Selain itu `''` (ditolak).
  String get senderAddress {
    final s = sender.trim();
    final angle = RegExp(r'<([^<>]*)>$').firstMatch(s);
    final address = (angle?.group(1) ?? s).trim().toLowerCase();
    return RegExp(r'^[^\s<>@",]+@[^\s<>@",]+$').hasMatch(address) ? address : '';
  }

  /// Gmail menyatakan pengirim asli: `dmarc=pass` untuk domain pengirim, atau
  /// `dkim=pass` yang ditandatangani domain tersebut.
  bool get isAuthenticated {
    final results = authResults?.toLowerCase().trim();
    final address = senderAddress;
    if (results == null || address.isEmpty) return false;
    if (!results.startsWith('mx.google.com;')) return false;
    final domain = address.split('@').last;
    bool aligned(String? d) => d != null && (d == domain || d.endsWith('.$domain'));
    for (final part in results.split(';')) {
      final clause = part.trim();
      if (clause.startsWith('dmarc=pass')) {
        final from = RegExp(r'header\.from=([a-z0-9.-]+)').firstMatch(clause)?.group(1);
        if (from != null && (domain == from || domain.endsWith('.$from'))) return true;
      }
      if (clause.startsWith('dkim=pass') &&
          RegExp(r'header\.(?:d=|i=[^\s@]*@)([a-z0-9.-]+)')
              .allMatches(clause)
              .any((m) => aligned(m.group(1)))) {
        return true;
      }
    }
    return false;
  }
}

class ParsedTransaction {
  const ParsedTransaction({
    required this.bank,
    required this.type,
    required this.amount,
    required this.occurredAt,
    this.fee = 0,
    this.direction = Direction.out,
    this.merchant,
    this.referenceNo,
    this.foreignAmount,
  });

  final Bank bank;
  final TxType type;

  /// Total uang keluar dari rekening, termasuk biaya (semua bank).
  /// [fee] hanya info; jangan dijumlahkan lagi.
  final double amount;
  final double fee;
  final Direction direction;
  final String? merchant;

  /// Selalu UTC.
  final DateTime occurredAt;
  final String? referenceNo;
  final String? foreignAmount;
}

sealed class ParserResult {
  const ParserResult();
}

class Parsed extends ParserResult {
  const Parsed(this.transaction);
  final ParsedTransaction transaction;
}

/// Sengaja diabaikan: uang masuk, transaksi gagal, promo, notifikasi akun.
class Ignored extends ParserResult {
  const Ignored(this.reason);
  final String reason;
}

/// Tampak seperti transaksi tapi tidak bisa dibaca (perlu dicek).
class ParseFailed extends ParserResult {
  const ParseFailed(this.reason);
  final String reason;
}

abstract class BankParser {
  const BankParser();

  List<String> get senders;

  ParserResult parse(EmailMessage email);
}
