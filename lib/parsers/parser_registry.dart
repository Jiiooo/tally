import 'bank_parser.dart';
import 'bca_parser.dart';
import 'blu_parser.dart';
import 'bri_parser.dart';
import 'jago_parser.dart';
import 'livin_parser.dart';
import 'seabank_parser.dart';
import 'wondr_parser.dart';

class ParserRegistry {
  const ParserRegistry([
    this.parsers = const [
      LivinParser(),
      WondrParser(),
      BluParser(),
      JagoParser(),
      BriParser(),
      BcaParser(),
      BcaCardParser(),
      SeabankParser(),
    ],
  ]);

  final List<BankParser> parsers;

  List<String> get senders => [for (final p in parsers) ...p.senders];

  /// Pengirim di luar daftar (mis. promo `announcement@info.blubybcadigital.id`)
  /// diabaikan.
  ParserResult parse(EmailMessage email, {required String account}) {
    for (final p in parsers) {
      if (!p.senders.contains(email.senderAddress)) continue;
      if (!email.isAuthenticated) return const Ignored('pengirim tidak terverifikasi');
      // Email bank asli milik orang lain yang dikirim ulang tetap lolos DKIM.
      if (!email.isAddressedTo(account)) return const Ignored('bukan untuk akun ini');
      return p.parse(email);
    }
    return const Ignored('pengirim tidak dikenal');
  }
}

/// Diturunkan dari daftar parser, jadi tidak bisa berbeda dari yang dibaca.
extension EmailSupport on Bank {
  bool get emailsRead => const ParserRegistry().parsers.any((p) => p.bank == this);
}
