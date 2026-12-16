import 'bank_parser.dart';
import 'text_utils.dart';

class WondrParser extends BankParser {
  const WondrParser();

  @override
  List<String> get senders => const ['wondr@bni.co.id'];

  @override
  ParserResult parse(EmailMessage email) {
    final subject = email.subject.toLowerCase();
    final body = EmailLines(email.body);
    if (subject.contains('gagal') || subject.contains('tidak berhasil')) {
      return const Ignored('transaksi tidak berhasil');
    }
    if (subject.contains('masuk') || subject.contains('terima')) {
      return const Ignored('uang masuk');
    }
    final isTransfer = subject.contains('transfer berhasil');
    if (!isTransfer && !subject.contains('transaksi berhasil')) {
      final looksLikeTx = body.value('Reference ID') != null &&
          parseRupiah(body.value('Total')) != null;
      return looksLikeTx
          ? const ParseFailed('jenis transaksi belum dikenal')
          : const Ignored('bukan email transaksi');
    }

    // `Total` = yang keluar dari rekening (sudah termasuk biaya admin).
    final amount = parseRupiah(body.value('Total'));
    if (amount == null) return const ParseFailed('"Total" tidak ditemukan');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    final feeText = body.value('Biaya admin');
    final fee = feeText == null ? 0.0 : parseRupiah(feeText);
    if (fee == null) return const ParseFailed('biaya tidak terbaca');
    final at = parseIndonesianDateTime(body.value('Tanggal'), body.value('Waktu'));
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');

    final TxType type;
    if (isTransfer) {
      type = body.value('Metode')?.toUpperCase() == 'BI-FAST' ? TxType.bifast : TxType.transfer;
    } else {
      type = body.contains('QRIS') ? TxType.qris : TxType.other;
    }

    return Parsed(ParsedTransaction(
      bank: Bank.bni,
      type: type,
      amount: amount,
      fee: fee,
      merchant: _cleanRecipient(body.value('Penerima')),
      occurredAt: at,
      referenceNo: body.value('Reference ID'),
    ));
  }

  /// `NAMA - SEABANK • 123` atau `NAMA -` -> `NAMA`.
  static String? _cleanRecipient(String? raw) {
    if (raw == null) return null;
    final s = raw
        .replaceFirst(RegExp(r'\s+-\s+[^-]*•.*$'), '')
        .replaceFirst(RegExp(r'\s*•.*$'), '')
        .replaceFirst(RegExp(r'\s*-$'), '')
        .trim();
    return s.isEmpty ? null : s;
  }
}
