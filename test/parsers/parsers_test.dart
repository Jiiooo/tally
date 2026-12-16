import 'dart:io';

import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/parsers/parser_registry.dart';
import 'package:expense_tracker/parsers/text_utils.dart';
import 'package:flutter_test/flutter_test.dart';

EmailMessage fixture(String name) {
  final text = File('test/fixtures/$name.txt').readAsStringSync();
  final split = text.indexOf('\n\n');
  final head = text.substring(0, split).split('\n');
  return EmailMessage(
    id: name,
    sender: head[0].substring('From: '.length),
    subject: head[1].substring('Subject: '.length),
    body: text.substring(split + 2),
  );
}

ParsedTransaction parsed(String name) {
  final r = const ParserRegistry().parse(fixture(name));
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
      amount: 500000,
      fee: 2500,
      merchant: 'PENERIMA DUA',
      at: DateTime.utc(2026, 12, 5, 7, 18, 6),
      ref: '20261205BMRIIDJA000O0000000001');
  expectTx('livin_topup',
      bank: Bank.mandiri,
      type: TxType.topup,
      amount: 100000,
      fee: 2000,
      merchant: 'Telkomsel Prepaid',
      at: DateTime.utc(2026, 12, 12, 5, 41, 32),
      ref: '700000000000000003');
  expectTx('livin_tagihan',
      bank: Bank.mandiri,
      type: TxType.other,
      amount: 305146,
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

  test('Livin tidak berhasil & blu transaksi masuk diabaikan', () {
    for (final name in ['livin_gagal', 'blu_masuk']) {
      expect(const ParserRegistry().parse(fixture(name)), isA<Ignored>(), reason: name);
    }
  });

  ParserResult run(String sender, String subject, [String body = '']) => const ParserRegistry()
      .parse(EmailMessage(id: 'x', sender: sender, subject: subject, body: body));

  test('promo blu, notifikasi akun Livin, dan pengembalian dana diabaikan', () {
    expect(run('announcement@info.blubybcadigital.id', 'Promo'), isA<Ignored>());
    expect(run('noreply.livin@bankmandiri.co.id', 'DANA Berhasil Dihubungkan'), isA<Ignored>());
    expect(run('receipts@blubybcadigital.id', 'Pengembalian Dana Berhasil'), isA<Ignored>());
  });

  test('isi tak terbaca = gagal parse, bukan diabaikan', () {
    expect(run('noreply.livin@bankmandiri.co.id', 'Transfer Berhasil'), isA<ParseFailed>());
    expect(run('wondr <wondr@bni.co.id>', 'Transaksi berhasil!'), isA<ParseFailed>());
  });

  test('Jago selalu gagal parse', () {
    expect(run('info@jago.com', 'Apa pun', 'Rp 10.000'), isA<ParseFailed>());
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
