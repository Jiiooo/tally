import 'dart:async';
import 'dart:io';

import 'package:expense_tracker/auth/session_guard.dart';
import 'package:expense_tracker/auth/session_store.dart';
import 'package:expense_tracker/background/background_run.dart';
import 'package:expense_tracker/background/background_state.dart';
import 'package:expense_tracker/background/isolate_lock.dart';
import 'package:expense_tracker/background/notices.dart';
import 'package:expense_tracker/core/language.dart';
import 'package:expense_tracker/auth/account_deletion.dart';
import 'package:expense_tracker/data/bill_watch.dart';
import 'package:expense_tracker/data/bills.dart';
import 'package:expense_tracker/data/budget_watch.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/gmail/gmail_client.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis_auth/googleapis_auth.dart' show AccessDeniedException;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../support/auth_server.dart';
import '../support/fake_background.dart';
import '../support/fake_ledger.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

/// Baris yang disimpan sync langsung terlihat oleh pembacaan ledger.
class _Repo extends FakeRepo {
  _Repo(this.ledger);
  final FakeLedger ledger;

  @override
  Future<bool> insertTransaction(
    ParsedTransaction t, {
    required String gmailMessageId,
    required String? categoryId,
    required bool isInternal,
  }) async {
    final added = await super.insertTransaction(
      t,
      gmailMessageId: gmailMessageId,
      categoryId: categoryId,
      isInternal: isInternal,
    );
    if (added) {
      ledger.items = [
        ...ledger.items,
        Txn(
          id: gmailMessageId,
          bank: t.bank,
          type: t.type,
          amount: t.amount,
          merchant: t.merchant,
          occurredAt: t.occurredAt,
          categoryId: 'food',
          isInternal: isInternal,
          direction: t.direction,
        ),
      ];
    }
    return added;
  }

  @override
  Future<void> insertParseFailure({
    required String gmailMessageId,
    required String sender,
    required String subject,
    DateTime? receivedAt,
  }) async {
    ledger.failures = [
      ...ledger.failures,
      ParseFailure(
        id: gmailMessageId,
        gmailMessageId: gmailMessageId,
        sender: sender,
        subject: subject,
      ),
    ];
  }
}

const _key = 'sb-uji-auth-token';

/// Menghitung berapa kali seluruh riwayat diunduh.
class _CountingLedger extends FakeLedger {
  _CountingLedger() : super(items: []);
  var loads = 0;

  @override
  Future<List<Txn>> transactions() {
    loads++;
    return super.transactions();
  }
}

/// Memberi tahu saat run sampai ke pembacaan anggaran.
class _AskedLedger extends FakeLedger {
  _AskedLedger() : super(items: []);
  final asked = Completer<void>();

  @override
  Future<Map<String, double>> budgets() {
    if (!asked.isCompleted) asked.complete();
    return super.budgets();
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  const store = SessionStore(_key);
  const state = BackgroundState();
  var number = 0;

  late AuthServer server;
  late FakeLedger ledger;
  late _Repo repo;
  late FakeGmail gmail;
  late FakeNotifier notifier;
  late IsolateLock ui, syncLock, notifyLock, sessionLock;
  late Future<GmailClient?> Function(String) connect;
  late List<String> connected;
  late List<String> tokens;
  var closed = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    number++;
    ui = IsolateLock('uji.run.ui$number', probe: const Duration(seconds: 1));
    syncLock = IsolateLock('uji.run.sync$number', probe: const Duration(seconds: 1));
    notifyLock = IsolateLock('uji.run.notify$number', probe: const Duration(seconds: 1));
    sessionLock = IsolateLock('uji.run.session$number');
    server = AuthServer();
    ledger = FakeLedger(items: []);
    repo = _Repo(ledger);
    gmail = FakeGmail(['livin_qris']);
    notifier = FakeNotifier();
    connected = [];
    tokens = [];
    closed = 0;
    connect = (email) async {
      connected.add(email);
      return gmail;
    };
    await store.write(server.sessionJson(0));
    await state.bind('u1');
    await state.setEnabled(true);
    await state.setNotify(true);
  });

  BackgroundRun run({
    Duration deadline = const Duration(minutes: 3),
    DateTime Function()? now,
    http.Client? refresher,
  }) => BackgroundRun(
    store: store,
    refresher: refresher ?? SessionGuard(store, inner: server.client, lock: sessionLock),
    supabaseUrl: 'https://uji.example.com',
    anonKey: 'anon-uji',
    open: (session) {
      tokens.add(session.refreshToken!);
      return (sync: repo, ledger: ledger, close: () async => closed++);
    },
    connect: (email) => connect(email),
    notifier: notifier,
    ui: ui,
    syncLock: syncLock,
    notifyLock: notifyLock,
    deadline: deadline,
    now: now,
  );

  Future<LastRun?> last() async => (await state.read('u1')).last;

  Future<void> expectQuiet() async {
    expect(connected, isEmpty);
    expect(notifier.shown, isEmpty);
    expect(server.calls, 0);
    expect(await last(), isNull);
  }

  test('transaksi baru: tersimpan, satu notifikasi, hasil dicatat', () async {
    expect(await run().run(), isTrue);
    expect(connected, ['saya@example.com']);
    expect(repo.transactions.keys, ['livin_qris']);
    final notice = notifier.shown.single;
    expect(notice.target, NoticeTarget.transactions);
    expect(notice.title, startsWith('Rp '));
    expect(notice.publicTitle, 'Ada transaksi baru');
    expect(((await last())!.status, (await last())!.count), (RunStatus.ok, 1));
    expect(closed, 1);
    expect(await syncLock.isHeld(), isFalse);
    // Token masih lama berlakunya: tidak di-refresh.
    expect(server.calls, 0);
  });

  test('bahasa dibaca ulang dari HP tiap run: notifikasi berbahasa Inggris', () async {
    addTearDown(() => appLanguage = AppLanguage.id);
    (await SharedPreferences.getInstance()).setString(languageKey, 'en');
    expect(await run().run(), isTrue);
    expect(notifier.shown.single.publicTitle, 'You have new transactions');
  });

  test('run berikutnya tanpa email baru: diam', () async {
    await run().run();
    notifier.shown.clear();
    expect(await run().run(), isTrue);
    expect(notifier.shown, isEmpty);
    expect((await last())!.summary, 'Tidak ada transaksi baru');
  });

  test('email yang gagal dibaca: baris "perlu dicek" membuka Perlu dicek', () async {
    gmail.emails
      ..clear()
      ..['x'] = const EmailMessage(
        id: 'x',
        sender: 'Livin <noreply.livin@bankmandiri.co.id>',
        subject: 'Transfer Berhasil',
        body: '',
        to: ['saya@example.com'],
        authResults: 'mx.google.com; dmarc=pass header.from=bankmandiri.co.id',
      );
    await run().run();
    final notice = notifier.shown.single;
    expect(notice.target, NoticeTarget.review);
    expect(notice.title, '1 email perlu dicek');
  });

  test('sakelar notifikasi mati: tetap sinkron, tidak ada notifikasi', () async {
    await state.setNotify(false);
    await run().run();
    expect(repo.transactions, hasLength(1));
    expect(notifier.shown, isEmpty);
    expect((await last())!.count, 1);
  });

  test('mati, akun lain, atau tanpa sesi: tidak melakukan apa pun', () async {
    await state.setEnabled(false);
    expect(await run().run(), isTrue);
    await expectQuiet();

    await state.setEnabled(true);
    await store.write(server.sessionJson(0, user: 'u2'));
    expect(await run().run(), isTrue);
    await expectQuiet();

    await store.remove();
    expect(await run().run(), isTrue);
    await expectQuiet();
  });

  test('aplikasi sedang tampil: dilewati; debug paksa tetap jalan', () async {
    final release = await ui.acquire();
    expect(await run().run(), isTrue);
    await expectQuiet();
    expect(await run().run(force: true), isTrue);
    expect(repo.transactions, hasLength(1));
    release!();
  });

  test('sinkron aplikasi sedang berjalan: dilewati', () async {
    final release = await syncLock.acquire();
    expect(await run().run(), isTrue);
    await expectQuiet();
    release!();
  });

  test('aplikasi dibuka di tengah run: tidak ada notifikasi di atasnya', () async {
    void Function()? held;
    connect = (email) async {
      held = await ui.acquire();
      return gmail;
    };
    await run().run();
    expect(repo.transactions, hasLength(1));
    expect(notifier.shown, isEmpty);
    held!();
  });

  test('keluar akun di tengah run: tidak ada notifikasi dan tidak dicatat', () async {
    connect = (email) async {
      await state.clear();
      await store.remove();
      return gmail;
    };
    await run().run();
    expect(notifier.shown, isEmpty);
    expect(await last(), isNull);
    expect(await state.owner(), isNull);
  });

  group('sesi', () {
    test('token hampir habis: di-refresh sekali, disimpan, dipakai', () async {
      await store.write(server.sessionJson(0, life: const Duration(minutes: 2)));
      expect(await run().run(), isTrue);
      expect(server.calls, 1);
      expect(tokens, ['r1']);
      expect((await store.session())!.refreshToken, 'r1');
    });

    test('akun berganti selagi refresh: akun baru tidak disinkronkan', () async {
      await store.write(server.sessionJson(0, life: const Duration(minutes: 2)));
      final other = server.sessionJson(9, user: 'u2');
      final swapped = MockClient((_) async {
        await store.write(other);
        return http.Response(other, 200);
      });
      expect(await run(refresher: swapped).run(), isTrue);
      expect(tokens, isEmpty);
      expect(connected, isEmpty);
      expect(repo.transactions, isEmpty);
      expect(notifier.shown, isEmpty);
    });

    for (final status in [400, 401, 403]) {
      test('refresh ditolak $status: berhenti diam, sesi tidak dihapus', () async {
        await store.write(server.sessionJson(0, life: const Duration(minutes: 2)));
        server.status = status;
        expect(await run().run(), isTrue);
        expect((await store.session())!.refreshToken, 'r0');
        expect((await last())!.status, RunStatus.needsOpen);
        expect(connected, isEmpty);
        expect(notifier.shown, isEmpty);
      });
    }

    for (final (name, set) in <(String, void Function(AuthServer))>[
      ('jaringan putus', (s) => s.error = const SocketException('putus')),
      ('server 503', (s) => s.status = 503),
      ('dibatasi 429', (s) => s.status = 429),
    ]) {
      test('refresh gagal ($name): coba lagi nanti, sesi tetap', () async {
        await store.write(server.sessionJson(0, life: const Duration(minutes: 2)));
        set(server);
        expect(await run().run(), isFalse);
        expect((await store.session())!.refreshToken, 'r0');
        expect((await last())!.status, RunStatus.problem);
        expect(await syncLock.isHeld(), isFalse);
      });
    }
  });

  group('izin Gmail', () {
    test('tidak ada izin: satu notifikasi saja sampai beres', () async {
      connect = (email) async => null;
      expect(await run().run(), isTrue);
      expect(await run().run(), isTrue);
      final notice = notifier.shown.single;
      expect((notice.title, notice.target), (gmailNoticeTitle, NoticeTarget.settings));
      expect((await last())!.status, RunStatus.needsGmail);

      connect = (email) async => gmail;
      await run().run();
      connect = (email) async => null;
      notifier.shown.clear();
      await run().run();
      expect(notifier.shown.single.title, gmailNoticeTitle);
    });

    test('akun Gmail berbeda: tidak ada yang disimpan, satu notifikasi', () async {
      gmail.address = 'lain@example.com';
      await run().run();
      await run().run();
      expect(repo.transactions, isEmpty);
      expect(notifier.shown.single.body, contains('bukan akun Tally'));
      expect((await last())!.status, RunStatus.mismatch);
    });

    test('gangguan Play Services: bukan "izin", dicoba lagi tanpa notifikasi', () async {
      connect = (email) async =>
          throw const GoogleSignInException(code: GoogleSignInExceptionCode.unknownError);
      expect(await run().run(), isFalse);
      expect(notifier.shown, isEmpty);
      expect((await last())!.status, RunStatus.problem);
    });
  });

  test('gagal jaringan saat mengambil email: false supaya di-back-off', () async {
    gmail.brokenIds.add('livin_qris');
    expect(await run().run(), isFalse);
    expect((await last())!.status, RunStatus.problem);
    expect(repo.synced, isNull);
    gmail.brokenIds.clear();
    expect(await run().run(), isTrue);
    expect(repo.transactions, hasLength(1));
  });

  test('lewat batas waktu: tidak mengambil lagi, checkpoint tidak maju', () async {
    var time = DateTime.now();
    final r = run(
      deadline: const Duration(minutes: 3),
      now: () {
        final value = time;
        time = time.add(const Duration(minutes: 4));
        return value;
      },
    );
    expect(await r.run(), isFalse);
    expect(gmail.fetched, 0);
    expect(repo.synced, isNull);
  });

  test('ledger tidak terbaca: false, kunci dilepas, tidak ada detail di catatan', () async {
    ledger.readError = const PostgrestException(message: 'rahasia 123456');
    expect(await run().run(), isFalse);
    final saved = await last();
    expect(saved!.status, RunStatus.problem);
    expect(saved.summary, 'Server sedang bermasalah. Coba lagi nanti.');
    expect(await syncLock.isHeld(), isFalse);
    expect(closed, 1);
  });

  test('keluar akun selagi anggaran diunduh: tidak menunggu, tidak ada notifikasi', () async {
    final slow = _AskedLedger()..budgetGate = Completer<void>();
    ledger = slow;
    repo = _Repo(slow);
    final running = run().run();
    await slow.asked.future;
    expect(await notifyLock.isHeld(), isFalse);
    await state.clear();
    await store.remove();
    slow.budgetGate!.complete();
    await running;
    expect(notifier.shown, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(BudgetWatch.baselineKey('u1')), isNull);
  });

  test('token Gmail ditolak di tengah run: yang sudah tersimpan tetap dikabarkan', () async {
    gmail.emails['b'] = gmail.emails['livin_qris']!;
    gmail.brokenIds.add('b');
    gmail.fetchError = AccessDeniedException('ditolak');
    expect(await run().run(), isFalse);
    expect(repo.transactions.keys, ['livin_qris']);
    expect(notifier.shown.single.target, NoticeTarget.transactions);
    expect((await last())!.status, RunStatus.problem);
  });

  test('tanpa email baru dan tanpa anggaran: riwayat diunduh sekali saja', () async {
    final counting = _CountingLedger();
    ledger = counting;
    repo = _Repo(counting);
    gmail.emails.clear();
    await run().run();
    expect(counting.loads, 1);
  });

  test('anggaran tidak terbaca: transaksi tetap dikabarkan, titik awal utuh', () async {
    ledger.budgetError = StateError('x');
    expect(await run().run(), isTrue);
    expect(notifier.shown.single.target, NoticeTarget.transactions);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(BudgetWatch.baselineKey('u1')), isNull);
  });

  test('tanpa email baru, baris diubah sync: anggaran dinilai dari data terbaru', () async {
    final at = DateTime(2026, 12, 15, 12);
    ledger.limits['food'] = 1000;
    ledger.items = [txn('x', 900, at, categoryId: 'shop')];
    gmail.emails.clear();
    await const BudgetWatch('u1').evaluate(
      transactions: ledger.items,
      budgets: ledger.limits,
      known: (_) => true,
      now: at,
      deliver: (_) async => true,
    );
    connect = (email) async {
      // Seperti hitung ulang kategori di ujung sync.
      ledger.items = [txn('x', 900, at, categoryId: 'food')];
      return gmail;
    };
    await run(now: () => at.toUtc()).run();
    expect(notifier.shown.single.channel, NoticeChannel.budget);
  });

  group('anggaran', () {
    setUp(() => ledger.limits['food'] = 1000);

    Iterable<Notice> budgetNotices() =>
        notifier.shown.where((n) => n.channel == NoticeChannel.budget);

    // Email contoh bertanggal tetap; "sekarang" diikutkan ke bulannya.
    Future<DateTime> mailMonth() async {
      await run().run(force: true);
      final at = ledger.items.single.occurredAt;
      ledger.items = [];
      repo.transactions.clear();
      repo.synced = null;
      notifier.shown.clear();
      SharedPreferences.setMockInitialValues({});
      await store.write(server.sessionJson(0));
      await state.bind('u1');
      await state.setEnabled(true);
      await state.setNotify(true);
      return at;
    }

    Future<void> baseline(DateTime now) => const BudgetWatch('u1').evaluate(
      transactions: const [],
      budgets: ledger.limits,
      known: (_) => true,
      now: now,
      deliver: (_) async => true,
    );

    test('ambang yang dilewati diberitahukan sekali', () async {
      final now = await mailMonth();
      await baseline(now);
      await run(now: () => now.toUtc()).run();
      await run(now: () => now.toUtc()).run();
      final notice = budgetNotices().single;
      expect(notice.target, NoticeTarget.dashboard);
      expect(notice.body, contains('Makan & Minum'));
      expect(notice.publicTitle, 'Ada kabar anggaran');
    });

    test('sudah diumumkan aplikasi: latar tidak mengulang', () async {
      final now = await mailMonth();
      await baseline(now);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(BudgetWatch.alertsKey('u1'), [
        '${now.year}-${now.month.toString().padLeft(2, '0')}|food|80',
        '${now.year}-${now.month.toString().padLeft(2, '0')}|food|100',
      ]);
      await run(now: () => now.toUtc()).run();
      expect(budgetNotices(), isEmpty);
    });

    test('notifikasi ditolak HP: titik awal tidak digeser', () async {
      final now = await mailMonth();
      await baseline(now);
      final before = (await SharedPreferences.getInstance()).getString(
        BudgetWatch.baselineKey('u1'),
      );
      notifier.allowed = false;
      await run(now: () => now.toUtc()).run();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(BudgetWatch.baselineKey('u1')), before);
      expect(prefs.getStringList(BudgetWatch.alertsKey('u1')), isNull);
    });
  });

  group('tagihan', () {
    // 18 Des 2026 pukul 10.00 WIB; tagihan isian jatuh tempo tanggal 20.
    final morning = DateTime.utc(2026, 12, 18, 3);

    Bill bill(String id, {int day = 20, DateTime? paid}) => Bill(
      id: id,
      name: 'Iuran $id',
      amount: 150000,
      dueDay: day,
      lastPaidOn: paid,
      createdOn: DateTime.utc(2026, 12, 1),
    );

    setUp(() {
      gmail.emails.clear();
      ledger.billRows.add(bill('Contoh'));
    });

    Iterable<Notice> reminders() => notifier.shown.where((n) => n.channel == NoticeChannel.bill);

    Future<List<String>?> recorded() async =>
        (await SharedPreferences.getInstance()).getStringList(BillWatch.remindedKey('u1'));

    test('dua hari sebelumnya, sekali saja', () async {
      await run(now: () => morning).run();
      await run(now: () => morning.add(const Duration(days: 1))).run();
      final notice = reminders().single;
      expect(notice.title, 'Iuran Contoh jatuh tempo 2 hari lagi');
      expect(notice.body, 'Sekitar Rp 150.000, perkiraan 20 Des.');
      expect(notice.publicTitle, 'Ada tagihan yang jatuh tempo');
      expect(notice.target, NoticeTarget.dashboard);
      expect(await recorded(), ['Contoh|2026-12-20']);
    });

    test('sehari sebelumnya ditulis besok', () async {
      await run(now: () => morning.add(const Duration(days: 1))).run();
      expect(reminders().single.title, 'Iuran Contoh jatuh tempo besok');
    });

    test('daftar juga menulis besok', () async {
      ledger.billRows.add(bill('Kedua', day: 19));
      await run(now: () => morning).run();
      expect(reminders().single.lines.first, 'Iuran Kedua · besok · sekitar Rp 150.000');
    });

    test('beberapa sekaligus jadi satu notifikasi', () async {
      ledger.billRows.add(bill('Kedua', day: 18));
      await run(now: () => morning).run();
      final notice = reminders().single;
      expect(notice.title, '2 tagihan segera jatuh tempo');
      expect(notice.lines, [
        'Iuran Kedua · hari ini · sekitar Rp 150.000',
        'Iuran Contoh · 2 hari lagi · sekitar Rp 150.000',
      ]);
      expect(notice.publicTitle, isNot(contains('Iuran')));
    });

    for (final (hour, sent) in [(7, 0), (8, 1), (20, 1), (21, 0)]) {
      test('pukul $hour WIB: $sent notifikasi', () async {
        await run(now: () => DateTime.utc(2026, 12, 18, hour - 7)).run();
        expect(reminders(), hasLength(sent));
      });
    }

    test('sudah dibayar atau masih jauh: diam', () async {
      ledger.billRows
        ..clear()
        ..add(bill('Lunas', paid: DateTime.utc(2026, 12, 17)))
        ..add(bill('Jauh', day: 21));
      await run(now: () => morning).run();
      expect(reminders(), isEmpty);
    });

    test('notifikasi ditolak HP: tidak dicatat, dicoba lagi', () async {
      notifier.allowed = false;
      await run(now: () => morning).run();
      expect(await recorded(), isNull);
      notifier.allowed = true;
      await run(now: () => morning).run();
      expect(reminders(), hasLength(1));
    });

    test('tabel tidak terbaca: run tetap berhasil', () async {
      ledger.billError = StateError('x');
      expect(await run(now: () => morning).run(), isTrue);
      expect(reminders(), isEmpty);
      expect((await last())!.status, RunStatus.ok);
    });

    test('keluar akun atau ganti akun: tanpa pengingat', () async {
      await store.write(server.sessionJson(0));
      await state.bind('u2');
      await run(now: () => morning).run();
      expect(reminders(), isEmpty);
    });

    test('akun dihapus: catatannya dibuang', () async {
      await run(now: () => morning).run();
      await forgetAccountPreferences('u1');
      expect(await recorded(), isNull);
    });
  });
}
