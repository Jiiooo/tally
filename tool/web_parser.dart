/// Pembaca email bank dan catat cepat Tally untuk peramban, dipakai situs Tally.
/// Kodenya sama dengan yang ada di aplikasi, tanpa Flutter:
///
///     dart compile js -O4 --no-source-maps -o ../tally-site/js/tally-parser.js tool/web_parser.dart
///
/// Memasang `tallyEmail(json)` dan `tallyQuick(teks, inggris)`; keduanya
/// mengembalikan JSON.
library;

import 'dart:convert';
import 'dart:js_interop';

import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/parsers/parser_registry.dart';
import 'package:expense_tracker/quick_entry/quick_text_parser.dart';

@JS('tallyEmail')
external set _tallyEmail(JSFunction f);

@JS('tallyQuick')
external set _tallyQuick(JSFunction f);

/// Isi: sender, subject, body, authResults, to, account.
String readEmail(String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  final result = const ParserRegistry().parse(
    EmailMessage(
      id: 'web',
      sender: m['sender'] as String,
      subject: m['subject'] as String,
      body: m['body'] as String,
      authResults: m['authResults'] as String?,
      to: [m['to'] as String],
    ),
    account: m['account'] as String,
  );
  return jsonEncode(switch (result) {
    Parsed(transaction: final t) => {
        'status': 'parsed',
        'bank': t.bank.name,
        'type': t.type.name,
        'amount': t.amount,
        'fee': t.fee,
        'merchant': t.merchant,
        'at': t.occurredAt.toIso8601String(),
      },
    Ignored(:final reason) => {'status': 'ignored', 'reason': reason},
    ParseFailed(:final reason) => {'status': 'failed', 'reason': reason},
  });
}

String readQuick(String text, bool english) {
  final d = parseQuickText(text, english: english);
  return jsonEncode({
    'amount': d.amount,
    'income': d.income,
    'name': d.merchant,
    'source': d.source?.name,
  });
}

void main() {
  _tallyEmail = ((JSString json) => readEmail(json.toDart).toJS).toJS;
  _tallyQuick = ((JSString text, JSBoolean english) =>
      readQuick(text.toDart, english.toDart).toJS).toJS;
}
