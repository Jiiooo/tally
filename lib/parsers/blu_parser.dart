import 'bank_parser.dart';
import 'text_utils.dart';

class BluParser extends BankParser {
  const BluParser();

  @override
  List<String> get senders => const ['receipts@blubybcadigital.id'];

  @override
  ParserResult parse(EmailMessage email) {
    final subject = email.subject.toLowerCase();
    final body = EmailLines(email.body);
    if (subject.contains('transaksi masuk')) return const Ignored('uang masuk');
    if (subject.contains('pengembalian dana')) return const Ignored('pengembalian dana');
    if (subject.contains('gagal') || subject.contains('tidak berhasil')) {
      return const Ignored('transaksi tidak berhasil');
    }
    if (!subject.contains('pakai blu berhasil')) {
      return body.value('Total Bayar') != null
          ? const ParseFailed('jenis transaksi belum dikenal')
          : const Ignored('bukan email transaksi');
    }

    final amount = parseRupiah(body.value('Total Bayar'));
    if (amount == null) return const ParseFailed('"Total Bayar" tidak ditemukan');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    final dateTime = body.value('Tgl & Jam Transaksi');
    final at = parseIndonesianDateTime(dateTime, dateTime?.split(RegExp(r'\d{4} ')).last);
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
    final s = next
        .replaceFirst(RegExp(r'\s*(?:\S+ x )?blu(?:Virtual|Debit)? ?Card\b.*$'), '')
        .replaceFirst(RegExp(r'\s*[•*]{4}.*$'), '')
        .trim();
    return s.isEmpty ? null : s;
  }
}
