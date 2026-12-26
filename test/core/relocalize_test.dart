import 'package:expense_tracker/background/background_state.dart';
import 'package:expense_tracker/core/language.dart';
import 'package:expense_tracker/sync/errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  tearDown(() => appLanguage = AppLanguage.id);

  // Alasan yang mungkin dihasilkan describeError / describeGmailAuthError.
  final reasons = <String Function()>[
    () => describeError(ClientException('x')),
    () => describeError(const PostgrestException(message: 'x', code: 'P0001')),
    () => describeError(const PostgrestException(message: 'x', code: '42P01')),
    () => describeError(StateError('x')),
    () => gmailNotAllowedMessage,
    () => gmailCancelledMessage,
  ];
  final messages = <String Function()>[
    () => syncBusyMessage,
    () => accountUnverifiedMessage,
    () => partlySavedMessage,
    () => gmailNotChangedMessage,
    () => accountDeletedMessage,
    () => accountGoneMessage,
    () => backgroundAuthMessage,
    ...reasons,
    for (final reason in reasons) ...[
      () => '$partlySavedMessage ${reason()}',
      () => '$gmailNotChangedMessage ${reason()}',
    ],
  ];

  test('pesan tersimpan sama persis dengan yang dihasilkan bahasa tujuan', () {
    for (final from in AppLanguage.values) {
      final to = from == AppLanguage.id ? AppLanguage.en : AppLanguage.id;
      for (final message in messages) {
        final stored = inLanguage(from, message);
        final want = inLanguage(to, message);
        expect(want, isNot(stored));
        appLanguage = to;
        expect(relocalize(stored), want);
        final run =
            LastRun(DateTime(2026, 12, 15), RunStatus.problem, message: stored, language: from);
        expect(run.summary, want);
      }
    }
  });
}
