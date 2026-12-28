import 'bank_parser.dart';
import 'text_utils.dart';

class SeabankParser extends BankParser {
  const SeabankParser();

  @override
  Bank get bank => Bank.seabank;

  @override
  List<String> get senders => const ['alerts@seabank.co.id'];

  @override
  ParserResult parse(EmailMessage email) {
    final subject = email.subject.toLowerCase();
    final body = EmailLines(email.body);
    final cells = Cells(body);
    String? field(String label) => cells.value([label], spaced: RegExp('.'))?.trim();

    if (saysFailed(subject)) return const Ignored('transaksi tidak berhasil');
    final isTopUp = subject.contains('top up e-wallet');
    final isInstant = subject.contains('bayar instan');
    final isTransfer = subject.contains('notifikasi transfer');
    // Sebelum jenis subjek: "Transfer Masuk" juga memuat "transfer".
    if (saysIncoming(subject)) return const Ignored('uang masuk');
    if (!isTopUp && !isInstant && !isTransfer) {
      return looksLikeTransaction(body)
          ? const ParseFailed('jenis transaksi belum dikenal')
          : const Ignored('bukan email transaksi');
    }

    final kind = (field('Jenis Transaksi') ?? '').toLowerCase();
    if (RegExp('masuk|incoming').hasMatch(kind)) return const Ignored('uang masuk');
    final problem = statusProblem(cells);
    if (problem != null) return problem;

    final amount = parseRupiahCell(cells.money(['Jumlah']));
    if (amount == null) return const ParseFailed('"Jumlah" tidak ditemukan');
    final feeText = cells.money(['Biaya']);
    final fee = feeText == null ? 0.0 : parseRupiahCell(feeText);
    if (fee == null) return const ParseFailed('biaya tidak terbaca');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    final at = cells.dateTime(['Waktu Transaksi']);
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');

    final TxType type;
    String? merchant;
    String? walletRecipient;
    if (kind.contains('qris')) {
      type = TxType.qris;
      merchant = field('Nama Merchant');
    } else if (isTopUp) {
      type = TxType.topup;
      // `DNID BUDXXX CONXXX - 0000 - IDR`; DNID = DANA. Dompet lain disebut
      // namanya; yang tidak dikenal dibiarkan tanpa nama.
      final target = field('Rekening Tujuan') ?? '';
      final m = RegExp(r'^(DNID|DANA|GoPay|OVO|ShopeePay)\b[\s:-]*([^-]*)', caseSensitive: false)
          .firstMatch(target);
      if (m != null) {
        merchant = m[1]!.toUpperCase() == 'DNID' ? 'DANA' : walletName(m[1]);
        walletRecipient = walletOwnerName(m[2]!);
      }
    } else if (isInstant) {
      type = TxType.other;
      merchant = field('Nama Merchant');
    } else {
      if (!kind.startsWith('real time')) return const ParseFailed('jenis transfer belum dikenal');
      type = kind.contains('bi-fast') ? TxType.bifast : TxType.transfer;
      merchant = field('Nama Penerima');
    }

    return Parsed(ParsedTransaction(
      bank: Bank.seabank,
      type: type,
      amount: amount + fee,
      fee: fee,
      merchant: merchant,
      walletRecipient: walletRecipient,
      occurredAt: at,
      referenceNo: field('No. Referensi'),
    ));
  }
}
