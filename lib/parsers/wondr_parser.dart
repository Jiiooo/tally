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
    if (subject.contains('gagal') ||
        subject.contains('tidak berhasil') ||
        subject.contains('belum berhasil')) {
      return const Ignored('transaksi tidak berhasil');
    }
    if (subject.contains('masuk') || subject.contains('terima')) {
      return const Ignored('uang masuk');
    }
    // Pengingat tagihan: ada "Nominal", tetapi belum ada yang dibayar.
    if (subject.contains('jatuh tempo')) return const Ignored('pengingat tagihan');
    final isTransfer = subject.contains('transfer berhasil');
    final isTopUp = subject.contains('top-up berhasil');
    if (!isTransfer && !isTopUp && !subject.contains('transaksi berhasil')) {
      final looksLikeTx = looksLikeTransaction(body) ||
          (body.value('Reference ID') != null && parseRupiah(body.value('Total')) != null);
      return looksLikeTx
          ? const ParseFailed('jenis transaksi belum dikenal')
          : const Ignored('bukan email transaksi');
    }

    // `Total` = yang keluar dari rekening (sudah termasuk biaya admin).
    final amount = parseRupiah(body.value('Total'));
    if (amount == null) return const ParseFailed('"Total" tidak ditemukan');
    if (amount <= 0) return const ParseFailed('nominal tidak valid');
    final feeText = body.value(isTopUp ? 'Biaya transaksi' : 'Biaya admin');
    final fee = feeText == null ? 0.0 : parseRupiah(feeText);
    if (fee == null) return const ParseFailed('biaya tidak terbaca');
    final at = parseIndonesianDateTime(body.value('Tanggal'), body.value('Waktu'));
    if (at == null) return const ParseFailed('tanggal/jam tidak terbaca');

    ({String wallet, String? name})? topUp;
    if (isTopUp) {
      topUp = _topUpTarget(body.lines);
      if (topUp == null) return const ParseFailed('dompet tujuan top-up tidak dikenal');
    }

    final TxType type;
    if (isTopUp) {
      type = TxType.topup;
    } else if (isTransfer) {
      type = body.value('Metode')?.toUpperCase() == 'BI-FAST' ? TxType.bifast : TxType.transfer;
    } else {
      type = body.contains('QRIS') ? TxType.qris : TxType.other;
    }

    return Parsed(ParsedTransaction(
      bank: Bank.bni,
      type: type,
      amount: amount,
      fee: fee,
      merchant: topUp?.wallet ?? _cleanRecipient(body.value('Penerima')),
      walletRecipient: topUp?.name,
      occurredAt: at,
      referenceNo: body.value(isTopUp ? 'Ref ID' : 'Reference ID'),
    ));
  }

  static const _wallets = {
    'gopay': 'GoPay',
    'ovo': 'OVO',
    'dana': 'DANA',
    'shopeepay': 'ShopeePay',
  };

  /// Di bawah "Penerima": baris penerima, lalu `DOMPET • nomor`.
  static ({String wallet, String? name})? _topUpTarget(List<String> lines) {
    final i = lines.indexWhere((l) => l.toLowerCase() == 'penerima');
    if (i < 0 || i + 2 >= lines.length) return null;
    final wallet = _wallets[lines[i + 2].split('•').first.toLowerCase().replaceAll(RegExp(r'[\s-]'), '')];
    return wallet == null ? null : (wallet: wallet, name: _walletName(lines[i + 1]));
  }

  /// Nama yang terbaca, atau null untuk nomor telepon dan akun tersamar
  /// (`rXXXXn`), yang dianggap dompet sendiri.
  static String? _walletName(String raw) {
    final s = raw
        .replaceFirst(RegExp(r'^(?:GoPay|GP|OVO|DANA|ShopeePay)-(?:DNID)?\s*', caseSensitive: false), '')
        .trim();
    final handle = RegExp(r'^[^\sX]*X{2,}[^\sX]+$').hasMatch(s);
    final hidden = RegExp(r'^[X*•\s]*$').hasMatch(s);
    return hidden || handle || RegExp(r'\d').hasMatch(s) ? null : s;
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
