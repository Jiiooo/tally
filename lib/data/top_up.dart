/// Top-up dompet digital dari bank dihitung sebagai pengeluaran, tetapi belanja
/// dari dompet yang sama di bulan yang sama "memakai" top-up itu, sehingga uang
/// yang sama tidak terhitung dua kali. Dihitung saat dibaca; baris tidak diubah.
library;

import 'dart:math';

import '../parsers/bank_parser.dart';
import 'models.dart';

final _wallet = RegExp(r'^(?:topup|isi)?(gopay|ovo|dana|shopeepay)(?:topup)?$');
const _topUpWords = {'top', 'up', 'topup', 'isi', 'saldo'};
const _neutralWords = {'customer', 'cash', 'va'};

/// Dompet tujuan bila [t] adalah top-up dari bank, selain itu null.
///
/// Sengaja ketat: seluruh nama penerima harus berupa nama dompet dan kata
/// top-up (angka dan nomor tersamar diabaikan), jadi "Dana Pensiun" atau nama
/// orang tidak cocok. "DANA"/"OVO" tanpa kata top-up bisa jadi nama orang,
/// sehingga hanya diterima bila email menyebutnya top-up.
Bank? topUpWallet(Txn t) {
  if (t.direction != Direction.out || t.isInternal || !t.bank.isBank) return null;
  final words = (t.merchant ?? '')
      .toLowerCase()
      // Hanya "go-pay", "shopee pay", "top-up" yang disambung; "GOPAY-0812..." tetap dipisah.
      .replaceAllMapped(RegExp(r'\b(go|shopee)[- ]pay\b'), (m) => '${m[1]}pay')
      .replaceAll(RegExp(r'\btop-up\b'), 'topup')
      .split(RegExp(r'[^a-z0-9*•]+'))
      .where((w) => w.isNotEmpty && !RegExp(r'[0-9]|^[x*•]+$').hasMatch(w));
  final found = <String>{};
  var saysTopUp = false;
  for (final word in words) {
    final name = _wallet.firstMatch(word)?.group(1);
    if (name != null) {
      found.add(name);
      saysTopUp |= name != word;
    } else if (_topUpWords.contains(word)) {
      saysTopUp = true;
    } else if (!_neutralWords.contains(word)) {
      return null;
    }
  }
  if (found.length != 1) return null;
  final wallet = Bank.fromDb(found.single);
  if (!saysTopUp) {
    // Catatan manual bawaannya QRIS, jadi jenisnya tidak dipakai untuk menolak.
    if (!t.manual && (t.type == TxType.qris || t.type == TxType.card)) return null;
    if ((wallet == Bank.dana || wallet == Bank.ovo) && t.type != TxType.topup) return null;
  }
  return wallet;
}

int _cents(double value) => (value * 100).round();

/// [transactions] dengan `covered` terisi, urutan tetap. Per bulan kalender
/// (WIB) dan per dompet, tanpa sisa dibawa ke bulan lain: belanja (dikurangi
/// refund) memakai top-up tertua lebih dulu. Biaya top-up selalu terhitung.
///
/// Harus diberi semua sumber sekaligus; saring per bank sesudahnya.
List<Txn> applyTopUps(Iterable<Txn> transactions) {
  final rows = transactions.toList();
  (int, int, Bank) key(Txn t, Bank wallet) => (t.occurredAt.year, t.occurredAt.month, wallet);

  final spent = <(int, int, Bank), int>{};
  for (final t in rows) {
    if (t.bank.isBank || t.bank == Bank.unknown || t.isInternal) continue;
    final sign = t.direction == Direction.out
        ? 1
        : t.isRefund
            ? -1
            : 0;
    spent.update(key(t, t.bank), (v) => v + sign * _cents(t.amount),
        ifAbsent: () => sign * _cents(t.amount));
  }

  final topUps = [
    for (var i = 0; i < rows.length; i++)
      if (topUpWallet(rows[i]) case final wallet?) (index: i, wallet: wallet),
  ]..sort((a, b) {
      final byTime = rows[a.index].occurredAt.compareTo(rows[b.index].occurredAt);
      return byTime != 0 ? byTime : rows[a.index].id.compareTo(rows[b.index].id);
    });

  final covered = <int, ({int cents, Bank wallet})>{};
  for (final (:index, :wallet) in topUps) {
    final t = rows[index];
    final left = spent[key(t, wallet)] ?? 0;
    final used = min(left, _cents(t.amount) - _cents(t.fee));
    if (used <= 0) continue;
    spent[key(t, wallet)] = left - used;
    covered[index] = (cents: used, wallet: wallet);
  }

  return [
    for (var i = 0; i < rows.length; i++)
      rows[i].withCovered((covered[i]?.cents ?? 0) / 100, covered[i]?.wallet),
  ];
}
