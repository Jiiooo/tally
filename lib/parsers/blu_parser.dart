import 'bank_parser.dart';
import 'text_utils.dart';

class BluParser extends BankParser {
  const BluParser();

  @override
  Bank get bank => Bank.blu;

  @override
  List<String> get senders => const ['receipts@blubybcadigital.id'];

  @override
  ParserResult parse(EmailMessage email) {
    final subject = email.subject.toLowerCase();
    final body = EmailLines(email.body);
    if (subject.contains('transaksi masuk')) return const Ignored('uang masuk');
    if (subject.contains('pengembalian dana')) return _refund(body);
    if (subject.contains('gagal') || subject.contains('tidak berhasil') || subject.contains('belum berhasil')) {
      return const Ignored('transaksi tidak berhasil');
    }
    if (!subject.contains('pakai blu berhasil')) {
      if (saysIncoming(subject)) return const Ignored('uang masuk');
      return body.value('Total Bayar') != null || looksLikeTransaction(body)
          ? const ParseFailed('jenis transaksi belum dikenal')
          : const Ignored('bukan email transaksi');
    }

    final amount = parseRupiah(body.value('Total Bayar'));
    if (amount == null) return const ParseFailed('"Total Bayar" tidak ditemukan');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    final at = _occurredAt(body);
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');

    return Parsed(ParsedTransaction(
      bank: Bank.blu,
      type: _type(body.value('Tipe Transaksi')),
      amount: amount,
      merchant: _merchant(body.lines),
      occurredAt: at,
      referenceNo: body.value('No. Ref blu'),
      foreignAmount: body.value('Nominal dalam USD'),
    ));
  }

  static DateTime? _occurredAt(EmailLines body) {
    final dateTime = body.value('Tgl & Jam Transaksi');
    return parseIndonesianDateTime(dateTime, dateTime?.split(RegExp(r'\d{4} ')).last);
  }

  ParserResult _refund(EmailLines body) {
    final amount = parseRupiah(body.value('Nominal'));
    if (amount == null) return const ParseFailed('"Nominal" tidak ditemukan');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    final at = _occurredAt(body);
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');
    // Di email refund, sel merchant berisi "MERCHANT ... Card ••••".
    final card = body.lines.where((l) => l.contains('Card ••••')).firstOrNull;
    return Parsed(ParsedTransaction(
      bank: Bank.blu,
      type: TxType.refund,
      direction: Direction.inbound,
      amount: amount,
      merchant: card == null ? null : _cleanMerchant(card),
      occurredAt: at,
      referenceNo: body.value('No. Ref blu'),
      foreignAmount: body.value('Nominal dalam USD'),
    ));
  }

  static TxType _type(String? raw) {
    final s = (raw ?? '').toUpperCase();
    if (s.contains('QRIS')) return TxType.qris;
    if (s.contains('BI-FAST') || s.contains('BI FAST')) return TxType.bifast;
    if (s.contains('TRANSFER')) return TxType.transfer;
    if (s.contains('DEBIT')) return TxType.card;
    return TxType.other;
  }

  /// Merchant ada di sel setelah "... bluAccount", diikuti nama kartu.
  static String? _merchant(List<String> lines) {
    final i = lines.lastIndexWhere((l) => l.endsWith('bluAccount'));
    if (i < 0 || i + 1 >= lines.length) return null;
    final next = lines[i + 1];
    if (next.startsWith('Nominal dalam') || next.startsWith('Tgl &')) return null;
    return _cleanMerchant(next);
  }

  static String? _cleanMerchant(String raw) {
    final s = raw
        .replaceFirst(RegExp(r'\s*(?:\S+ x )?blu(?:Virtual|Debit)? ?Card\b.*$'), '')
        .replaceFirst(RegExp(r'\s*[•*]{4}.*$'), '')
        .trim();
    return s.isEmpty ? null : s;
  }
}
