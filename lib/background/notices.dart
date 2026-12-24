import '../core/formatters.dart';
import '../data/bills.dart';
import '../data/budget.dart';
import '../data/dashboard_stats.dart';
import '../data/models.dart';
import '../parsers/bank_parser.dart';

/// Saluran Android; pengguna bisa mematikannya satu per satu di Pengaturan HP.
enum NoticeChannel {
  transactions('transaksi', 'Transaksi baru'),
  budget('anggaran', 'Anggaran'),
  bill('tagihan', 'Tagihan rutin');

  const NoticeChannel(this.id, this.label);
  final String id;
  final String label;
}

/// Layar yang dibuka saat notifikasi diketuk (indeks tab di AppShell).
enum NoticeTarget { dashboard, transactions, review, settings }

class Notice {
  const Notice({
    required this.channel,
    required this.target,
    required this.title,
    required this.body,
    required this.publicTitle,
    this.lines = const [],
  });

  final NoticeChannel channel;
  final NoticeTarget target;
  final String title;
  final String body;

  /// Baris saat notifikasi dibuka penuh.
  final List<String> lines;

  /// Teks layar kunci bila HP menyembunyikan isi sensitif: tanpa nominal, nama,
  /// atau kategori. Bila pengguna memilih menampilkan semua isi, Android memakai
  /// teks lengkapnya.
  final String publicTitle;
}

/// Paling banyak sekian transaksi ditulis satu per satu.
const maxNoticeLines = 5;

/// Satu notifikasi untuk hasil satu run; null bila tidak ada yang perlu dikabarkan.
/// [fresh] baris email yang baru masuk; transfer internal tidak dihitung.
Notice? transactionsNotice(List<Txn> fresh, int toReview) {
  final items = [
    for (final t in fresh)
      if (!t.isInternal && !t.manual) t,
  ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
  final review = toReview == 0 ? null : '$toReview email perlu dicek';
  if (items.isEmpty) {
    if (review == null) return null;
    return Notice(
      channel: NoticeChannel.transactions,
      target: NoticeTarget.review,
      title: review,
      body: 'Ketuk untuk melihatnya.',
      publicTitle: 'Ada email yang perlu dicek',
    );
  }
  String line(Txn t) => t.isRefund
      ? 'Refund ${Fmt.rupiah(t.amount)} · ${t.title}'
      : '${Fmt.rupiah(t.amount)} · ${t.title}';
  // Hanya uang keluar: refund tidak mengurangi. Top-up yang sudah terpakai tidak
  // dihitung dua kali, seperti di aplikasi.
  final total = netTotal(items.where((t) => t.direction == Direction.out));
  final single = items.length == 1;
  final rest = items.length - maxNoticeLines;
  final title = single
      ? line(items.first)
      : total > 0
      ? '${items.length} transaksi baru · ${Fmt.rupiah(total)}'
      : '${items.length} transaksi baru';
  final lines = [
    if (!single)
      for (final t in items.take(maxNoticeLines)) line(t),
    if (rest > 0) '+$rest lainnya',
    ?review,
  ];
  return Notice(
    channel: NoticeChannel.transactions,
    target: NoticeTarget.transactions,
    title: title,
    body: single ? review ?? 'Transaksi baru' : line(items.first),
    lines: lines,
    publicTitle: 'Ada transaksi baru',
  );
}

Notice budgetNotice(List<BudgetAlert> alerts, String Function(String categoryId) name) => Notice(
  channel: NoticeChannel.budget,
  target: NoticeTarget.dashboard,
  title: 'Anggaran',
  body: budgetAlertMessage(alerts, name),
  publicTitle: 'Ada kabar anggaran',
);

/// Satu notifikasi untuk semua yang segera jatuh tempo; [due] tidak kosong.
Notice billNotice(List<BillView> due) {
  String when(BillView v) => switch (v.days) {
    0 => 'hari ini',
    1 => 'besok',
    final days => '$days hari lagi',
  };
  String about(BillView v) {
    final amount = billAmountText(v);
    final date = 'perkiraan ${billDate(v.due!)}.';
    return amount == null ? 'Perkiraan ${billDate(v.due!)}.' : 'S${amount.substring(1)}, $date';
  }

  final single = due.length == 1;
  final lines = [
    if (!single)
      for (final v in due.take(maxNoticeLines))
        [v.bill.name, when(v), ?billAmountText(v)].join(' · '),
    if (due.length > maxNoticeLines) '+${due.length - maxNoticeLines} lainnya',
  ];
  return Notice(
    channel: NoticeChannel.bill,
    target: NoticeTarget.dashboard,
    title: single
        ? '${due.first.bill.name} jatuh tempo ${when(due.first)}'
        : '${due.length} tagihan segera jatuh tempo',
    body: single ? about(due.first) : lines.first,
    lines: lines,
    publicTitle: 'Ada tagihan yang jatuh tempo',
  );
}

const gmailNoticeTitle = 'Izin Gmail perlu diperbarui';

/// Dikirim paling banyak sekali sampai izinnya beres.
Notice gmailNotice({required bool mismatch}) => Notice(
  channel: NoticeChannel.transactions,
  target: NoticeTarget.settings,
  title: gmailNoticeTitle,
  body: mismatch
      ? 'Gmail yang terhubung bukan akun Tally. Buka Tally untuk menggantinya.'
      : 'Buka Tally, lalu ketuk Sinkronkan.',
  publicTitle: gmailNoticeTitle,
);
