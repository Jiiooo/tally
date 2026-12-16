/// Model dan antarmuka parser email bank. Semua parser adalah pure function.
library;

enum Bank { mandiri, bni, blu, jago }

enum TxType { qris, transfer, bifast, topup, card, other }

class EmailMessage {
  const EmailMessage({
    required this.id,
    required this.sender,
    required this.subject,
    required this.body,
    this.receivedAt,
  });

  final String id;

  /// Header `From`, boleh berbentuk `Nama <alamat>`.
  final String sender;
  final String subject;

  /// Body plaintext (HTML sudah di-strip).
  final String body;
  final DateTime? receivedAt;

  String get senderAddress {
    final m = RegExp(r'<([^>]*)>').firstMatch(sender);
    return (m?.group(1) ?? sender).trim().toLowerCase();
  }
}

class ParsedTransaction {
  const ParsedTransaction({
    required this.bank,
    required this.type,
    required this.amount,
    required this.occurredAt,
    this.fee = 0,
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
