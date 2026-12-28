import 'bank_parser.dart';
import 'text_utils.dart';

/// Email Bank Jago, bahasa Inggris atau Indonesia mengikuti aplikasinya.
/// `info@jago.com` hanya mengirim promo, jadi tidak didaftarkan.
class JagoParser extends BankParser {
  const JagoParser();

  @override
  Bank get bank => Bank.jago;

  @override
  List<String> get senders => const ['noreply@jago.com'];

  static final _card = RegExp(
      r'made a transaction of ((?:Rp|IDR)\s?[\d.,]+?) using your Jago debit card',
      caseSensitive: false);
  static final _reversed = RegExp(
      r'outgoing transfer of ((?:Rp|IDR)\s?[\d.,]+?)(?: to (.+?))? has been reversed',
      caseSensitive: false);

  @override
  ParserResult parse(EmailMessage email) {
    final subject = email.subject.toLowerCase().trim();
    final body = EmailLines(email.body);
    final cells = Cells(body);
    final text = cells.lines.join(' ');
    if (saysFailed(subject)) return const Ignored('transaksi tidak berhasil');
    final own = subject.startsWith('you have made') ||
        subject.startsWith('you have done') ||
        subject.startsWith('kamu telah');
    // Nama merchant di subjek transaksi boleh memuat kata-kata ini.
    if (!own &&
        RegExp(r'received|password|kata sandi|activat|aktivasi|inactive|tidak aktif')
            .hasMatch(subject)) {
      return const Ignored('notifikasi akun atau uang masuk');
    }

    // Dua email tanpa tanggal: dipakai waktu email diterima.
    final reversal = _reversed.firstMatch(text);
    if (reversal != null || subject.contains('money has been reversed')) {
      return _plain(email, reversal?[1], TxType.refund,
          direction: Direction.inbound, merchant: reversal?[2]?.trim());
    }
    final card = _card.firstMatch(text);
    if (card != null || subject.contains('using your debit card')) {
      return _plain(email, card?[1], TxType.card);
    }
    if (saysIncoming(subject)) return const Ignored('uang masuk');

    final TxType kind;
    if (own && (subject.contains('top up') || subject.contains('top-up'))) {
      kind = TxType.topup;
    } else if (own && (subject.contains('payment') || subject.contains('membayar'))) {
      kind = TxType.other;
    } else if (own && subject.contains('transaction via')) {
      kind = TxType.other;
    } else if (subject.contains('transfer')) {
      kind = TxType.transfer;
    } else {
      // Kartu debit dan pengembalian berbahasa Indonesia belum ada contohnya:
      // nominal di kalimat cukup untuk dicek.
      final mentions = own || text.toLowerCase().contains('dikembalikan');
      return looksLikeTransaction(body) || (mentions && parseRupiah(text) != null)
          ? const ParseFailed('jenis transaksi belum dikenal')
          : const Ignored('bukan email transaksi');
    }

    final amountText = cells.money(['Amount', 'Jumlah']);
    final amount = parseRupiahCell(amountText);
    // Berita soal transfer (promo, info biaya) tidak punya rincian.
    if (amountText == null && !own) return const Ignored('bukan email transaksi');
    if (amount == null) return const ParseFailed('nominal tidak ditemukan');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    // Pengingat atau jadwal transfer juga memuat rincian, tetapi belum dibayar.
    if (!own) return const ParseFailed('jenis transaksi belum dikenal');
    final problem = statusProblem(cells);
    if (problem != null) return problem;
    final at = cells.dateTime(['Transaction Date', 'Tanggal transaksi']);
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');

    var type = kind;
    String? merchant;
    final partner = cells.value(['Jago partner'], spaced: RegExp('.'));
    if (kind != TxType.topup) {
      final to = _recipient(cells.lines);
      if (subject.contains('transaction via')) {
        merchant = partner;
      } else {
        merchant = to?.name;
        // Nomor merchant QR panjangnya 15 angka atau lebih.
        if (kind == TxType.other && RegExp(r'^\d{15,}$').hasMatch(to?.detail ?? '')) {
          type = TxType.qris;
        }
      }
      if (merchant == null) return const ParseFailed('penerima tidak terbaca');
    }

    return Parsed(ParsedTransaction(
      bank: Bank.jago,
      type: type,
      amount: amount,
      merchant: merchant,
      occurredAt: at,
    ));
  }

  /// Di bawah `To`/`Ke`: nama, lalu `BANK • nomor` atau nomor merchant.
  static ({String name, String? detail})? _recipient(List<String> lines) {
    for (var i = 0; i < lines.length - 1; i++) {
      final label = RegExp(r'^(?:to|ke)\s*(?::\s*(.*))?$', caseSensitive: false).firstMatch(lines[i]);
      if (label == null) continue;
      final inline = label[1]?.trim() ?? '';
      final at = inline.isEmpty ? i + 1 : i;
      final name = inline.isEmpty ? lines[i + 1] : inline;
      return (name: name, detail: at + 1 < lines.length ? lines[at + 1].replaceAll(' ', '') : null);
    }
    return null;
  }

  static ParserResult _plain(EmailMessage email, String? amountText, TxType type,
      {Direction direction = Direction.out, String? merchant}) {
    final amount = parseRupiahCell(amountText);
    if (amount == null) return const ParseFailed('nominal tidak ditemukan');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    final at = email.receivedAt;
    if (at == null) return const ParseFailed('waktu tidak diketahui');
    return Parsed(ParsedTransaction(
      bank: Bank.jago,
      type: type,
      direction: direction,
      amount: amount,
      merchant: merchant,
      occurredAt: at.toUtc(),
    ));
  }
}
