import 'dart:io';

import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/parsers/parser_registry.dart';
import 'package:expense_tracker/parsers/text_utils.dart';
import 'package:flutter_test/flutter_test.dart';

/// Akun fiktif penerima semua fixture.
const account = 'saya@example.com';

EmailMessage fixture(String name) {
  final text = File('test/fixtures/$name.txt').readAsStringSync();
  final split = text.indexOf('\n\n');
  final head = text.substring(0, split).split('\n');
  return EmailMessage(
    id: name,
    sender: head[0].substring('From: '.length),
    subject: head[1].substring('Subject: '.length),
    body: text.substring(split + 2),
    authResults: auth(head[0].substring('From: '.length)),
    to: const [account],
  );
}

/// Header sintetis seperti yang ditambahkan Gmail untuk pengirim asli.
String auth(String sender) =>
    'mx.google.com; dkim=pass header.i=@${sender.split('@').last.replaceAll('>', '')} '
    'header.s=s1; dmarc=pass (p=REJECT) header.from=${sender.split('@').last.replaceAll('>', '')}';

ParsedTransaction parsed(String name) {
  final r = const ParserRegistry().parse(fixture(name), account: account);
  expect(r, isA<Parsed>(), reason: r is ParseFailed ? r.reason : null);
  return (r as Parsed).transaction;
}

void expectTx(
  String name, {
  required Bank bank,
  required TxType type,
  required double amount,
  double fee = 0,
  required String merchant,
  required DateTime at,
  required String ref,
  String? foreign,
}) {
  test(name, () {
    final t = parsed(name);
    expect(t.bank, bank);
    expect(t.type, type);
    expect(t.amount, amount);
    expect(t.fee, fee);
    expect(t.merchant, merchant);
    expect(t.occurredAt, at);
    expect(t.occurredAt.isUtc, isTrue);
    expect(t.referenceNo, ref);
    expect(t.foreignAmount, foreign);
  });
}

void main() {
  expectTx('livin_qris',
      bank: Bank.mandiri,
      type: TxType.qris,
      amount: 147000,
      merchant: 'CONTOH COFFEE-HO BOGOR',
      at: DateTime.utc(2026, 12, 15, 12, 7, 40),
      ref: '2600000000000000001');
  expectTx('livin_qris_poin',
      bank: Bank.mandiri,
      type: TxType.qris,
      amount: 132405,
      merchant: 'KFC MALL CONTOH 2 Bogor (Kota)',
      at: DateTime.utc(2026, 11, 7, 12, 28, 51),
      ref: '2600000000000000006');
  expectTx('livin_transfer',
      bank: Bank.mandiri,
      type: TxType.transfer,
      amount: 150000,
      merchant: 'PENERIMA SATU',
      at: DateTime.utc(2026, 12, 14, 11, 4, 3),
      ref: '2600000000000000002');
  expectTx('livin_bifast',
      bank: Bank.mandiri,
      type: TxType.bifast,
      amount: 502500,
      fee: 2500,
      merchant: 'PENERIMA DUA',
      at: DateTime.utc(2026, 12, 5, 7, 18, 6),
      ref: '20261205BMRIIDJA000O0000000001');
  expectTx('livin_topup',
      bank: Bank.mandiri,
      type: TxType.topup,
      amount: 102000,
      fee: 2000,
      merchant: 'Telkomsel Prepaid',
      at: DateTime.utc(2026, 12, 12, 5, 41, 32),
      ref: '700000000000000003');
  expectTx('livin_tagihan',
      bank: Bank.mandiri,
      type: TxType.other,
      amount: 308646,
      fee: 3500,
      merchant: 'PLN Postpaid',
      at: DateTime.utc(2026, 11, 20, 0, 6, 22),
      ref: '700000000000000004');
  expectTx('wondr_qris',
      bank: Bank.bni,
      type: TxType.qris,
      amount: 37000,
      merchant: 'MyTelkomsel Apps',
      at: DateTime.utc(2026, 12, 10, 1, 14, 46),
      ref: '20261210000000000001');
  expectTx('wondr_transfer',
      bank: Bank.bni,
      type: TxType.bifast,
      amount: 13500,
      fee: 2500,
      merchant: 'PENERIMA TIGA',
      at: DateTime.utc(2026, 12, 4, 5, 11, 40),
      ref: '20261204000000000002');
  expectTx('blu_kartu_usd',
      bank: Bank.blu,
      type: TxType.card,
      amount: 414226.69,
      merchant: 'ANTHROPIC* CLAUDE SUB',
      at: DateTime.utc(2026, 11, 18, 5, 52, 39),
      ref: '100000000001',
      foreign: 'USD22,20');

  expectTx('blu_refund',
      bank: Bank.blu,
      type: TxType.refund,
      amount: 18319.2,
      merchant: 'GOOGLE*CHROME TEMP',
      at: DateTime.utc(2026, 10, 16, 14, 45, 38),
      ref: '100000000002',
      foreign: 'USD1,00');

  test('refund blu = uang masuk, lainnya keluar', () {
    expect(parsed('blu_refund').direction, Direction.inbound);
    expect(parsed('blu_kartu_usd').direction, Direction.out);
  });

  test('Livin tidak berhasil & blu transaksi masuk diabaikan', () {
    for (final name in ['livin_gagal', 'blu_masuk']) {
      expect(const ParserRegistry().parse(fixture(name), account: account), isA<Ignored>(), reason: name);
    }
  });

  ParserResult run(String sender, String subject, [String body = '']) => const ParserRegistry()
      .parse(EmailMessage(
          id: 'x',
          sender: sender,
          subject: subject,
          body: body,
          authResults: auth(sender),
          to: const [account]), account: account);

  test('promo blu, dan notifikasi akun Livin diabaikan', () {
    expect(run('announcement@info.blubybcadigital.id', 'Promo'), isA<Ignored>());
    expect(run('noreply.livin@bankmandiri.co.id', 'DANA Berhasil Dihubungkan'), isA<Ignored>());
  });

  test('isi tak terbaca = gagal parse, bukan diabaikan', () {
    expect(run('noreply.livin@bankmandiri.co.id', 'Transfer Berhasil'), isA<ParseFailed>());
    expect(run('wondr <wondr@bni.co.id>', 'Transaksi berhasil!'), isA<ParseFailed>());
  });

  test('refund blu tanpa nominal = gagal parse', () {
    expect(run('receipts@blubybcadigital.id', 'Pengembalian Dana Berhasil'), isA<ParseFailed>());
  });

  test('Jago diabaikan sampai formatnya diketahui', () {
    expect(run('info@jago.com', 'Apa pun', 'Rp 10.000'), isA<Ignored>());
  });

  group('penerima', () {
    final base = fixture('livin_qris');
    ParserResult send(List<String> to, [String mine = 'budi.contoh@gmail.com']) =>
        const ParserRegistry().parse(
            EmailMessage(
                id: 'x',
                sender: base.sender,
                subject: base.subject,
                body: base.body,
                authResults: base.authResults,
                to: to),
            account: mine);

    test('akun sendiri lolos, termasuk variasi titik, +tag, googlemail', () {
      for (final to in [
        'budi.contoh@gmail.com',
        'budicontoh@gmail.com',
        'B.u.d.i.Contoh+bank@GMAIL.com',
        'budi.contoh@googlemail.com',
        'Budi <budi.contoh@gmail.com>',
        '"Contoh, Budi" <budi.contoh@gmail.com>',
        'lain@example.com, Budi <budi.contoh@gmail.com>',
      ]) {
        expect(send([to]), isA<Parsed>(), reason: to);
      }
    });

    test('email untuk orang lain ditolak', () {
      for (final to in [
        <String>[],
        ['orang.lain@gmail.com'],
        ['budi.contoh@example.com'],
        ['"budi.contoh@gmail.com" <orang.lain@gmail.com>'],
        ['budi.contoh@gmail.com <orang.lain@gmail.com>'],
        ['budi.contoh@gmail.com', 'orang.lain@gmail.com'],
      ]) {
        final r = send(to);
        expect(r, isA<Ignored>(), reason: '$to');
        expect((r as Ignored).reason, 'bukan untuk akun ini');
      }
    });

    test('titik dan +tag tetap berarti di luar Gmail', () {
      expect(send(['a.b@example.com'], 'ab@example.com'), isA<Ignored>());
      expect(send(['ab+x@example.com'], 'ab@example.com'), isA<Ignored>());
    });
  });

  group('pengirim', () {
    final qris = fixture('wondr_qris');
    ParserResult send(String sender, String? results) => const ParserRegistry().parse(EmailMessage(
        id: 'x',
        sender: sender,
        subject: qris.subject,
        body: qris.body,
        authResults: results,
        to: const [account]), account: account);
    final good = auth('wondr@bni.co.id');

    test('asli diterima, juga hanya DMARC atau hanya DKIM header.d', () {
      expect(send('wondr <wondr@bni.co.id>', good), isA<Parsed>());
      expect(send('wondr@bni.co.id', 'mx.google.com; dmarc=pass header.from=bni.co.id'),
          isA<Parsed>());
      expect(send('wondr@bni.co.id', 'mx.google.com; dkim=pass header.d=bni.co.id'),
          isA<Parsed>());
    });

    test('alamat bank di display name ditolak', () {
      for (final from in [
        '"x <wondr@bni.co.id>" <evil@x.com>',
        '<evil@x.com> (<wondr@bni.co.id>)',
        'wondr@bni.co.id <evil@x.com>',
        'evil@x.com@wondr@bni.co.id',
      ]) {
        expect(send(from, good), isA<Ignored>(), reason: from);
      }
    });

    test('tanpa hasil autentikasi yang lulus ditolak', () {
      for (final results in [
        null,
        'mx.google.com; dmarc=fail header.from=bni.co.id; dkim=pass header.i=@x.com',
        'mx.google.com; dmarc=pass header.from=x.com',
        'mx.google.com; dkim=pass header.i=@evilbni.co.id',
        'mx.evil.com; dmarc=pass header.from=bni.co.id',
      ]) {
        final r = send('wondr@bni.co.id', results);
        expect((r as Ignored).reason, 'pengirim tidak terverifikasi', reason: results);
      }
    });
  });

  test('nominal nol atau negatif = gagal parse', () {
    final qris = fixture('wondr_qris');
    for (final total in ['Rp0', '-Rp37.000', 'Rp -37.000']) {
      expect(
          run('wondr@bni.co.id', qris.subject,
              qris.body.replaceFirst('| Total | Rp37.000 |', '| Total | $total |')),
          isA<ParseFailed>(),
          reason: total);
    }
    expect(parseRupiah('-Rp 5.000'), isNull);
    expect(parseRupiah('Rp -5.000'), isNull);
    expect(parseRupiah('Rp 1.2345'), isNull);
    expect(parseRupiah('Rp37.000.'), 37000);
  });

  test('Livin: Total Transaksi tidak cocok = gagal parse', () {
    final f = fixture('livin_bifast');
    expect(
        run(f.sender, f.subject, f.body.replaceFirst('Rp 502.500,00', 'Rp 600.000,00')),
        isA<ParseFailed>());
  });

  test('wondr uang masuk tidak jadi pengeluaran', () {
    final f = fixture('wondr_transfer');
    expect(run(f.sender, 'Transfer berhasil diterima', f.body), isA<Ignored>());
  });

  test('tanggal mustahil ditolak, zona tidak peka huruf besar', () {
    expect(parseIndonesianDateTime('31 Feb 2026', '10:00:00 WIB'), isNull);
    expect(parseIndonesianDateTime('1 Des 2026', '10:00:00 wita'), DateTime.utc(2026, 12, 1, 2));
  });

  test('parsing Rupiah', () {
    expect(parseRupiah('Rp 147.000,00'), 147000);
    expect(parseRupiah('Rp37.000'), 37000);
    expect(parseRupiah('Rp414.226,69'), 414226.69);
    expect(parseRupiah('IDR 305.146,00'), 305146);
    expect(parseRupiah('Rp0'), 0);
    expect(parseRupiah('147000'), isNull);
  });

  test('tanggal dua format, WIB ke UTC lintas hari', () {
    final expected = DateTime.utc(2026, 12, 3, 18, 30);
    expect(parseIndonesianDateTime('4 Des 2026', '01:30:00 WIB'), expected);
    expect(parseIndonesianDateTime('04-Des-2026', '01:30:00 WIB'), expected);
  });
}
