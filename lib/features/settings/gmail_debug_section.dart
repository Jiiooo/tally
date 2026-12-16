import 'package:flutter/material.dart';
import 'package:googleapis/gmail/v1.dart' show DetailedApiRequestError;
import 'package:googleapis_auth/googleapis_auth.dart' show AccessDeniedException;

import '../../core/formatters.dart';
import '../../gmail/gmail_client.dart';
import '../../parsers/bank_parser.dart';
import '../../parsers/parser_registry.dart';

/// SEMENTARA (M3): uji izin Gmail + parser. Tidak menyimpan apa pun.
/// Diganti sync sungguhan di M4.
class GmailDebugSection extends StatefulWidget {
  const GmailDebugSection({super.key});

  @override
  State<GmailDebugSection> createState() => _GmailDebugSectionState();
}

class _GmailDebugSectionState extends State<GmailDebugSection> {
  static const _registry = ParserRegistry();
  bool _busy = false;
  String? _report;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _report = null;
    });
    GmailClient? client;
    try {
      client = await GmailClient.connect();
      final ids = await client.searchIds(GmailClient.bankQuery(
          _registry.senders, DateTime.now().subtract(const Duration(days: 90))));
      final results = <(EmailMessage, ParserResult)>[];
      for (var i = 0; i < ids.length; i += 4) {
        final reader = client;
        results.addAll(await Future.wait(
            ids.skip(i).take(4).map((id) => _read(reader, id))));
        if (mounted) setState(() => _report = 'Membaca ${results.length}/${ids.length}…');
      }
      if (mounted) setState(() => _report = _summary(results));
    } catch (e) {
      if (e is AccessDeniedException || (e is DetailedApiRequestError && e.status == 401)) {
        await client?.invalidateToken();
      }
      if (mounted) setState(() => _report = 'Gagal: $e');
    } finally {
      client?.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Satu email yang gagal diambil tidak membatalkan seluruh run; masalah
  /// token tetap dilempar.
  static Future<(EmailMessage, ParserResult)> _read(GmailClient client, String id) async {
    try {
      final email = await client.fetch(id);
      return (email, _registry.parse(email));
    } on AccessDeniedException {
      rethrow;
    } catch (e) {
      if (e is DetailedApiRequestError && e.status == 401) rethrow;
      return (
        EmailMessage(id: id, sender: '', subject: '(tidak bisa diambil)', body: ''),
        ParseFailed('${e.runtimeType}'),
      );
    }
  }

  static String _summary(List<(EmailMessage, ParserResult)> results) {
    final ok = results.where((r) => r.$2 is Parsed).length;
    final ignored = results.where((r) => r.$2 is Ignored).length;
    final failed = results.where((r) => r.$2 is ParseFailed).toList();
    final out = StringBuffer()
      ..writeln('${results.length} email bank (90 hari)')
      ..writeln('Berhasil $ok · Diabaikan $ignored · Gagal ${failed.length}')
      ..writeln('\nAlasan diabaikan:');
    final reasons = <String, int>{};
    for (final (_, result) in results) {
      if (result case Ignored(:final reason)) reasons[reason] = (reasons[reason] ?? 0) + 1;
    }
    reasons.forEach((reason, n) => out.writeln('$reason: $n'));
    out.writeln('\nPer bank (jumlah, contoh terbaru):');
    for (final bank in Bank.values) {
      final mine = results
          .where((r) => r.$2 is Parsed && (r.$2 as Parsed).transaction.bank == bank)
          .toList();
      out.writeln('${bank.name}: ${mine.length}');
      if (mine.isNotEmpty) out.writeln(_line(mine.first.$1, mine.first.$2));
    }
    out.writeln('\n5 terbaru:');
    for (final (email, result) in results.take(5)) {
      out.writeln(_line(email, result));
    }
    if (failed.isNotEmpty) {
      out.writeln('\nGagal (maks. 10):');
      for (final (email, result) in failed.take(10)) {
        final at = email.receivedAt;
        out.writeln('${_line(email, result)}'
            '${at == null ? '' : ' · diterima ${Fmt.date(at.toLocal())}'}');
      }
    }
    return out.toString();
  }

  static String _line(EmailMessage email, ParserResult result) => switch (result) {
        Parsed(transaction: final t) =>
          '• ${t.bank.name} ${t.type.name} ${Fmt.rupiah(t.amount)}'
              '${t.fee > 0 ? ' (termasuk biaya ${Fmt.rupiah(t.fee)})' : ''}'
              ' · ${t.merchant ?? '?'} · ${Fmt.date(t.occurredAt.toLocal())}'
              ' · ref ${t.referenceNo == null ? 'tidak ada' : 'ada'}',
        Ignored(:final reason) => '• diabaikan: ${email.subject} ($reason)',
        ParseFailed(:final reason) => '• GAGAL: ${email.subject} ($reason)',
      };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Debug (sementara)', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        FilledButton.tonal(
          onPressed: _busy ? null : _run,
          child: Text(_busy ? 'Memeriksa…' : 'Cek email bank di Gmail'),
        ),
        if (_report != null) ...[
          const SizedBox(height: 12),
          SelectableText(_report!),
        ],
      ],
    );
  }
}
