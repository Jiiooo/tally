/// Model dan antarmuka parser email bank. Semua parser adalah pure function.
library;

/// Sumber dana: bank dan dompet digital. Email hanya dibaca untuk bank yang
/// punya parser (`emailsRead` di parser_registry.dart); selebihnya catatan
/// manual. [unknown] = nilai dari database yang belum dikenal versi ini;
/// tidak pernah ditulis dan tidak bisa dipilih.
enum Bank {
  mandiri,
  bni,
  blu,
  jago,
  bri,
  bca,
  seabank,
  cimb,
  ocbc,
  permata,
  jenius,
  superbank,
  danamon,
  uob,
  bsi,
  btn,
  gopay,
  ovo,
  dana,
  shopeepay,
  unknown;

  static Bank fromDb(Object? value) =>
      values.firstWhere((b) => b.name == value, orElse: () => unknown);

  static final List<Bank> selectable = List.unmodifiable(values.where((b) => b != unknown));

  /// Disebut satu per satu: urutan enum tidak menentukan jenis sumber.
  bool get isBank => switch (this) {
        mandiri || bni || blu || jago || bri || bca || seabank => true,
        cimb || ocbc || permata || jenius || superbank || danamon || uob || bsi || btn => true,
        gopay || ovo || dana || shopeepay || unknown => false,
      };
}

enum TxType { qris, transfer, bifast, topup, card, other, refund }

/// `inbound` = uang kembali (refund), disimpan sebagai `in`.
enum Direction {
  out('out'),
  inbound('in');

  const Direction(this.db);
  final String db;
}

/// Bentuk baku alamat untuk dibandingkan: huruf kecil, `googlemail.com` sama
/// dengan `gmail.com`, dan untuk Gmail titik serta `+tag` tidak berarti.
String normalizeEmail(String email) {
  final s = email.trim().toLowerCase();
  final at = s.lastIndexOf('@');
  if (at < 0) return s;
  var local = s.substring(0, at);
  var domain = s.substring(at + 1);
  if (domain == 'googlemail.com') domain = 'gmail.com';
  if (domain == 'gmail.com') local = local.split('+').first.replaceAll('.', '');
  return '$local@$domain';
}

class EmailMessage {
  const EmailMessage({
    required this.id,
    required this.sender,
    required this.subject,
    required this.body,
    this.receivedAt,
    this.authResults,
    this.to = const [],
  });

  final String id;

  /// Header `From`, boleh berbentuk `Nama <alamat>`.
  final String sender;
  final String subject;

  /// Body plaintext (HTML sudah di-strip).
  final String body;
  final DateTime? receivedAt;

  /// Header `Authentication-Results` teratas (ditambahkan Gmail).
  final String? authResults;

  /// Semua header `To` (ditandatangani DKIM pengirim). `Delivered-To` sengaja
  /// tidak dipakai: Gmail mengisinya dengan kotak surat ini juga untuk email
  /// bank orang lain yang dikirim ulang ke sini.
  final List<String> to;

  /// Setiap header `To` harus memuat [account]. Semua header diperiksa karena
  /// DKIM menandatangani yang terbawah; header tambahan di atasnya bisa dipalsukan.
  bool isAddressedTo(String account) {
    final mine = normalizeEmail(account);
    bool includesMine(String header) => header
        // Nama tampilan berkutip bisa memuat alamat atau koma.
        .replaceAll(RegExp(r'"(?:[^"\\]|\\.)*"'), '')
        .split(',')
        .map((part) => RegExp(r'<([^<>]*)>').firstMatch(part)?.group(1) ?? part)
        .any((address) => normalizeEmail(address) == mine);
    return mine.isNotEmpty && to.isNotEmpty && to.every(includesMine);
  }

  /// Alamat pengirim, ketat: `<...>` harus di akhir header, atau seluruh header
  /// berupa satu alamat. Selain itu `''` (ditolak).
  String get senderAddress {
    final s = sender.trim();
    final angle = RegExp(r'<([^<>]*)>$').firstMatch(s);
    final address = (angle?.group(1) ?? s).trim().toLowerCase();
    return RegExp(r'^[^\s<>@",]+@[^\s<>@",]+$').hasMatch(address) ? address : '';
  }

  /// Gmail menyatakan pengirim asli: `dmarc=pass` untuk domain pengirim, atau
  /// `dkim=pass` yang ditandatangani domain tersebut.
  bool get isAuthenticated {
    final results = authResults?.toLowerCase().trim();
    final address = senderAddress;
    if (results == null || address.isEmpty) return false;
    if (!results.startsWith('mx.google.com;')) return false;
    final domain = address.split('@').last;
    bool aligned(String? d) => d != null && (d == domain || d.endsWith('.$domain'));
    for (final part in results.split(';')) {
      final clause = part.trim();
      if (clause.startsWith('dmarc=pass')) {
        final from = RegExp(r'header\.from=([a-z0-9.-]+)').firstMatch(clause)?.group(1);
        if (from != null && (domain == from || domain.endsWith('.$from'))) return true;
      }
      if (clause.startsWith('dkim=pass') &&
          RegExp(r'header\.(?:d=|i=[^\s@]*@)([a-z0-9.-]+)')
              .allMatches(clause)
              .any((m) => aligned(m.group(1)))) {
        return true;
      }
    }
    return false;
  }
}

class ParsedTransaction {
  const ParsedTransaction({
    required this.bank,
    required this.type,
    required this.amount,
    required this.occurredAt,
    this.fee = 0,
    this.direction = Direction.out,
    this.merchant,
    this.referenceNo,
    this.foreignAmount,
    this.walletRecipient,
  });

  final Bank bank;
  final TxType type;

  /// Total uang keluar dari rekening, termasuk biaya (semua bank).
  /// [fee] hanya info; jangan dijumlahkan lagi.
  final double amount;
  final double fee;
  final Direction direction;
  final String? merchant;

  /// Selalu UTC.
  final DateTime occurredAt;
  final String? referenceNo;
  final String? foreignAmount;

  /// Top-up dompet: nama pemilik dompet tujuan bila terbaca (boleh tersamar,
  /// `BUDXX`). [merchant] berisi nama dompetnya saja; lapisan sync yang
  /// memutuskan dompet sendiri atau orang lain. Tidak disimpan.
  final String? walletRecipient;

  ParsedTransaction withMerchant(String merchant) => ParsedTransaction(
        bank: bank,
        type: type,
        amount: amount,
        occurredAt: occurredAt,
        fee: fee,
        direction: direction,
        merchant: merchant,
        referenceNo: referenceNo,
        foreignAmount: foreignAmount,
        walletRecipient: walletRecipient,
      );
}

sealed class ParserResult {
  const ParserResult();
}

class Parsed extends ParserResult {
  const Parsed(this.transaction);
  final ParsedTransaction transaction;
}

/// Sengaja diabaikan: uang masuk, transaksi gagal, promo, notifikasi akun.
class Ignored extends ParserResult {
  const Ignored(this.reason);
  final String reason;
}

/// Tampak seperti transaksi tapi tidak bisa dibaca (perlu dicek).
class ParseFailed extends ParserResult {
  const ParseFailed(this.reason);
  final String reason;
}

abstract class BankParser {
  const BankParser();

  /// Bank yang emailnya dibaca parser ini.
  Bank get bank;

  List<String> get senders;

  ParserResult parse(EmailMessage email);
}
