import 'dart:convert';

import 'package:expense_tracker/gmail/gmail_client.dart';
import 'package:expense_tracker/gmail/mime_text.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/parsers/livin_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/gmail/v1.dart';

MessagePart part(String mime, String text) =>
    MessagePart(mimeType: mime, body: MessagePartBody(data: base64Url.encode(utf8.encode(text))));

void main() {
  // HTML sintetis (meniru struktur tabel), bukan salinan email asli.
  const html = '''
<html><head><style>td{color:red}</style></head><body>
<h2>Pembayaran Berhasil</h2><p>Detail transaksi Anda dengan QR:</p>
<table><tr><td>Penerima<h4>TOKO&nbsp;A &amp; B - ID</h4></td></tr>
<tr><td>Tanggal</td><td>15 Des 2026</td></tr>
<tr><td>Jam</td><td>19:07:40
WIB</td></tr>
<tr><td>Nominal Transaksi</td><td><span>Rp</span> 147.000,00</td></tr></table>
</body></html>''';

  test('text/plain diutamakan dari text/html', () {
    final payload = MessagePart(mimeType: 'multipart/alternative', parts: [
      part('text/html', '<p>html</p>'),
      part('text/plain', 'plain'),
    ]);
    expect(extractPlainText(payload), 'plain');
  });

  test('fallback strip HTML menghasilkan teks yang bisa di-parse', () {
    final body = extractPlainText(
        MessagePart(mimeType: 'multipart/mixed', parts: [part('text/html', html)]));
    expect(body, isNot(contains('color:red')));
    final r = const LivinParser().parse(EmailMessage(
        id: 'x', sender: '', subject: 'Pembayaran Berhasil!', body: body));
    final t = (r as Parsed).transaction;
    expect(t.type, TxType.qris);
    expect(t.amount, 147000);
    expect(t.merchant, 'TOKO A & B');
    expect(t.occurredAt, DateTime.utc(2026, 12, 15, 12, 7, 40));
  });

  test('1 MB pembuka tanpa penutup selesai < 3 detik (regresi kuadratik butuh menit)', () {
    for (final unit in ['<', '<!--', '<!-- x ', '<style>', '<a ', '&#']) {
      for (final tail in ['', '>']) {
        final input = unit * (1024 * 1024 ~/ unit.length) + tail;
        final watch = Stopwatch()..start();
        htmlToText(input);
        extractPlainText(part('text/html', input));
        expect(watch.elapsed, lessThan(const Duration(seconds: 3)), reason: '$unit$tail');
      }
    }
  });

  test('body dipotong di batas decode', () {
    final body = extractPlainText(part('text/plain', 'a' * (maxBodyBytes + 100)));
    expect(body.length, maxBodyBytes);
  });

  test('komentar, blok style, dan tag tanpa penutup', () {
    expect(htmlToText('a<!-- <p>x</p> -->b<STYLE type="x">c</style >d<br/>e'), 'a b d\ne');
    expect(htmlToText('<td>1 < 2</td> <!-- terbuka'), '1 < 2\n<!-- terbuka');
  });

  test('kuota habis diulang, error lain langsung dilempar', () async {
    final waits = <Duration>[];
    var calls = 0;
    final result = await withBackoff(() async {
      if (++calls < 3) throw DetailedApiRequestError(403, 'Quota exceeded for quota metric');
      return 'ok';
    }, wait: (d) async => waits.add(d));
    expect(result, 'ok');
    expect(waits, const [Duration(seconds: 5), Duration(seconds: 10)]);

    await expectLater(
        withBackoff(() async => throw DetailedApiRequestError(403, 'API disabled'),
            wait: (d) async => fail('tidak boleh menunggu')),
        throwsA(isA<DetailedApiRequestError>()));
  });

  test('body attachmentId diambil lewat loader, lampiran berkas tidak', () async {
    final payload = MessagePart(mimeType: 'multipart/mixed', parts: [
      MessagePart(mimeType: 'text/plain', body: MessagePartBody(attachmentId: 'besar')),
      MessagePart(
          mimeType: 'text/plain',
          filename: 'a.txt',
          body: MessagePartBody(attachmentId: 'berkas')),
    ]);
    final loaded = <String>[];
    await inlineAttachmentBodies(payload, (id) async {
      loaded.add(id);
      return base64Url.encode(utf8.encode('isi besar'));
    });
    expect(loaded, ['besar']);
    expect(extractPlainText(payload), 'isi besar');
  });

  test('kueri Gmail', () {
    expect(GmailClient.bankQuery(['a@x', 'b@y'], DateTime.utc(1970, 1, 1, 0, 1)),
        'from:(a@x OR b@y) after:60');
  });
}
