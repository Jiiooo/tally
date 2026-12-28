import 'bank_parser.dart';
import 'text_utils.dart';

/// Email "Internet Transaction Journal" dari myBCA: baris `Label | : | Nilai`
/// dengan angka notasi Inggris.
class BcaParser extends BankParser {
  const BcaParser();

  @override
  Bank get bank => Bank.bca;

  @override
  List<String> get senders => const ['bca@bca.co.id'];

  @override
  ParserResult parse(EmailMessage email) {
    final body = EmailLines(email.body);
    final cells = Cells(body);
    String? field(String label) => cells.value([label], spaced: RegExp('.'))?.trim();

    final transaction = field('Transaction Type');
    final transfer = field('Transfer Type');
    if ('$transaction $transfer'.toLowerCase().contains('pocket') ||
        body.contains('Pocket Transaction')) {
      return const Ignored('pindah dana antar kantong sendiri');
    }
    if (!email.subject.toLowerCase().contains('internet transaction journal')) {
      return looksLikeTransaction(body)
          ? const ParseFailed('jenis email belum dikenal')
          : const Ignored('bukan email transaksi');
    }

    final status = field('Status')?.toLowerCase();
    if (status != 'successful') {
      if (status == null) {
        return looksLikeTransaction(body)
            ? const ParseFailed('status tidak ditemukan')
            : const Ignored('bukan email transaksi');
      }
      return saysFailed(status)
          ? const Ignored('transaksi tidak berhasil')
          : const ParseFailed('status tidak dikenal');
    }

    final kind = (transfer ?? transaction ?? '').toLowerCase();
    double? fee = 0;
    final feeText = cells.money(['Fee', 'Admin Fee']);
    if (feeText != null) fee = parseEnglishIdr(feeText);
    if (fee == null) return const ParseFailed('biaya tidak terbaca');

    var type = TxType.other;
    final String? merchant;
    final double? amount;
    String? foreign;
    if (transaction?.toLowerCase() == 'qris payment') {
      type = TxType.qris;
      merchant = field('Payment to');
      amount = parseEnglishIdr(cells.money(['Total Payment']));
    } else if (transaction?.toLowerCase() == 'lifestyle') {
      merchant = field('Partner Name');
      amount = parseEnglishIdr(cells.money(['Total Payment']));
    } else if (kind == 'transfer to bca virtual account') {
      final company = field('Company/Product Name')?.split(' / ').first.trim();
      final wallet = walletName(company);
      type = wallet == null ? TxType.other : TxType.topup;
      merchant = wallet ?? company;
      amount = parseEnglishIdr(cells.money(['Total Payment']));
    } else if (kind.startsWith('transfer to ')) {
      // Valuta asing: "Amount" (IDR) yang keluar, "Target Amount" yang diterima.
      final values = [
        for (final label in ['Transfer Amount', 'Amount', 'Target Amount'])
          cells.money([label])
      ];
      final target = values.last?.trim();
      if (target != null && !target.startsWith('IDR')) foreign = target;
      final sent = values.take(2).nonNulls.firstOrNull ?? (foreign == null ? target : null);
      final base = parseEnglishIdr(sent);
      amount = base == null ? null : base + fee;
      final method = (field('Transfer Method') ?? '').toUpperCase().replaceAll(RegExp('[- ]'), '');
      type = kind != 'transfer to bca account' && method == 'BIFAST'
          ? TxType.bifast
          : TxType.transfer;
      merchant = field('Beneficiary Name');
    } else {
      return const ParseFailed('jenis transaksi belum dikenal');
    }

    if (amount == null) return const ParseFailed('nominal tidak ditemukan');
    if (amount <= 0 || amount <= fee) return const ParseFailed('nominal tidak valid');
    final at = cells.dateTime(['Transaction Date']);
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');

    return Parsed(ParsedTransaction(
      bank: Bank.bca,
      type: type,
      amount: amount,
      fee: fee,
      merchant: merchant,
      occurredAt: at,
      referenceNo: field('Reference No.') ?? field('Reference Number'),
      foreignAmount: foreign,
    ));
  }
}

/// Notifikasi transaksi kartu kredit BCA.
class BcaCardParser extends BankParser {
  const BcaCardParser();

  @override
  Bank get bank => Bank.bca;

  @override
  List<String> get senders =>
      const ['kartukreditbca@bca.co.id', 'kartukreditbca@klikbca.com'];

  @override
  ParserResult parse(EmailMessage email) {
    final body = EmailLines(email.body);
    final cells = Cells(body);
    String? field(String label) => cells.value([label], spaced: RegExp('.'))?.trim();

    final kind = field('Jenis Transaksi') ?? '';
    if (saysFailed(email.subject) ||
        saysFailed(kind) ||
        saysFailed(field('Status') ?? '') ||
        saysFailed(field('Otentikasi') ?? '')) {
      return const Ignored('transaksi tidak berhasil');
    }
    final amountText = cells.money(['Sejumlah']);
    final at = cells.dateTime(['Pada Tanggal']);
    if (amountText == null && at == null) {
      return looksLikeTransaction(body)
          ? const ParseFailed('jenis email belum dikenal')
          : const Ignored('bukan email transaksi');
    }
    // Pengembalian bukan pengeluaran, dan belum ada contohnya.
    if (RegExp('refund|reversal|void', caseSensitive: false).hasMatch('${email.subject} $kind')) {
      return const ParseFailed('pengembalian belum didukung');
    }
    final amount = parseRupiahCell(amountText);
    if (amount == null) return const ParseFailed('"Sejumlah" bukan rupiah');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');

    return Parsed(ParsedTransaction(
      bank: Bank.bca,
      type: TxType.card,
      amount: amount,
      merchant: field('Merchant / ATM') ?? field('Merchant/ATM'),
      occurredAt: at,
    ));
  }
}
