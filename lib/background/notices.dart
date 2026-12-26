import '../core/formatters.dart';
import '../core/language.dart';
import '../data/bills.dart';
import '../data/budget.dart';
import '../data/dashboard_stats.dart';
import '../data/models.dart';
import '../parsers/bank_parser.dart';

/// Saluran Android; pengguna bisa mematikannya satu per satu di Pengaturan HP.
enum NoticeChannel {
  transactions('transaksi'),
  budget('anggaran'),
  bill('tagihan');

  const NoticeChannel(this.id);

  /// Tetap; hanya nama tampilannya yang mengikuti bahasa.
  final String id;

  String get label => switch (this) {
    transactions => tr('Transaksi baru', 'New transactions'),
    budget => tr('Anggaran', 'Budget'),
    bill => tr('Tagihan rutin', 'Recurring bills'),
  };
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
  final review = toReview == 0
      ? null
      : tr('$toReview email perlu dicek', '${plural(toReview, 'email')} to review');
  if (items.isEmpty) {
    if (review == null) return null;
    return Notice(
      channel: NoticeChannel.transactions,
      target: NoticeTarget.review,
      title: review,
      body: tr('Ketuk untuk melihatnya.', 'Tap to have a look.'),
      publicTitle: tr('Ada email yang perlu dicek', 'You have emails to review'),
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
      ? '${_newCount(items.length)} · ${Fmt.rupiah(total)}'
      : _newCount(items.length);
  final lines = [
    if (!single)
      for (final t in items.take(maxNoticeLines)) line(t),
    if (rest > 0) tr('+$rest lainnya', '+$rest more'),
    ?review,
  ];
  return Notice(
    channel: NoticeChannel.transactions,
    target: NoticeTarget.transactions,
    title: title,
    body: single ? review ?? tr('Transaksi baru', 'New transaction') : line(items.first),
    lines: lines,
    publicTitle: tr('Ada transaksi baru', 'You have new transactions'),
  );
}

String _newCount(int n) => tr('$n transaksi baru', plural(n, 'new transaction'));

Notice budgetNotice(List<BudgetAlert> alerts, String Function(String categoryId) name) => Notice(
  channel: NoticeChannel.budget,
  target: NoticeTarget.dashboard,
  title: tr('Anggaran', 'Budget'),
  body: budgetAlertMessage(alerts, name),
  publicTitle: tr('Ada kabar anggaran', 'You have a budget update'),
);

/// Satu notifikasi untuk semua yang segera jatuh tempo; [due] tidak kosong.
Notice billNotice(List<BillView> due) {
  String when(BillView v) => switch (v.days) {
    0 => tr('hari ini', 'today'),
    1 => tr('besok', 'tomorrow'),
    final days => tr('$days hari lagi', 'in $days days'),
  };
  String about(BillView v) {
    final amount = billAmountText(v);
    final date = billDate(v.due!);
    // billAmountText berawalan huruf kecil ("sekitar …", "about …").
    return amount == null
        ? tr('Perkiraan $date.', 'Expected $date.')
        : '${amount[0].toUpperCase()}${amount.substring(1)}, ${tr('perkiraan $date.', 'expected $date.')}';
  }

  final single = due.length == 1;
  final lines = [
    if (!single)
      for (final v in due.take(maxNoticeLines))
        [v.bill.name, when(v), ?billAmountText(v)].join(' · '),
    if (due.length > maxNoticeLines)
      tr('+${due.length - maxNoticeLines} lainnya', '+${due.length - maxNoticeLines} more'),
  ];
  return Notice(
    channel: NoticeChannel.bill,
    target: NoticeTarget.dashboard,
    title: single
        ? tr('${due.first.bill.name} jatuh tempo ${when(due.first)}',
            '${due.first.bill.name} is due ${when(due.first)}')
        : tr('${due.length} tagihan segera jatuh tempo', '${due.length} bills due soon'),
    body: single ? about(due.first) : lines.first,
    lines: lines,
    publicTitle: tr('Ada tagihan yang jatuh tempo', 'You have a bill coming due'),
  );
}

String get gmailNoticeTitle => tr('Izin Gmail perlu diperbarui', 'Gmail access needs updating');

/// Dikirim paling banyak sekali sampai izinnya beres.
Notice gmailNotice({required bool mismatch}) => Notice(
  channel: NoticeChannel.transactions,
  target: NoticeTarget.settings,
  title: gmailNoticeTitle,
  body: mismatch
      ? tr('Gmail yang terhubung bukan akun Tally. Buka Tally untuk menggantinya.',
          "The connected Gmail isn't your Tally account. Open Tally to change it.")
      : tr('Buka Tally, lalu ketuk Sinkronkan.', 'Open Tally, then tap Sync.'),
  publicTitle: gmailNoticeTitle,
);
