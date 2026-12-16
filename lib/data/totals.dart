import '../parsers/bank_parser.dart';

/// Total pengeluaran: semua `out` yang bukan transfer ke rekening sendiri,
/// dikurangi refund yang masuk.
double spendingTotal(
    Iterable<({double amount, TxType type, Direction direction, bool isInternal})> items) {
  var cents = 0;
  for (final t in items) {
    final value = (t.amount * 100).round();
    if (t.direction == Direction.out && !t.isInternal) cents += value;
    if (t.direction == Direction.inbound && t.type == TxType.refund) cents -= value;
  }
  return cents / 100;
}
