import 'package:expense_tracker/data/ledger_controller.dart';
import 'package:expense_tracker/data/ledger_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/fake_ledger.dart';

void main() {
  test('repository: delete selalu difilter id, user_id, dan source manual', () async {
    final requests = <http.Request>[];
    var body = '[{"id":"t1"}]';
    final db = SupabaseClient('http://localhost', 'kunci-uji',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) async {
          requests.add(r);
          return http.Response(body, 200,
              request: r, headers: {'content-type': 'application/json'});
        }));
    final repo = SupabaseLedgerRepository(db, 'u1');

    await repo.deleteManualTransaction('t1');
    final r = requests.single;
    expect(r.method, 'DELETE');
    expect(r.url.path, endsWith('/transactions'));
    expect(r.url.queryParameters,
        containsPair('source', 'eq.manual'));
    expect(r.url.queryParameters, containsPair('user_id', 'eq.u1'));
    expect(r.url.queryParameters, containsPair('id', 'eq.t1'));

    body = '[]';
    await expectLater(repo.deleteManualTransaction('t2'), throwsStateError);
  });

  group('tunda hapus', () {
    late FakeLedger repo;
    late LedgerController ledger;

    Future<void> start(WidgetTester tester) async {
      repo = FakeLedger(items: [txn('m', 1000, fakeNow, manual: true)]);
      ledger = LedgerController(repo, now: () => fakeNow);
      await ledger.load();
    }

    testWidgets('dikirim setelah jendela urungkan lewat', (tester) async {
      await start(tester);
      final done = ledger.deleteLater('m');
      expect(ledger.transactions, isEmpty);
      await ledger.load();
      expect(ledger.transactions, isEmpty, reason: 'muat ulang tidak memunculkannya lagi');
      expect(repo.calls, isEmpty);
      await tester.pump(LedgerController.undoWindow);
      expect(await done, isNull);
      expect(repo.calls, ['delete m']);
    });

    testWidgets('urungkan: tidak ada yang dikirim', (tester) async {
      await start(tester);
      final done = ledger.deleteLater('m');
      ledger.undoDelete('m');
      await tester.pump(LedgerController.undoWindow);
      expect(await done, isNull);
      expect(ledger.transactions.single.id, 'm');
      expect(repo.calls, isEmpty);
    });

    testWidgets('gagal: baris kembali dan ada pesan', (tester) async {
      await start(tester);
      repo.writeError = Exception('rahasia');
      final done = ledger.deleteLater('m');
      await tester.pump(LedgerController.undoWindow);
      expect(await done, allOf(startsWith('Belum terhapus.'), isNot(contains('rahasia'))));
      expect(ledger.transactions.single.id, 'm');
    });

    testWidgets('aplikasi ditinggalkan: langsung dikirim', (tester) async {
      await start(tester);
      ledger.deleteLater('m');
      await ledger.flushDeletes();
      expect(repo.calls, ['delete m']);
      await tester.pump(LedgerController.undoWindow);
      expect(repo.calls, ['delete m']);
    });
  });
}
