/// Aturan tagihan rutin bulanan. Murni: tanpa Flutter dan tanpa I/O.
///
/// Jatuh tempo dan status tidak disimpan; dihitung dari transaksi dan baris
/// `bills`. Tanggal adalah hari kalender WIB (jam dibuang, disimpan sebagai UTC
/// agar selisih hari tidak terganggu jam musim panas di perangkat), nominal
/// dalam sen.
library;

import 'package:intl/intl.dart';

import '../core/formatters.dart';
import '../core/language.dart';
import '../core/limits.dart';
import 'categorizer.dart';
import 'models.dart';
import '../parsers/bank_parser.dart';

/// Syarat saran: minimal sekian pembayaran, setiap jeda dalam rentang ini.
const minBillPayments = 3;
const minBillGap = 25;
const maxBillGap = 35;

/// Pembayaran terakhir paling lama sekian hari yang lalu.
const billRecentDays = 45;

/// Lewat sampai sekian hari masih "belum tercatat"; sesudahnya periode berikutnya.
const billOverdueDays = 10;

/// Pengingat mulai sekian hari sebelum jatuh tempo.
const billRemindDays = 2;

/// "Tandai sudah dibayar" hanya sejauh ini sebelum jatuh tempo: lebih awal dari
/// itu pembayarannya terhitung untuk periode sebelumnya.
const billMarkDays = 14;

DateTime billDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int _between(DateTime from, DateTime to) => billDay(to).difference(billDay(from)).inDays;

int _cents(double value) => (value * 100).round();

/// Tanggal [day] di bulan itu, dipotong ke akhir bulan; [month] boleh meluap.
DateTime _monthDate(int year, int month, int day) {
  final last = DateTime.utc(year, month + 1, 0);
  return DateTime.utc(last.year, last.month, day < last.day ? day : last.day);
}

class Bill {
  const Bill({
    this.id,
    required this.name,
    this.pattern,
    this.amount,
    this.dueDay,
    this.ignored = false,
    this.lastPaidOn,
    required this.createdOn,
  });

  factory Bill.fromRow(Map<String, dynamic> r, {required DateTime createdOn}) => Bill(
    id: r['id'] as String,
    name: r['name'] as String,
    pattern: r['pattern'] as String?,
    amount: (r['amount'] as num?)?.toDouble(),
    dueDay: (r['due_day'] as num?)?.toInt(),
    ignored: r['status'] == 'ignored',
    lastPaidOn: r['last_paid_on'] == null
        ? null
        : billDay(DateTime.parse(r['last_paid_on'] as String)),
    createdOn: billDay(createdOn),
  );

  /// null = belum tersimpan.
  final String? id;
  final String name;

  /// Kunci merchant (`ruleKey`); null untuk tagihan yang diisi sendiri.
  final String? pattern;

  /// Hanya tagihan isian sendiri.
  final double? amount;
  final int? dueDay;

  /// Saran yang ditolak atau tagihan berpola yang dihapus.
  final bool ignored;
  final DateTime? lastPaidOn;
  final DateTime createdOn;

  Bill copyWith({
    String? id,
    String? name,
    double? amount,
    int? dueDay,
    bool? ignored,
    DateTime? Function()? lastPaidOn,
  }) => Bill(
    id: id ?? this.id,
    name: name ?? this.name,
    pattern: pattern,
    amount: amount ?? this.amount,
    dueDay: dueDay ?? this.dueDay,
    ignored: ignored ?? this.ignored,
    lastPaidOn: lastPaidOn == null ? this.lastPaidOn : lastPaidOn(),
    createdOn: createdOn,
  );
}

typedef _Payment = ({DateTime day, int cents, String title});

/// Pembayaran keluar per kunci merchant, terlama dulu.
Map<String, List<_Payment>> _payments(Iterable<Txn> transactions) {
  final out = <String, List<_Payment>>{};
  for (final t in transactions) {
    if (t.direction != Direction.out || t.isInternal || t.isRefund) continue;
    final merchant = t.merchant;
    if (merchant == null) continue;
    final key = ruleKey(merchant);
    if (key.isEmpty) continue;
    (out[key] ??= []).add((day: billDay(t.occurredAt), cents: _cents(t.amount), title: t.title));
  }
  for (final list in out.values) {
    list.sort((a, b) => a.day.compareTo(b.day));
  }
  return out;
}

/// Tanggal (1..31) yang biasa: yang paling sering, bila seri yang terbaru. Bila
/// semuanya beda, nilai tengah dihitung melingkar di sekitar yang terakhir,
/// agar 31, 1, 2 tidak menjadi 2.
int _usualDay(List<DateTime> days) {
  final count = <int, int>{};
  for (final d in days) {
    count[d.day] = (count[d.day] ?? 0) + 1;
  }
  var best = days.last.day;
  for (final d in days.reversed) {
    if (count[d.day]! > count[best]!) best = d.day;
  }
  if (count[best]! > 1) return best;
  final last = days.last.day;
  final around = [for (final d in days) last + (d.day - last + 15) % 31 - 15]..sort();
  return (around[(around.length - 1) ~/ 2] - 1) % 31 + 1;
}

/// Jeda empat minggu (paket 28 hari) bila tiga jeda terakhir 26..29; selain itu null.
int? _fixedPeriod(List<DateTime> days) {
  if (days.length < 4) return null;
  final gaps = [
    for (var i = days.length - 3; i < days.length; i++) _between(days[i - 1], days[i]),
  ];
  if (gaps.any((g) => g < 26 || g > 29)) return null;
  return (gaps..sort())[1];
}

/// Urutan tanggal jatuh tempo satu tagihan.
typedef _Cycle = ({
  DateTime Function(DateTime due) next,
  DateTime Function(DateTime due) previous,

  /// Jatuh tempo yang paling dekat dengan sebuah pembayaran.
  DateTime Function(DateTime paid) nearest,
});

_Cycle _monthly(int day) => (
  next: (d) => _monthDate(d.year, d.month + 1, day),
  previous: (d) => _monthDate(d.year, d.month - 1, day),
  nearest: (paid) {
    var best = _monthDate(paid.year, paid.month + 1, day);
    for (final offset in const [0, -1]) {
      final candidate = _monthDate(paid.year, paid.month + offset, day);
      if (_between(candidate, paid).abs() < _between(best, paid).abs()) best = candidate;
    }
    return best;
  },
);

_Cycle _every(int days) => (
  next: (d) => d.add(Duration(days: days)),
  previous: (d) => d.subtract(Duration(days: days)),
  nearest: (paid) => paid,
);

enum BillState { overdue, today, upcoming, paid, stopped, unknown }

/// Satu tagihan aktif pada satu hari.
class BillView {
  const BillView({
    required this.bill,
    required this.state,
    this.due,
    this.days = 0,
    this.paidOn,
    this.cents,
    this.canMark = false,
    this.undoTo,
  });

  final Bill bill;
  final BillState state;

  /// Jatuh tempo berikutnya; null bila berhenti atau belum ada pembayaran.
  final DateTime? due;

  /// Hari sampai [due]; negatif bila lewat.
  final int days;

  /// Pembayaran terakhir (transaksi atau tanda), bila ada.
  final DateTime? paidOn;

  /// Perkiraan nominal dalam sen; null bila belum diketahui.
  final int? cents;

  /// "Tandai sudah dibayar" berpengaruh.
  final bool canMark;

  /// Bila ada tanda yang bisa dibatalkan: nilai `last_paid_on` sesudahnya.
  final ({DateTime? lastPaidOn})? undoTo;
}

BillView _billView(Bill bill, List<_Payment> payments, DateTime today) {
  final days = [for (final p in payments) p.day];
  final marked = bill.lastPaidOn;
  final lastSeen = days.isEmpty ? null : days.last;
  final paidOn = marked != null && (lastSeen == null || marked.isAfter(lastSeen))
      ? marked
      : lastSeen;
  final cents = bill.pattern != null && payments.isNotEmpty
      ? payments.last.cents
      : bill.amount == null
      ? null
      : _cents(bill.amount!);

  final _Cycle cycle;
  DateTime due;
  if (bill.pattern == null) {
    cycle = _monthly(bill.dueDay!);
    if (paidOn == null) {
      final created = bill.createdOn;
      due = _monthDate(created.year, created.month, bill.dueDay!);
      if (due.isBefore(created)) due = cycle.next(due);
    } else {
      due = cycle.next(cycle.nearest(paidOn));
    }
  } else {
    if (paidOn == null) {
      return BillView(bill: bill, state: BillState.unknown, cents: cents, canMark: true);
    }
    final period = _fixedPeriod(days);
    cycle = period != null ? _every(period) : _monthly(_usualDay(days.isEmpty ? [paidOn] : days));
    due = cycle.next(cycle.nearest(paidOn));
  }

  ({DateTime? lastPaidOn})? undoTo;
  // Hanya tanda yang masih menentukan, dan yang baru.
  if (marked != null && marked == paidOn && _between(marked, today) <= 31) {
    final before = bill.pattern != null ? null : cycle.previous(cycle.nearest(marked));
    undoTo = (lastPaidOn: before == null || before.isBefore(bill.createdOn) ? null : before);
  }

  var missed = 0;
  while (_between(due, today) > billOverdueDays) {
    if (++missed == 2) {
      return BillView(
        bill: bill,
        state: BillState.stopped,
        paidOn: paidOn,
        cents: cents,
        canMark: true,
        undoTo: undoTo,
      );
    }
    due = cycle.next(due);
  }

  final left = _between(today, due);
  final endOfMonth = DateTime.utc(today.year, today.month + 1, 0);
  bool thisMonth(DateTime d) => d.year == today.year && d.month == today.month;
  final paid =
      paidOn != null &&
      (thisMonth(paidOn) || thisMonth(cycle.nearest(paidOn))) &&
      due.isAfter(endOfMonth) &&
      left > billRemindDays;
  return BillView(
    bill: bill,
    state: paid
        ? BillState.paid
        : left < 0
        ? BillState.overdue
        : left == 0
        ? BillState.today
        : BillState.upcoming,
    due: due,
    days: left,
    paidOn: paidOn,
    cents: cents,
    canMark: left <= billMarkDays,
    undoTo: undoTo,
  );
}

int _order(BillState s) => switch (s) {
  BillState.overdue => 0,
  BillState.today || BillState.upcoming => 1,
  BillState.paid => 2,
  BillState.stopped || BillState.unknown => 3,
};

/// Semua tagihan aktif: yang lewat, lalu yang terdekat, lalu yang sudah dibayar,
/// lalu yang berhenti.
List<BillView> billViews(Iterable<Bill> bills, Iterable<Txn> transactions, DateTime now) {
  final today = billDay(now);
  final payments = _payments(transactions);
  return [
    for (final b in bills)
      if (!b.ignored) _billView(b, payments[b.pattern] ?? const [], today),
  ]..sort((a, b) {
    final byState = _order(a.state).compareTo(_order(b.state));
    if (byState != 0) return byState;
    final byDays = a.days.compareTo(b.days);
    return byDays != 0 ? byDays : a.bill.name.compareTo(b.bill.name);
  });
}

/// Yang tampil di Ringkasan.
List<BillView> currentBills(List<BillView> views) => [
  for (final v in views)
    if (v.state != BillState.stopped && v.state != BillState.unknown) v,
];

class BillSuggestion {
  const BillSuggestion({
    required this.pattern,
    required this.name,
    required this.day,
    required this.minCents,
    required this.maxCents,
    required this.lastPaid,
  });

  final String pattern;
  final String name;

  /// Tanggal yang biasa.
  final int day;
  final int minCents, maxCents;
  final DateTime lastPaid;

  String get title =>
      tr('$name sepertinya tagihan bulanan', '$name looks like a monthly bill');

  String get detail {
    final low = _estimate(minCents), high = _estimate(maxCents);
    final range = low == high ? low : tr('$low sampai $high', '$low to $high');
    return tr('Dibayar sekitar tanggal $day, $range.', 'Paid around the ${ordinal(day)}, $range.');
  }
}

/// Merchant yang dibayar seperti tagihan bulanan dan belum dijawab; yang paling
/// baru dibayar lebih dulu.
List<BillSuggestion> detectBills(
  Iterable<Txn> transactions,
  Iterable<Bill> bills,
  DateTime now,
) {
  final today = billDay(now);
  final known = {for (final b in bills) ?b.pattern};
  final out = <BillSuggestion>[];
  for (final MapEntry(key: pattern, value: list) in _payments(transactions).entries) {
    if (known.contains(pattern) || list.length < minBillPayments) continue;
    if (_between(list.last.day, today) > billRecentDays) continue;
    var regular = true;
    var low = list.first.cents, high = low;
    for (var i = 1; i < list.length && regular; i++) {
      final gap = _between(list[i - 1].day, list[i].day);
      regular = gap >= minBillGap && gap <= maxBillGap;
      if (list[i].cents < low) low = list[i].cents;
      if (list[i].cents > high) high = list[i].cents;
    }
    // Paling besar 1,5 kali paling kecil.
    if (!regular || high * 2 > low * 3) continue;
    out.add(
      BillSuggestion(
        pattern: pattern,
        name: clip(list.last.title, maxBillName)!.trim(),
        day: _usualDay([for (final p in list) p.day]),
        minCents: low,
        maxCents: high,
        lastPaid: list.last.day,
      ),
    );
  }
  return out..sort((a, b) {
    final byDate = b.lastPaid.compareTo(a.lastPaid);
    return byDate != 0 ? byDate : a.pattern.compareTo(b.pattern);
  });
}

String _money(int cents) => Fmt.rupiah(cents / 100);

/// Perkiraan untuk ditampilkan: mulai Rp 10.000 dibulatkan ke Rp 1.000 terdekat.
/// Hanya tampilan; hitungan dan yang tersimpan tetap persis.
String _estimate(int cents) =>
    _money(cents < 1000000 ? cents : (cents + 50000) ~/ 100000 * 100000);

/// "sekitar Rp 308.000", atau null bila nominalnya belum diketahui. Nominal yang
/// diisi pengguna sendiri bukan perkiraan dari pembayaran, jadi tampil persis.
String? billAmountText(BillView v) {
  final cents = v.cents;
  if (cents == null) return null;
  final amount = v.bill.pattern == null ? _money(cents) : _estimate(cents);
  return tr('sekitar $amount', 'about $amount');
}

String billDate(DateTime d) => DateFormat('d MMM', dateLocale).format(d);

/// Keterangan di kanan baris; selalu kata-kata, tidak hanya warna.
String billStatusText(BillView v) => switch (v.state) {
  BillState.overdue => tr('Lewat ${-v.days} hari, belum tercatat',
      '${plural(-v.days, 'day')} overdue, not recorded'),
  BillState.today => tr('Hari ini', 'Today'),
  BillState.upcoming => v.days == 1
      ? tr('Besok', 'Tomorrow')
      : tr('${v.days} hari lagi', 'In ${v.days} days'),
  BillState.paid => tr('Dibayar ${billDate(v.paidOn!)}', 'Paid ${billDate(v.paidOn!)}'),
  BillState.stopped => tr('Sepertinya sudah berhenti', 'Seems to have stopped'),
  BillState.unknown => tr('Belum ada pembayaran', 'No payment yet'),
};

/// Satu kalimat di atas daftar di Ringkasan.
String billSummary(List<BillView> views, DateTime now) {
  final endOfMonth = DateTime.utc(now.year, now.month + 1, 0);
  var cents = 0;
  var open = false;
  var paid = false;
  for (final v in currentBills(views)) {
    if (v.state == BillState.paid) {
      paid = true;
    } else if (!v.due!.isAfter(endOfMonth)) {
      open = true;
      cents += v.cents ?? 0;
    }
  }
  if (open) {
    return tr('Sekitar ${_estimate(cents)} lagi bulan ini',
        'About ${_estimate(cents)} still due this month');
  }
  return paid
      ? tr('Semua tagihan bulan ini sudah dibayar', "This month's bills are all paid")
      : tr('Tidak ada tagihan lagi bulan ini', 'No more bills this month');
}

/// Yang perlu diingatkan: jatuh tempo 0 sampai [billRemindDays] hari lagi.
List<BillView> billsToRemind(List<BillView> views) => [
  for (final v in views)
    if ((v.state == BillState.today || v.state == BillState.upcoming) && v.days <= billRemindDays)
      v,
];
