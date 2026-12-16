import '../parsers/bank_parser.dart';

/// Potongan nama lebih pendek dari ini terlalu ambigu untuk dianggap nama
/// sendiri yang terpotong (nama persis tetap cocok berapa pun panjangnya).
const _minTruncatedLength = 8;

String normalizeName(String name) =>
    name.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// Transfer ke rekening sendiri: penerima = nama pemilik atau alias, persis
/// atau terpotong (prefix) seperti yang ditulis bank.
bool isInternalTransfer(TxType type, String? recipient, Iterable<String?> ownNames) {
  const types = {TxType.transfer, TxType.bifast, TxType.topup};
  if (!types.contains(type) || recipient == null) return false;
  final r = normalizeName(recipient);
  if (r.isEmpty) return false;
  return ownNames.whereType<String>().map(normalizeName).any(
      (own) => own == r || (r.length >= _minTruncatedLength && own.startsWith(r)));
}
