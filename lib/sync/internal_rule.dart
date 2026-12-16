import '../data/transaction_repository.dart';
import '../parsers/bank_parser.dart';

/// Jenis yang bisa berupa pindah dana ke rekening sendiri.
const internalTypes = {TxType.transfer, TxType.bifast, TxType.topup};

String normalizeName(String name) => name
    .toUpperCase()
    .replaceAll(RegExp(r"[.,'’\-]"), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

bool _twoWords(String name) => name.contains(' ');

/// Penerima = nama pemilik atau alias: persis, terpotong oleh bank (minimal dua
/// kata), atau lebih lengkap dari nama yang dikenal (minimal dua kata).
bool isInternalTransfer(TxType type, String? recipient, Iterable<String?> ownNames) {
  if (!internalTypes.contains(type) || recipient == null) return false;
  final r = normalizeName(recipient);
  if (r.isEmpty) return false;
  return ownNames.whereType<String>().map(normalizeName).any((own) =>
      own == r ||
      (_twoWords(r) && own.startsWith(r)) ||
      (_twoWords(own) && r.startsWith('$own ')));
}

/// Hitung ulang `is_internal` baris yang belum dikoreksi user (`auto`).
Future<void> recomputeInternal(TransactionRepository repository, String? ownerName) async {
  final ownNames = [ownerName, ...await repository.aliases()];
  final changes = <bool, List<String>>{true: [], false: []};
  for (final row in await repository.autoTransferRows()) {
    final internal = isInternalTransfer(row.type, row.merchant, ownNames);
    if (internal != row.isInternal) changes[internal]!.add(row.id);
  }
  for (final MapEntry(key: value, value: ids) in changes.entries) {
    if (ids.isNotEmpty) await repository.setAutoInternal(ids, value);
  }
}
