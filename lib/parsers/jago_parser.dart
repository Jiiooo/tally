import 'bank_parser.dart';

/// Stub: belum ada contoh email transaksi Jago, format tidak boleh ditebak.
class JagoParser extends BankParser {
  const JagoParser();

  @override
  List<String> get senders => const ['info@jago.com'];

  @override
  ParserResult parse(EmailMessage email) => const ParseFailed('format Jago belum diketahui');
}
