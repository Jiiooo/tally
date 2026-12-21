import 'package:expense_tracker/data/top_up.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/parsers/parser_registry.dart';
import 'package:expense_tracker/sync/internal_rule.dart';
import 'package:expense_tracker/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../parsers/parsers_test.dart' show account, auth, fixture, parsed;
import '../support/fake_ledger.dart' show txn;
import 'sync_service_test.dart' show FakeGmail, FakeRepo;

/// Semua data fiktif.
ParserResult send(String sender, String subject, String body) => const ParserRegistry().parse(
    EmailMessage(
        id: 'x',
        sender: sender,
        subject: subject,
        body: body,
        authResults: auth(sender),
        to: const [account]),
    account: account);

const livin = 'noreply.livin@bankmandiri.co.id';
const wondr = 'wondr@bni.co.id';
const blu = 'receipts@blubybcadigital.id';

/// Fixture top-up dengan baris penerima dan dompet diganti.
EmailMessage topUp(String recipient, [String wallet = 'GoPay']) {
  final f = fixture('wondr_topup');
  return EmailMessage(
      id: 'top',
      sender: f.sender,
      subject: f.subject,
      body: f.body
          .replaceFirst('| BUDI FIKTIF |', '| $recipient |')
          .replaceFirst('| GoPay •', '| $wallet •'),
      authResults: f.authResults,
      to: f.to);
}

Future<({FakeRepo repo, bool internal, String merchant})> sync(EmailMessage email,
    {String? owner = 'Budi Fiktif'}) async {
  final repo = FakeRepo();
  final gmail = FakeGmail([])..emails[email.id] = email;
  await SyncService(repository: repo, connect: ({bool interactive = false}) async => gmail)
      .run(userEmail: account, ownerName: owner);
  final row = repo.transactions[email.id]!;
  return (repo: repo, internal: row.isInternal, merchant: row.t.merchant!);
}

void main() {
  test('Livin Transfer Online Berhasil', () {
    final t = parsed('livin_transfer_online');
    expect((t.type, t.amount, t.fee, t.merchant), (TxType.transfer, 86500, 6500, 'BUDI FIKTIF'));
    expect(t.referenceNo, '2608290000000000001');
    expect(t.occurredAt, DateTime.utc(2026, 8, 28, 17, 18, 28));
  });

  test('Livin transfer lewat QR: label Nominal, rekening tersamar', () {
    final t = parsed('livin_transfer_qr');
    expect((t.type, t.amount, t.fee, t.merchant), (TxType.transfer, 45000, 0, 'BUDI FIKTIF'));
  });

  test('wondr top-up: jumlah = Total, biaya, referensi', () {
    final t = parsed('wondr_topup');
    expect((t.type, t.amount, t.fee, t.merchant, t.walletRecipient),
        (TxType.topup, 101000, 1000, 'GoPay', 'BUDI FIKTIF'));
    expect(t.referenceNo, '20260324000000000001');
    expect(t.occurredAt, DateTime.utc(2026, 3, 24, 14, 23, 27));
  });

  test('varian penerima top-up', () {
    for (final (recipient, wallet, name) in [
      ('Dana-DNID BUDXX FIKXXX', 'DANA', 'BUDXX FIKXXX'),
      ('6281200000000', 'ShopeePay', null),
      ('GP-6281200000000', 'GoPay', null),
      ('rXXXXXXXXXn', 'OVO', null),
    ]) {
      final r = const ParserRegistry().parse(topUp(recipient, wallet), account: account);
      final t = (r as Parsed).transaction;
      expect((t.merchant, t.walletRecipient), (wallet, name), reason: recipient);
    }
  });

  test('dompet tak dikenal masuk Perlu dicek', () {
    expect(const ParserRegistry().parse(topUp('BUDI FIKTIF', 'LinkAja'), account: account),
        isA<ParseFailed>());
  });

  test('nama dompet sendiri, termasuk tersamar', () {
    for (final (name, own) in [
      ('BUDI FIKTIF', true),
      ('budi fik', true),
      ('BUDXX FIKXXX', true),
      ('BUD** FIK***', true),
      ('ANDXX FIKXXX', false),
      ('BUDXX SANXXX', false),
      ('XXXX XXXX', false),
      ('BUDI LAIN', false),
      ('BUDI', false),
    ]) {
      expect(isOwnWalletName(name, ['Budi Fiktif']), own, reason: name);
    }
    expect(isOwnWalletName('BUDI FIKTIF', [null]), isFalse);
  });

  test('top-up sendiri: merchant nama dompet, tidak internal, juga setelah hitung ulang', () async {
    for (final recipient in ['BUDI FIKTIF', 'Dana-DNID BUDXX FIKXXX', '6281200000000']) {
      final r = await sync(topUp(recipient));
      expect((r.merchant, r.internal), ('GoPay', false), reason: recipient);
      await recomputeInternal(r.repo, 'Budi Fiktif');
      expect(r.repo.transactions['top']!.isInternal, isFalse);
    }
  });

  test('nama pemilik sama dengan nama dompet tidak membuat top-up internal', () {
    expect(isInternalTransfer(TxType.topup, 'DANA', ['Dana']), isFalse);
  });

  test('top-up orang lain: nama ikut di merchant, tidak internal', () async {
    for (final recipient in ['SITI REKAAN', 'Dana-DNID SITXX REKXXX']) {
      final r = await sync(topUp(recipient));
      expect(r.merchant, startsWith('GoPay SIT'));
      expect(r.internal, isFalse);
    }
  });

  test('applyTopUps: belanja dompet memakai top-up sendiri, bukan milik orang lain', () async {
    for (final (recipient, covered) in [('BUDI FIKTIF', 50000.0), ('SITI REKAAN', 0.0)]) {
      final merchant = (await sync(topUp(recipient))).merchant;
      final day = DateTime(2026, 3, 24);
      final out = applyTopUps([
        txn('t', 101000, day, bank: Bank.bni, merchant: merchant, type: TxType.topup, fee: 1000),
        txn('b', 50000, day, bank: Bank.gopay, merchant: 'Kedai Rekaan', type: TxType.other),
      ]);
      expect(out.first.covered, covered, reason: recipient);
    }
  });

  test('bagian nama tersamar bintang tetap dianggap orang lain', () async {
    final r = await sync(topUp('SIT** REK***'));
    expect(r.merchant, 'GoPay SIT** REK***');
    final day = DateTime(2026, 3, 24);
    final out = applyTopUps([
      txn('t', 101000, day, bank: Bank.bni, merchant: r.merchant, type: TxType.topup, fee: 1000),
      txn('b', 50000, day, bank: Bank.gopay, type: TxType.other),
    ]);
    expect(out.first.covered, 0);
    final hidden = const ParserRegistry().parse(topUp('XXXX XXXX'), account: account);
    expect((hidden as Parsed).transaction.walletRecipient, isNull);
  });

  test('salinan untuk orang lain tidak kehilangan data', () async {
    final t = (await sync(topUp('SITI REKAAN'))).repo.transactions['top']!.t;
    expect((t.amount, t.fee, t.referenceNo, t.occurredAt),
        (101000, 1000, '20260324000000000001', DateTime.utc(2026, 3, 24, 14, 23, 27)));
  });

  test('nama pemilik tidak diketahui: penerima bernama dihitung penuh', () async {
    expect((await sync(topUp('BUDI FIKTIF'), owner: null)).merchant, 'GoPay BUDI FIKTIF');
    expect((await sync(topUp('6281200000000'), owner: null)).merchant, 'GoPay');
  });

  test('top-up tanpa blok penerima atau biaya rusak = Perlu dicek', () {
    final f = fixture('wondr_topup');
    for (final body in [
      f.body.replaceFirst('*Penerima*', 'Tujuan'),
      f.body.replaceFirst('| Rp1.000 |', '| - |'),
    ]) {
      expect(send(wondr, f.subject, body), isA<ParseFailed>());
    }
  });

  test('transaksi gagal dan belum berhasil diabaikan', () {
    final r = const ParserRegistry().parse(fixture('wondr_belum'), account: account);
    expect((r as Ignored).reason, 'transaksi tidak berhasil');
  });

  const details = '| Tanggal | 1 Des 2026 |\n| Jam | 10:00:00 WIB |\n| Nominal | Rp 10.000 |';

  test('subjek tak dikenal dengan detail transaksi = Perlu dicek', () {
    for (final (sender, body) in [
      (livin, details),
      (wondr, details.replaceFirst('Jam', 'Waktu')),
      (blu, '| Tgl & Jam Transaksi | 1 Des 2026 10:00:00 WIB |\n| Nominal | Rp 10.000 |'),
    ]) {
      expect(send(sender, 'Jenis Baru', body), isA<ParseFailed>(), reason: sender);
    }
    expect(const ParserRegistry().parse(fixture('livin_tertunda'), account: account),
        isA<ParseFailed>());
  });

  test('uang keluar yang diterima tujuan tidak dianggap uang masuk', () {
    for (final subject in ['Transfer telah diterima penerima', 'Dana diterima bank tujuan']) {
      expect(send(livin, subject, details), isA<ParseFailed>(), reason: subject);
    }
  });

  test('tetap diabaikan', () {
    for (final (sender, subject, body) in [
      (livin, 'Promo Akhir Tahun', 'Diskon hingga Rp 50.000 sampai 31 Des 2026'),
      (livin, 'Kartu Anda Telah Diblokir', '| Tanggal | 1 Des 2026 |\n| Jam | 10:00:00 WIB |'),
      (livin, 'Kode OTP', 'Kode OTP kamu 000000'),
      (livin, 'DANA Berhasil Dihubungkan', '| Tanggal | 1 Des 2026 |\n| Jam | 10:00:00 WIB |'),
      (wondr, 'Tagihan kamu jatuh tempo bulan ini', details.replaceFirst('Jam', 'Waktu')),
      (livin, 'Dana Masuk', details),
      (wondr, 'Kamu terima uang', details),
      (blu, 'Transaksi Masuk', details),
      (livin, 'Pembayaran Tidak Berhasil', details),
      (wondr, 'Transfer belum berhasil', details),
      (livin, 'Top-up Belum Berhasil', details),
      (blu, 'Transaksi belum berhasil', details),
    ]) {
      expect(send(sender, subject, body), isA<Ignored>(), reason: subject);
    }
  });
}
