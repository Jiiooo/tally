import 'bank_parser.dart';
import 'text_utils.dart';

/// Email BRImo, tata letak lama (Nominal, Biaya Admin, Total) dan baru
/// (`Total Transaksi` tanpa "Rp").
class BriParser extends BankParser {
  const BriParser();

  @override
  Bank get bank => Bank.bri;

  @override
  List<String> get senders => const ['bankbri@bri.co.id'];

  static const _known = ['pembelian', 'pembayaran', 'pemindahan', 'top up'];
  static const _dates = ['Tanggal Transaksi', 'Tanggal Pembayaran', 'Tanggal'];
  static const _totals = ['Total Transaksi', 'Total Bayar', 'Total'];

  @override
  ParserResult parse(EmailMessage email) {
    final subject = email.subject.toLowerCase().trim();
    final body = EmailLines(email.body);
    final cells = Cells(body);
    if (saysFailed(subject)) return const Ignored('transaksi tidak berhasil');
    if (saysIncoming(subject)) return const Ignored('uang masuk');

    final jenis = cells.value(['Jenis Transaksi'], spaced: RegExp('.'))?.trim();
    final isPln = cells.money(['RP TAG PLN']) != null;
    final ref = cells.value(['Nomor Referensi', 'No. Ref'], spaced: RegExp(r'\d'));
    // Promo berjudul "Pembayaran ..." tidak punya rincian transaksi.
    final detailed = looksLikeTransaction(body) ||
        isPln ||
        (ref != null && (jenis != null || cells.money(['Nominal']) != null));
    if (!_known.any(subject.startsWith) || (jenis == null && !isPln)) {
      return detailed
          ? const ParseFailed('jenis transaksi belum dikenal')
          : const Ignored('bukan email transaksi');
    }

    final problem = statusProblem(cells);
    if (problem != null) return problem;

    // Kolom uang: tidak ada = null; ada tetapi tidak terbaca = gagal dibaca.
    var unreadable = false;
    double? money(List<String> labels) {
      final text = cells.money(labels);
      final value = parseRupiahCell(text, bare: true);
      if (text != null && value == null) unreadable = true;
      return value;
    }

    final total = money(_totals);
    final nominal = money(['Nominal']);
    final tip = money(['Nominal Tip']) ?? 0;
    final fee = money(['Biaya Admin', 'ADMIN BANK']) ?? 0;
    if (unreadable) return const ParseFailed('nominal tidak terbaca');
    if (total != null && nominal != null && (total - nominal - tip - fee).abs() > 0.005) {
      return const ParseFailed('"Total" tidak cocok dengan nominal + biaya');
    }
    // Tagihan PLN tanpa total tidak dijumlahkan sendiri: komponennya tidak pasti.
    final amount = total ?? (nominal == null ? null : nominal + tip + fee);
    if (amount == null) return const ParseFailed('total tidak ditemukan');
    if (amount <= 0 || (nominal != null && nominal <= 0)) {
      return const ParseFailed('nominal tidak valid');
    }
    final at = cells.dateTime(_dates);
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');

    String? name(List<String> labels) {
      final s = cells.value(labels, spaced: RegExp('.'))?.trim();
      return s == null || s.isEmpty || s == '-' ? null : s;
    }

    final kind = (jenis ?? '').toLowerCase();
    final wallet = walletName(jenis);
    final TxType type;
    String? merchant;
    String? walletRecipient;
    if (kind.contains('qris')) {
      type = TxType.qris;
      merchant = name(['Nama Merchant']);
    } else if (kind.startsWith('transfer')) {
      type = RegExp(r'bi[- ]?fast').hasMatch(kind) ? TxType.bifast : TxType.transfer;
      merchant = name(['Nama Tujuan']);
    } else if (wallet != null) {
      type = TxType.topup;
      merchant = wallet;
      final owner = name(['Nama Tujuan', 'Nama Pelanggan']);
      walletRecipient = owner == null ? null : walletOwnerName(owner);
    } else if (isPln || kind.contains('briva') || kind.contains('pulsa') || name(['Institusi']) != null) {
      type = TxType.other;
      merchant = name(['Institusi', 'Nama Perusahaan', 'Provider']) ?? (isPln ? 'PLN' : null);
    } else {
      return const ParseFailed('jenis transaksi belum dikenal');
    }

    return Parsed(ParsedTransaction(
      bank: Bank.bri,
      type: type,
      amount: amount,
      fee: fee,
      merchant: merchant,
      walletRecipient: walletRecipient,
      occurredAt: at,
      referenceNo: ref,
    ));
  }
}
