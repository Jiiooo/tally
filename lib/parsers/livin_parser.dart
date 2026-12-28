import 'bank_parser.dart';
import 'text_utils.dart';

class LivinParser extends BankParser {
  const LivinParser();

  @override
  Bank get bank => Bank.mandiri;

  @override
  List<String> get senders => const ['noreply.livin@bankmandiri.co.id'];

  @override
  ParserResult parse(EmailMessage email) {
    final subject = email.subject.toLowerCase();
    final body = EmailLines(email.body);
    if (subject.contains('tidak berhasil') || subject.contains('belum berhasil') || subject.contains('gagal')) {
      return const Ignored('transaksi tidak berhasil');
    }

    final TxType type;
    final String amountLabel;
    if (subject.contains('transfer dengan bi fast berhasil')) {
      (type, amountLabel) = (TxType.bifast, 'Nominal Transfer');
    } else if (subject.contains('transfer online berhasil')) {
      (type, amountLabel) = (TxType.transfer, 'Nominal Transfer');
    } else if (subject.contains('transfer berhasil')) {
      // Transfer lewat QR memakai label "Nominal" saja.
      (type, amountLabel) =
          (TxType.transfer, body.value('Jumlah Transfer') == null ? 'Nominal' : 'Jumlah Transfer');
    } else if (subject.contains('top-up berhasil')) {
      (type, amountLabel) = (TxType.topup, 'Nominal Top-up');
    } else if (subject.contains('pembayaran berhasil')) {
      (type, amountLabel) =
          (body.contains('dengan QR') ? TxType.qris : TxType.other, 'Nominal Transaksi');
    } else {
      if (saysIncoming(subject)) return const Ignored('uang masuk');
      // Subject baru: tandai bila isinya tampak seperti transaksi.
      final looksLikeTx = looksLikeTransaction(body) ||
          (body.contains('No. Referensi') && body.lines.any((l) => parseRupiah(l) != null));
      return looksLikeTx
          ? const ParseFailed('jenis transaksi belum dikenal')
          : const Ignored('bukan email transaksi');
    }

    final feeText = body.value('Biaya Transaksi') ??
        body.value('Biaya Transfer') ??
        body.value('Biaya');
    final fee = feeText == null ? 0.0 : parseRupiah(feeText);
    if (fee == null) return const ParseFailed('biaya tidak terbaca');
    // Bayar pakai Livin'poin: yang keluar dari rekening adalah "Total
    // Dibayarkan", dan "Nominal Transaksi" tidak ada.
    final paid = parseRupiah(body.value('Total Dibayarkan'));
    final nominal = parseRupiah(body.value(amountLabel));
    final total = parseRupiah(body.value('Total Transaksi'));
    if (paid == null &&
        total != null &&
        nominal != null &&
        (total - nominal - fee).abs() > 0.005) {
      return const ParseFailed('"Total Transaksi" tidak cocok dengan nominal + biaya');
    }
    final amount = paid ?? total ?? (nominal == null ? null : nominal + fee);
    if (amount == null) return ParseFailed('"$amountLabel" tidak ditemukan');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    final at = parseIndonesianDateTime(body.value('Tanggal'), body.value('Jam'));
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');

    return Parsed(ParsedTransaction(
      bank: Bank.mandiri,
      type: type,
      amount: amount,
      fee: fee,
      merchant: _cleanRecipient(
          body.value(type == TxType.topup ? 'Penyedia Jasa' : 'Penerima')),
      occurredAt: at,
      referenceNo: body.value('No. Referensi BI Fast') ?? body.value('No. Referensi'),
    ));
  }

  /// Buang kode negara QRIS, nama bank, dan nomor rekening/pelanggan.
  static String? _cleanRecipient(String? raw) {
    if (raw == null) return null;
    final s = raw
        .replaceFirst(RegExp(r'\s+-\s+ID$'), '')
        .replaceFirst(
            RegExp(r'\s+(?:Bank\s[^-]*|BCA(?: Digital)?|Sea[Bb]ank|BNI|BRI|BTN|BSI|CIMB[^-]*|Mandiri)\s*-\s*(?:\*+\d+|\d{5,})$'),
            '')
        .replaceFirst(RegExp(r'[\s-]*(?:\*+\d+|\d{6,})$'), '')
        .trim();
    return s.isEmpty ? null : s;
  }
}
