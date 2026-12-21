import '../data/transaction_repository.dart';
import '../parsers/bank_parser.dart';

/// Jenis yang bisa berupa pindah dana ke rekening sendiri.
const internalTypes = {TxType.transfer, TxType.bifast, TxType.topup};

String normalizeName(String name) => name
    .toUpperCase()
    .replaceAll(RegExp(r"[.,'’\-]"), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

const _walletNames = {'GOPAY', 'OVO', 'DANA', 'SHOPEEPAY'};

/// Nama di dompet tujuan top-up = nama pemilik. Dibandingkan kata per kata;
/// kata tersamar (`BUDXX`) harus cocok di huruf yang terlihat.
bool isOwnWalletName(String recipient, Iterable<String?> ownNames) {
  final words = normalizeName(recipient).split(' ');
  return ownNames.whereType<String>().any((name) {
    final own = normalizeName(name).split(' ');
    // Satu kata hanya cocok bila nama pemilik juga satu kata.
    if ((words.length < 2 || own.length < 2) && words.length != own.length) return false;
    for (var i = 0; i < words.length && i < own.length; i++) {
      final mask = RegExp(r'X{2,}|\*+').firstMatch(words[i]);
      final visible = mask == null ? words[i] : words[i].substring(0, mask.start);
      // Kata terakhir boleh terpotong oleh bank.
      final cut = mask != null || (words.length > 1 && i == words.length - 1);
      if (visible.isEmpty || !(cut ? own[i].startsWith(visible) : own[i] == visible)) return false;
    }
    return true;
  });
}

bool _twoWords(String name) => name.contains(' ');

/// Penerima = nama pemilik: persis, terpotong oleh bank (minimal dua
/// kata), atau lebih lengkap dari nama yang dikenal (minimal dua kata).
bool isInternalTransfer(TxType type, String? recipient, Iterable<String?> ownNames) {
  if (!internalTypes.contains(type) || recipient == null) return false;
  final r = normalizeName(recipient);
  if (r.isEmpty) return false;
  // Top-up ke dompet sendiri tetap pengeluaran (lihat `applyTopUps`), walau
  // nama pemilik kebetulan sama dengan nama dompet.
  if (type == TxType.topup && _walletNames.contains(r)) return false;
  return ownNames.whereType<String>().map(normalizeName).any((own) =>
      own == r ||
      (_twoWords(r) && own.startsWith(r)) ||
      (_twoWords(own) && r.startsWith('$own ')));
}

/// Hitung ulang `is_internal` baris yang belum dikoreksi user (`auto`).
Future<void> recomputeInternal(TransactionRepository repository, String? ownerName) async {
  final ownNames = [ownerName];
  final changes = <bool, List<String>>{true: [], false: []};
  for (final row in await repository.autoTransferRows()) {
    final internal = isInternalTransfer(row.type, row.merchant, ownNames);
    if (internal != row.isInternal) changes[internal]!.add(row.id);
  }
  for (final MapEntry(key: value, value: ids) in changes.entries) {
    if (ids.isNotEmpty) await repository.setAutoInternal(ids, value);
  }
}
