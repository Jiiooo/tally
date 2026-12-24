import 'package:expense_tracker/background/notices.dart';
import 'package:expense_tracker/background/notifier.dart';
import 'package:expense_tracker/data/budget.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tally_notify/tally_notify.dart';

import '../support/fake_ledger.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));
  final at = DateTime(2026, 12, 15, 12);

  test('satu transaksi: nominal dan merchant; layar kunci tanpa keduanya', () {
    final n = transactionsNotice([txn('1', 45000, at, merchant: 'Warung Contoh')], 0)!;
    expect(n.title, 'Rp 45.000 · Warung Contoh');
    expect(n.body, 'Transaksi baru');
    expect(n.lines, isEmpty);
    expect((n.target, n.publicTitle), (NoticeTarget.transactions, 'Ada transaksi baru'));
  });

  test('beberapa: jumlah, total pengeluaran, paling banyak lima baris', () {
    final n = transactionsNotice([
      for (var i = 1; i <= 7; i++) txn('$i', 10000.0 * i, at.add(Duration(minutes: i))),
    ], 0)!;
    expect(n.title, '7 transaksi baru · Rp 280.000');
    expect(n.lines, hasLength(maxNoticeLines + 1));
    expect(n.lines.first, startsWith('Rp 70.000'), reason: 'terbaru dulu');
    expect(n.lines.last, '+2 lainnya');
  });

  test('refund ditandai dan tidak ikut total', () {
    final refund = txn('r', 20000, at, merchant: 'Toko Rekaan', type: TxType.refund);
    expect(transactionsNotice([refund], 0)!.title, 'Refund Rp 20.000 · Toko Rekaan');
    final both = transactionsNotice([refund, txn('1', 50000, at)], 0)!;
    expect(both.title, '2 transaksi baru · Rp 50.000');
    expect(transactionsNotice([refund, refund], 0)!.title, '2 transaksi baru');
  });

  test('total memakai angka aplikasi: top-up yang sudah dibelanjakan tidak dua kali', () {
    final at = DateTime(2026, 12, 15);
    final topUp = txn('t', 100000, at, merchant: 'GOPAY TOP UP').withCovered(100000, Bank.gopay);
    final spend = txn('s', 100000, at, merchant: 'Warung Contoh', bank: Bank.gopay);
    expect(transactionsNotice([topUp, spend], 0)!.title, '2 transaksi baru · Rp 100.000');
  });

  test('transfer internal dan catatan manual tidak dikabarkan', () {
    expect(
      transactionsNotice([txn('1', 5000, at, internal: true), txn('2', 5000, at, manual: true)], 0),
      isNull,
    );
    expect(transactionsNotice(const [], 0), isNull);
  });

  test('perlu dicek: baris sendiri, atau notifikasi sendiri', () {
    final withItem = transactionsNotice([txn('1', 45000, at)], 2)!;
    expect(withItem.body, '2 email perlu dicek');
    final alone = transactionsNotice(const [], 1)!;
    expect((alone.title, alone.target), ('1 email perlu dicek', NoticeTarget.review));
    expect(alone.publicTitle, 'Ada email yang perlu dicek');
  });

  test('versi layar kunci tidak pernah memuat angka, merchant, atau kategori', () {
    final notices = [
      transactionsNotice([txn('1', 45000, at, merchant: 'Warung Contoh')], 3)!,
      transactionsNotice(const [], 3)!,
      budgetNotice(const [
        (status: BudgetStatus(categoryId: 'food', limit: 100000, spent: 150000), threshold: 100),
      ], (_) => 'Makan & Minum'),
      gmailNotice(mismatch: false),
      gmailNotice(mismatch: true),
    ];
    for (final n in notices) {
      expect(
        n.publicTitle,
        isNot(anyOf(contains(RegExp(r'\d')), contains('Warung'), contains('Makan'))),
      );
    }
    expect(notices[2].channel, NoticeChannel.budget);
    expect(notices[2].body, contains('Makan & Minum'));
  });

  group('kanal tally/notify', () {
    final calls = <MethodCall>[];
    Object? answer;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      calls.clear();
      answer = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        TallyNotify.channel,
        (call) async {
          calls.add(call);
          return answer;
        },
      );
    });

    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(TallyNotify.channel, null),
    );

    test('show mengirim saluran, versi publik, dan tujuan', () async {
      expect(await const PlatformNotifier().show(gmailNotice(mismatch: false)), isTrue);
      final args = calls.single.arguments as Map;
      expect(args['channelId'], 'transaksi');
      expect(args['publicTitle'], gmailNoticeTitle);
      expect(args['target'], 'settings');
      expect(args['id'], isA<int>());
    });

    test('openAutoStart memanggil kanal tanpa argumen dan meneruskan jawabannya', () async {
      expect(await const PlatformNotifier().openAutoStart(), isTrue);
      expect((calls.single.method, calls.single.arguments), ('openAutoStart', null));
      answer = false;
      expect(await const PlatformNotifier().openAutoStart(), isFalse);
    });

    test('jawaban kosong dianggap tidak tampil; tujuan asing diabaikan', () async {
      answer = null;
      expect(await const PlatformNotifier().enabled(), isFalse);
      answer = 'review';
      expect(await const PlatformNotifier().launchTarget(), NoticeTarget.review);
      answer = 'hapus-semua';
      expect(await const PlatformNotifier().launchTarget(), isNull);
    });

    test('ketukan dari sisi Android diteruskan', () async {
      final taps = <NoticeTarget>[];
      const PlatformNotifier().onTap(taps.add);
      for (final target in ['transactions', 'asing']) {
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              TallyNotify.channel.name,
              const StandardMethodCodec().encodeMethodCall(MethodCall('open', target)),
              (_) {},
            );
      }
      expect(taps, [NoticeTarget.transactions]);
      const PlatformNotifier().onTap(null);
    });
  });
}
