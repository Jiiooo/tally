import 'bank_parser.dart';
import 'blu_parser.dart';
import 'jago_parser.dart';
import 'livin_parser.dart';
import 'wondr_parser.dart';

class ParserRegistry {
  const ParserRegistry([
    this.parsers = const [LivinParser(), WondrParser(), BluParser(), JagoParser()],
  ]);

  final List<BankParser> parsers;

  List<String> get senders => [for (final p in parsers) ...p.senders];

  /// Pengirim di luar daftar (mis. promo `announcement@info.blubybcadigital.id`)
  /// diabaikan.
  ParserResult parse(EmailMessage email) {
    for (final p in parsers) {
      if (!p.senders.contains(email.senderAddress)) continue;
      if (!email.isAuthenticated) return const Ignored('pengirim tidak terverifikasi');
      return p.parse(email);
    }
    return const Ignored('pengirim tidak dikenal');
  }
}
