import 'package:expense_tracker/background/background_controller.dart';
import 'package:expense_tracker/background/background_state.dart';
import 'package:expense_tracker/background/isolate_lock.dart';
import 'package:expense_tracker/data/budget_watch.dart';
import 'package:expense_tracker/gmail/gmail_client.dart';
import 'package:expense_tracker/sync/sync_controller.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_background.dart';
import '../sync/sync_service_test.dart' show FakeGmail, FakeRepo;

void main() {
  const state = BackgroundState();
  late FakeNotifier notifier;
  late FakeScheduler scheduler;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    notifier = FakeNotifier();
    scheduler = FakeScheduler();
  });

  Future<BackgroundController> open([String user = 'u1']) async {
    final c = BackgroundController(userId: user, notifier: notifier, scheduler: scheduler);
    await c.load();
    return c;
  }

  test('bawaan mati: tidak dijadwalkan, tidak ada yang diminta', () async {
    final c = await open();
    expect((c.loaded, c.enabled, c.notifications, c.offer), (true, false, false, false));
    expect(scheduler.scheduled, isFalse);
    expect(notifier.asked, 0);
  });

  test('menyalakan sinkron menjadwalkan tanpa meminta izin; mematikan membatalkan', () async {
    final c = await open();
    await c.setEnabled(true);
    expect((c.enabled, scheduler.scheduled, notifier.asked), (true, true, 0));
    expect(await state.isOn('u1'), isTrue);
    await c.setEnabled(false);
    expect((c.enabled, scheduler.scheduled), (false, false));
  });

  test('dibuka lagi: jadwal diperbarui', () async {
    await (await open()).setEnabled(true);
    scheduler.calls.clear();
    await open();
    expect(scheduler.calls, ['schedule']);
  });

  test('jadwal gagal: sakelar tetap mati', () async {
    final c = await open();
    scheduler.error = StateError('x');
    await c.setEnabled(true);
    expect(c.enabled, isFalse);
    expect(await state.isOn('u1'), isFalse);
  });

  test('izin ditolak: sinkron tetap jalan, sakelar menjelaskan', () async {
    final c = await open();
    await c.setEnabled(true);
    notifier
      ..allowed = false
      ..grant = false;
    await c.setNotifications(true);
    expect((notifier.asked, c.notifications, c.blocked, c.enabled), (1, false, true, true));
    // Diizinkan dari Pengaturan HP, lalu kembali ke aplikasi.
    notifier.allowed = true;
    await c.refresh();
    expect((c.notifications, c.blocked), (true, false));
    await c.setNotifications(false);
    expect((c.notifications, c.blocked, notifier.asked), (false, false, 1));
  });

  test('tawaran: setelah sinkron manual pertama, sekali saja', () async {
    final c = await open();
    expect(c.offer, isFalse);
    await c.syncedByHand();
    expect(c.offer, isTrue);
    await c.dismissOffer();
    await c.syncedByHand();
    expect(c.offer, isFalse);
    // Tetap dijawab setelah keluar lalu masuk lagi.
    await stopBackgroundWork(notifier: notifier, scheduler: scheduler);
    final again = await open();
    await again.syncedByHand();
    expect(again.offer, isFalse);
  });

  test('"Nyalakan" di kartu: sinkron dan notifikasi', () async {
    final c = await open();
    await c.syncedByHand();
    await c.acceptOffer();
    expect((c.enabled, c.notifications, c.offer, notifier.asked), (true, true, false, 1));
  });

  test('keluar: jadwal, notifikasi, pilihan, dan titik awal anggaran dibuang', () async {
    final c = await open();
    await c.setEnabled(true);
    await c.setNotifications(true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(BudgetWatch.baselineKey('u1'), '{}');
    await state.record(LastRun(DateTime(2026, 12, 15), RunStatus.ok, count: 2));
    notifier.cancelled = 0;

    await stopBackgroundWork(notifier: notifier, scheduler: scheduler);

    expect(scheduler.scheduled, isFalse);
    expect(notifier.cancelled, 1);
    expect(await state.owner(), isNull);
    expect(prefs.getString(BudgetWatch.baselineKey('u1')), isNull);
    final after = await open();
    expect((after.enabled, after.notifications, after.lastRun), (false, false, null));
  });

  test('akun lain tidak melihat atau menjalankan milik akun sebelumnya', () async {
    final first = await open('u1');
    await first.setEnabled(true);
    await state.record(LastRun(DateTime(2026, 12, 15), RunStatus.ok, count: 2));
    notifier.cancelled = 0;
    scheduler.calls.clear();

    final other = await open('u2');
    expect((other.enabled, other.lastRun), (false, null));
    expect(notifier.cancelled, 1);
    expect(scheduler.calls, ['cancel']);
    expect(await state.isOn('u1'), isFalse);
    expect(await state.isOn('u2'), isFalse);
  });

  test('satu langkah keluar gagal: langkah lain tetap jalan', () async {
    await (await open()).setEnabled(true);
    notifier.cancelled = 0;
    scheduler.error = StateError('x');
    await stopBackgroundWork(notifier: notifier, scheduler: scheduler);
    expect(notifier.cancelled, 1);
    expect(await state.owner(), isNull);
  });

  test('sinkron yang melempar tidak meninggalkan tanda "berhasil dengan tangan"', () async {
    final repo = FakeRepo();
    final service = _FlakyService(repo);
    final c = SyncController(repository: repo, userEmail: 'saya@example.com', service: service);
    await c.sync(interactive: true);
    expect(c.syncedByHand, isTrue);
    service.fail = true;
    await expectLater(c.sync(interactive: true), throwsStateError);
    expect(c.syncedByHand, isFalse);
  });

  test('keluar menunggu notifikasi latar yang sedang ditampilkan', () async {
    const lock = IsolateLock('uji.keluar');
    final release = await lock.acquire();
    var done = false;
    final stopping = stopBackgroundWork(
      notifier: notifier,
      scheduler: scheduler,
      lock: lock,
    ).then((_) => done = true);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect((done, notifier.cancelled), (false, 0));
    release!();
    await stopping;
    expect(notifier.cancelled, 1);
  });

  test('hasil terakhir ditulis dalam satu kalimat', () {
    final at = DateTime(2026, 12, 15);
    expect(LastRun(at, RunStatus.ok).summary, 'Tidak ada transaksi baru');
    expect(LastRun(at, RunStatus.ok, count: 3).summary, '3 transaksi baru');
    expect(LastRun(at, RunStatus.problem, message: 'pesan').summary, 'pesan');
    for (final status in RunStatus.values) {
      expect(LastRun(at, status).summary, isNotEmpty);
    }
  });

  group('satu sinkron sekaligus', () {
    const lock = IsolateLock('uji.satu-sinkron', retry: Duration(milliseconds: 10));

    SyncController controller(FakeRepo repo, {required Duration wait}) => SyncController(
      repository: repo,
      userEmail: 'saya@example.com',
      lock: lock,
      lockWait: wait,
      service: SyncService(
        repository: repo,
        connect: ({bool interactive = false}) async => FakeGmail(['livin_qris']),
      ),
    );

    test('menunggu run latar selesai, lalu berjalan', () async {
      final repo = FakeRepo();
      final release = await lock.acquire();
      addTearDown(release!);
      final c = controller(repo, wait: const Duration(seconds: 5));
      final running = c.sync();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect((repo.transactions.length, c.busy), (0, true));
      release();
      await running;
      expect(repo.transactions, hasLength(1));
      expect(await lock.isHeld(), isFalse);
    });

    test('terlalu lama: pesan jelas, tidak ada yang ditulis', () async {
      final repo = FakeRepo();
      final release = await lock.acquire();
      addTearDown(release!);
      final c = controller(repo, wait: const Duration(milliseconds: 50));
      await c.sync(interactive: true);
      expect(c.result!.error, SyncController.busyMessage);
      expect((c.syncedByHand, c.busy, repo.transactions.length), (false, false, 0));
      release();
      await c.sync(interactive: true);
      expect(c.syncedByHand, isTrue);
      await c.sync();
      expect(c.syncedByHand, isFalse);
    });
  });

  test('keluar selagi menunggu run latar: sinkron akun lama tidak dijalankan', () async {
    const lock = IsolateLock('uji.dibuang', retry: Duration(milliseconds: 10));
    final release = await lock.acquire();
    addTearDown(release!);
    final repo = FakeRepo();
    var connects = 0;
    final c = SyncController(
      repository: repo,
      userEmail: 'saya@example.com',
      lock: lock,
      service: SyncService(
        repository: repo,
        connect: ({bool interactive = false}) async {
          connects++;
          return FakeGmail(['livin_qris']);
        },
      ),
    );
    final running = c.sync(interactive: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    c.dispose();
    release();
    await running;
    expect((connects, repo.transactions.length), (0, 0));
    expect(await lock.isHeld(), isFalse);
  });

  test('Gmail latar: akun Tally disebut, dialog tidak pernah diminta', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final google = _FakeGoogle();
    GoogleSignInPlatform.instance = google;
    expect(await GmailClient.connectInBackground('saya@example.com'), isNull);
    final request = google.requests.single;
    expect(request.email, 'saya@example.com');
    expect(request.promptIfUnauthorized, isFalse);
    expect(request.scopes, ['https://www.googleapis.com/auth/gmail.readonly']);

    google.token = 'token-uji';
    final client = await GmailClient.connectInBackground('saya@example.com');
    expect(client, isNotNull);
    client!.close();
  });
}

class _FlakyService extends SyncService {
  _FlakyService(FakeRepo repo)
    : super(repository: repo, connect: ({bool interactive = false}) async => null);
  var fail = false;

  @override
  Future<SyncResult> run({
    required String userEmail,
    String? ownerName,
    bool interactive = false,
  }) async => fail ? throw StateError('putus') : const SyncResult();
}

class _FakeGoogle extends GoogleSignInPlatform {
  final requests = <AuthorizationRequestDetails>[];
  String? token;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    requests.add(params.request);
    final value = token;
    return value == null ? null : ClientAuthorizationTokenData(accessToken: value);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
