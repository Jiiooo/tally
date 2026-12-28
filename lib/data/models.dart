import '../core/wib.dart';
import '../parsers/bank_parser.dart';
import 'categorizer.dart';
import '../core/language.dart';

typedef SpendingItem = ({double amount, TxType type, Direction direction, bool isInternal});

/// Satu baris `transactions`. [occurredAt] adalah jam dinding WIB.
class Txn {
  const Txn({
    required this.id,
    required this.bank,
    required this.type,
    required this.amount,
    required this.occurredAt,
    this.fee = 0,
    this.direction = Direction.out,
    this.isInternal = false,
    this.merchant,
    this.referenceNo,
    this.foreignAmount,
    this.categoryId,
    this.note,
    this.manual = false,
    this.categorySource = 'auto',
    this.covered = 0,
    this.coveredBy,
  });

  factory Txn.fromRow(Map<String, dynamic> r) => Txn(
        id: r['id'] as String,
        bank: Bank.fromDb(r['bank']),
        type: TxType.values.byName(r['type'] as String),
        amount: (r['amount'] as num).toDouble(),
        fee: (r['fee'] as num?)?.toDouble() ?? 0,
        direction: r['direction'] == 'in' ? Direction.inbound : Direction.out,
        isInternal: r['is_internal'] as bool,
        merchant: r['merchant'] as String?,
        occurredAt: toWib(DateTime.parse(r['occurred_at'] as String)),
        referenceNo: r['reference_no'] as String?,
        foreignAmount: r['foreign_amount'] as String?,
        categoryId: r['category_id'] as String?,
        note: r['note'] as String?,
        manual: r['source'] == 'manual',
        categorySource: r['category_source'] as String? ?? 'auto',
      );

  final String id;
  final Bank bank;
  final TxType type;
  final double amount;
  final double fee;
  final Direction direction;
  final bool isInternal;
  final String? merchant;
  final DateTime occurredAt;
  final String? referenceNo;
  final String? foreignAmount;
  final String? categoryId;
  final String? note;
  final bool manual;

  /// `auto` atau `manual` (dipilih user; tidak disentuh aturan otomatis).
  final String categorySource;

  /// Bagian top-up ini yang sudah tercatat sebagai belanja di dompet
  /// [coveredBy]; diisi `applyTopUps`, tidak disimpan.
  final double covered;
  final Bank? coveredBy;

  Txn withCovered(double value, Bank? wallet) =>
      value == covered && wallet == coveredBy ? this : _copy(covered: value, coveredBy: wallet);

  Txn withCategory(String? categoryId, String source) => _copy(
      categoryId: () => categoryId,
      categorySource: source,
      covered: covered,
      coveredBy: coveredBy);

  Txn _copy({
    required double covered,
    required Bank? coveredBy,
    String? Function()? categoryId,
    String? categorySource,
  }) =>
      Txn(
          id: id,
          bank: bank,
          type: type,
          amount: amount,
          occurredAt: occurredAt,
          fee: fee,
          direction: direction,
          isInternal: isInternal,
          merchant: merchant,
          referenceNo: referenceNo,
          foreignAmount: foreignAmount,
          categoryId: categoryId == null ? this.categoryId : categoryId(),
          note: note,
          manual: manual,
          categorySource: categorySource ?? this.categorySource,
          covered: covered,
          coveredBy: coveredBy,
        );

  bool get isRefund => type == TxType.refund;

  /// Yang dihitung di semua total: tanpa bagian yang sudah tercatat di dompet.
  SpendingItem get spending =>
      (amount: amount - covered, type: type, direction: direction, isInternal: isInternal);

  /// Keterangan baris bila sebagian top-up sudah terpakai, selain itu null.
  String? coveredNote(String Function(double) money) => coveredBy == null
      ? null
      : tr('${money(covered)} sudah tercatat sebagai belanja ${coveredBy!.label}', '${money(covered)} already counted as ${coveredBy!.label} spending');

  String get title {
    final m = merchant?.trim() ?? '';
    return m.isEmpty ? type.label : m;
  }
}

/// Nama bawaan per `system_key`: yang tersimpan (Indonesia) dan tampilan Inggris.
const systemCategoryNames = <String, ({String id, String en})>{
  'food': (id: 'Makan & Minum', en: 'Food & Drinks'),
  'transport': (id: 'Transportasi', en: 'Transport'),
  'shopping': (id: 'Belanja', en: 'Shopping'),
  'bills': (id: 'Tagihan & Pulsa', en: 'Bills & Phone Credit'),
  'transfer': (id: 'Transfer', en: 'Transfers'),
  'entertainment': (id: 'Hiburan', en: 'Entertainment'),
  'subscriptions': (id: 'Langganan', en: 'Subscriptions'),
  'other': (id: 'Lainnya', en: 'Other'),
};

class Category {
  const Category(
      {required this.id,
      required this.name,
      this.icon,
      this.color,
      this.systemKey,
      this.builtInTwin = false});

  factory Category.fromRow(Map<String, dynamic> r) => Category(
        id: r['id'] as String,
        name: r['name'] as String,
        icon: r['icon'] as String?,
        color: r['color'] as String?,
        systemKey: r['system_key'] as String?,
      );

  final String id;
  final String name;
  final String? icon;

  /// `#RRGGBB`.
  final String? color;

  /// Terisi untuk kategori bawaan (lihat categorizer.dart).
  final String? systemKey;

  /// Ada kategori lain yang namanya sama dengan label Inggris kategori bawaan
  /// ini; diisi [markBuiltInTwins], tidak disimpan di database.
  final bool builtInTwin;

  bool get isFallback => systemKey == fallbackKey;

  /// Nama Inggris bila ini kategori bawaan yang belum diganti namanya. Database
  /// tetap menyimpan nama Indonesia; ini hanya tampilan.
  String? get defaultEnglishName {
    final names = systemCategoryNames[systemKey];
    return names != null && name == names.id ? names.en : null;
  }

  /// Nama untuk ditampilkan.
  String get label =>
      isEnglish && builtInTwin && defaultEnglishName != null ? '$plainLabel (built-in)' : plainLabel;

  /// [label] tanpa pembeda kembar, untuk isian form.
  String get plainLabel => isEnglish ? defaultEnglishName ?? name : name;

  /// Semua nama yang menunjuk kategori ini, di bahasa mana pun.
  List<String> get allNames => [name, ?defaultEnglishName];
}

/// Menandai kategori bawaan yang label Inggrisnya kembar dengan nama kategori
/// lain di [categories]. Dipanggil di setiap tempat daftar kategori dimuat.
List<Category> markBuiltInTwins(List<Category> categories) {
  String fold(String s) => s.trim().toLowerCase();
  bool twin(Category c) {
    final english = c.defaultEnglishName;
    return english != null &&
        categories.any((o) => o.id != c.id && fold(o.name) == fold(english));
  }

  return [
    for (final c in categories)
      Category(
          id: c.id,
          name: c.name,
          icon: c.icon,
          color: c.color,
          systemKey: c.systemKey,
          builtInTwin: twin(c)),
  ];
}

/// Kategori bawaan dengan kunci [key], null bila sudah dihapus.
Category? systemCategory(Iterable<Category> categories, String key) =>
    categories.where((c) => c.systemKey == key).firstOrNull;

/// Metadata email yang gagal dibaca (isi email tidak disimpan).
class ParseFailure {
  const ParseFailure({
    required this.id,
    required this.gmailMessageId,
    required this.sender,
    required this.subject,
    this.receivedAt,
  });

  factory ParseFailure.fromRow(Map<String, dynamic> r) => ParseFailure(
        id: r['id'] as String,
        gmailMessageId: r['gmail_message_id'] as String,
        sender: r['sender'] as String? ?? '',
        subject: r['subject'] as String? ?? _noSubject,
        receivedAt: r['received_at'] == null
            ? null
            : toWib(DateTime.parse(r['received_at'] as String)),
      );

  final String id;
  final String gmailMessageId;
  final String sender;
  final String subject;
  final DateTime? receivedAt;

  /// Ditebak dari alamat pengirim; null bila tidak dikenal.
  Bank? get bank {
    if (sender.endsWith('bankmandiri.co.id')) return Bank.mandiri;
    if (sender.endsWith('bni.co.id')) return Bank.bni;
    if (sender.endsWith('blubybcadigital.id')) return Bank.blu;
    if (sender.endsWith('jago.com')) return Bank.jago;
    if (sender.endsWith('bri.co.id')) return Bank.bri;
    if (sender.endsWith('@bca.co.id') || sender.endsWith('klikbca.com')) return Bank.bca;
    if (sender.endsWith('seabank.co.id')) return Bank.seabank;
    return null;
  }

  /// Subjek untuk ditampilkan. Penanda "tidak terbaca" tersimpan di database
  /// dalam bahasa Indonesia; hanya tampilannya yang mengikuti bahasa.
  String get displaySubject => switch (subject) {
    '(tidak bisa dibaca)' => tr('(tidak bisa dibaca)', "(couldn't be read)"),
    _noSubject => tr('(tanpa subjek)', '(no subject)'),
    _ => subject,
  };

  static const _noSubject = '(tanpa subjek)';
}

class ManualEntry {
  const ManualEntry({
    required this.bank,
    required this.type,
    required this.amount,
    required this.occurredAt,
    this.merchant,
    this.categoryId,
    this.note,
    this.gmailMessageId,
  });

  final Bank bank;
  final TxType type;
  final double amount;
  final DateTime occurredAt;
  final String? merchant;
  final String? categoryId;
  final String? note;

  /// Terisi bila dicatat dari email gagal, agar sync ulang tidak menggandakan.
  final String? gmailMessageId;
}

extension BankLabel on Bank {
  String get label => switch (this) {
        Bank.mandiri => 'Mandiri',
        Bank.bni => 'BNI',
        Bank.blu => 'blu',
        Bank.jago => 'Jago',
        Bank.bri => 'BRI',
        Bank.bca => 'BCA',
        Bank.seabank => 'SeaBank',
        Bank.cimb => 'CIMB Niaga',
        Bank.ocbc => 'OCBC',
        Bank.permata => 'Permata',
        Bank.jenius => 'Jenius',
        Bank.superbank => 'Superbank',
        Bank.danamon => 'Danamon',
        Bank.uob => 'UOB',
        Bank.bsi => 'BSI',
        Bank.btn => 'BTN',
        Bank.gopay => 'GoPay',
        Bank.ovo => 'OVO',
        Bank.dana => 'DANA',
        Bank.shopeepay => 'ShopeePay',
        Bank.unknown => tr('Lainnya', 'Other'),
      };
}

/// Sumber yang ditawarkan sebagai kartu/filter: yang punya transaksi, urut enum.
List<Bank> shownSources(Iterable<Txn> transactions) {
  final used = {for (final t in transactions) t.bank};
  return [for (final b in Bank.values) if (used.contains(b)) b];
}

extension TxTypeLabel on TxType {
  String get label => switch (this) {
        TxType.qris => 'QRIS',
        TxType.transfer => 'Transfer',
        TxType.bifast => 'BI-FAST',
        TxType.topup => 'Top-up',
        TxType.card => tr('Kartu', 'Card'),
        TxType.other => tr('Lainnya', 'Other'),
        TxType.refund => 'Refund',
      };
}
