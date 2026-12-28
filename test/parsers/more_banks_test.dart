/// BRI, BCA (myBCA dan kartu kredit), Jago, dan SeaBank. Semua data fiktif.
library;

import 'package:expense_tracker/gmail/mime_text.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:expense_tracker/parsers/parser_registry.dart';
import 'package:expense_tracker/parsers/text_utils.dart';
import 'package:flutter_test/flutter_test.dart';

import 'parsers_test.dart' show account, auth;

const bri = 'BankBRI@bri.co.id';
const bca = 'bca@bca.co.id';
const card = 'kartukreditbca@bca.co.id';
const card2 = 'kartukreditbca@klikbca.com';
const jago = 'noreply@jago.com';
const sea = 'alerts@seabank.co.id';

final received = DateTime.utc(2026, 12, 7, 9, 30);

ParserResult send(String sender, String subject, String body, {String? results}) =>
    const ParserRegistry().parse(
        EmailMessage(
            id: 'x',
            sender: sender,
            subject: subject,
            body: body,
            receivedAt: received,
            authResults: results ?? auth(sender),
            to: const [account]),
        account: account);

ParsedTransaction ok(ParserResult r) {
  expect(r, isA<Parsed>(),
      reason: r is ParseFailed ? r.reason : (r is Ignored ? r.reason : null));
  return (r as Parsed).transaction;
}

/// Isi email dari pasangan label/nilai, satu sel per baris.
String cells(Map<String, String> m) =>
    [for (final e in m.entries) '${e.key}\n${e.value}'].join('\n');

/// Gaya myBCA: `Label | : | Nilai`.
String colon(Map<String, String> m) =>
    [for (final e in m.entries) '| ${e.key} | : | ${e.value} |'].join('\n');

void main() {
  group('BRI', () {
    final qris = {
      'Tanggal': '05 Mar 2026 | 12:00:37 WIB',
      'Nomor Referensi': '600000000001',
      'Sumber Dana': 'BUDI CONTOH\n0000 0000 0000 000',
      'Jenis Transaksi': 'Pembelian QRIS',
      'Nama Merchant': 'TOKO CONTOH\nBOGOR',
      'Nominal': 'Rp18.000',
      'Nominal Tip': 'Rp0',
      'Biaya Admin': 'Rp0',
    };

    test('QRIS tata letak lama: tanpa Total', () {
      final t = ok(send(bri, 'Pembelian QRIS Berhasil', cells(qris)));
      expect((t.bank, t.type, t.amount, t.merchant), (Bank.bri, TxType.qris, 18000, 'TOKO CONTOH'));
      expect(t.occurredAt, DateTime.utc(2026, 3, 5, 5, 0, 37));
      expect(t.referenceNo, '600000000001');
    });

    test('QRIS tata letak baru: Total Transaksi tanpa Rp', () {
      final t = ok(send(
          bri,
          'Pembelian QRIS Berhasil',
          cells({
            'Total Transaksi': '18.000',
            'Tanggal Transaksi': '01 Desember 2026 , 15:20:08 WIB',
            'No. Ref': '600000000002',
            'Jenis Transaksi': 'QRIS Bayar',
            'Nama Merchant': 'TOKO CONTOH',
            'Nominal': 'Rp18.000',
            'Biaya Admin': 'Rp0',
          })));
      expect((t.type, t.amount, t.occurredAt), (TxType.qris, 18000, DateTime.utc(2026, 12, 1, 8, 20, 8)));
    });

    Map<String, String> transfer(String jenis, {String total = 'Rp102.500'}) => {
          'Tanggal': '09 Oct 2026, 19:45:12 WIB',
          'Nomor Referensi': '600000000003',
          'Jenis Transaksi': jenis,
          'Bank Tujuan': 'BANK CONTOH',
          'Nama Tujuan': 'SITI CONTOH',
          'Nominal': 'Rp100.000',
          'Biaya Admin': 'Rp2.500',
          'Total': total,
        };

    test('transfer sesama, BI-FAST, dan online', () {
      for (final (jenis, type) in [
        ('Transfer Sesama BRI', TxType.transfer),
        ('Transfer BI-FAST', TxType.bifast),
        ('Transfer Online', TxType.transfer),
      ]) {
        final t = ok(send(bri, 'Pemindahan Dana Bank Lain Dalam Negeri', cells(transfer(jenis))));
        expect((t.type, t.amount, t.fee, t.merchant), (type, 102500, 2500, 'SITI CONTOH'), reason: jenis);
        expect(t.occurredAt, DateTime.utc(2026, 10, 9, 12, 45, 12));
      }
    });

    test('top-up dompet seperti wondr', () {
      for (final wallet in ['GoPay', 'OVO', 'DANA', 'ShopeePay']) {
        final t = ok(send(bri, 'Top Up $wallet Berhasil', cells(transfer(wallet))));
        expect((t.type, t.merchant, t.walletRecipient), (TxType.topup, wallet, 'SITI CONTOH'));
      }
    });

    test('BRIVA, pulsa, tagihan, dan PLN', () {
      final base = {
        'Tanggal Transaksi': '05 Mar 2026 , 12:00:00 WIB',
        'Nominal': 'Rp50.000',
        'Biaya Admin': 'Rp1.000',
      };
      final briva = ok(send(bri, 'Pembayaran BRIVA Berhasil',
          cells({...base, 'Jenis Transaksi': 'Pembayaran BRIVA'})));
      expect((briva.type, briva.amount, briva.merchant), (TxType.other, 51000, null));
      final pulsa = ok(send(bri, 'Pembelian Pulsa Berhasil',
          cells({...base, 'Jenis Transaksi': 'Pulsa', 'Provider': 'Operator Contoh'})));
      expect((pulsa.type, pulsa.merchant), (TxType.other, 'Operator Contoh'));
      final bill = ok(send(bri, 'Pembayaran Berhasil',
          cells({...base, 'Jenis Transaksi': 'Tagihan', 'Institusi': 'PDAM CONTOH'})));
      expect((bill.type, bill.merchant), (TxType.other, 'PDAM CONTOH'));
      final pln = {
        'Tanggal Pembayaran': '05 Mar 2026 , 12:00:00 WIB',
        'RP TAG PLN': 'Rp200.000',
        'ADMIN BANK': 'Rp2.500',
      };
      expect(send(bri, 'Pembayaran PLN Berhasil', cells(pln)), isA<ParseFailed>());
      final paid = ok(send(bri, 'Pembayaran PLN Berhasil', cells({...pln, 'Total Bayar': 'Rp202.500'})));
      expect((paid.amount, paid.merchant), (202500, 'PLN'));
    });

    test('Total yang tidak cocok, nol, negatif, status, dan jenis asing', () {
      ParserResult r(Map<String, String> m, [String subject = 'Pemindahan Dana']) =>
          send(bri, subject, cells(m));
      final t = transfer('Transfer Sesama BRI');
      expect(r({...t, 'Total': 'Rp999.999'}), isA<ParseFailed>());
      expect(r({...t, 'Nominal': 'Rp0', 'Total': 'Rp2.500'}), isA<ParseFailed>());
      expect(r({...t, 'Nominal': 'Rp -100.000'}), isA<ParseFailed>());
      expect(r({...t, 'Status': 'Diproses'}), isA<ParseFailed>());
      expect(r({...t, 'Status': 'Gagal'}), isA<Ignored>());
      expect(r(t, 'Pemindahan Dana Gagal'), isA<Ignored>());
      expect(r({...t, 'Jenis Transaksi': 'Setor Tunai Baru'}), isA<ParseFailed>());
      expect(r(t, 'Informasi Transaksi'), isA<ParseFailed>(), reason: 'subjek baru');
      expect(send(bri, 'Pembayaran makin mudah', 'Yuk pakai BRImo untuk bayar apa saja.'),
          isA<Ignored>());
    });
  });

  group('myBCA', () {
    const subject = 'Internet Transaction Journal';
    final base = {'Status': 'Successful', 'Transaction Date': '07 Dec 2026 12:30:01', 'Reference No.': 'ABC123'};

    test('QRIS dengan angka notasi Inggris', () {
      final t = ok(send(
          bca,
          subject,
          colon({...base, 'Transaction Type': 'QRIS Payment', 'Payment to': 'TOKO CONTOH', 'Total Payment': 'IDR 1,250,000.00'})));
      expect((t.bank, t.type, t.amount, t.merchant, t.referenceNo),
          (Bank.bca, TxType.qris, 1250000, 'TOKO CONTOH', 'ABC123'));
      expect(t.occurredAt, DateTime.utc(2026, 12, 7, 5, 30, 1));
    });

    test('lewat HTML dengan sel ":" tersendiri', () {
      final rows = {...base, 'Transaction Type': 'Lifestyle', 'Partner Name': 'MITRA CONTOH', 'Total Payment': 'IDR 75,000.00'};
      final html = '<table>${[for (final e in rows.entries) '<tr><td>${e.key}</td><td>:</td><td>${e.value}</td></tr>'].join()}</table>';
      final t = ok(send(bca, subject, htmlToText(html)));
      expect((t.type, t.amount, t.merchant), (TxType.other, 75000, 'MITRA CONTOH'));
    });

    test('ke rekening BCA, termasuk valuta asing', () {
      final transfer = {...base, 'Transfer Type': 'Transfer to BCA Account', 'Beneficiary Name': 'SITI CONTOH'};
      for (final label in ['Transfer Amount', 'Amount', 'Target Amount']) {
        final t = ok(send(bca, subject, colon({...transfer, label: 'IDR 100,000.00'})));
        expect((t.type, t.amount, t.merchant), (TxType.transfer, 100000, 'SITI CONTOH'), reason: label);
      }
      final fx = ok(send(bca, subject, colon({...transfer, 'Amount': 'IDR 1,600,000.00', 'Target Amount': 'USD 100.00'})));
      expect((fx.amount, fx.foreignAmount), (1600000, 'USD 100.00'));
      expect(send(bca, subject, colon({...transfer, 'Target Amount': 'USD 100.00'})), isA<ParseFailed>());
    });

    test('ke bank lain dengan biaya, BI-FAST', () {
      final t = ok(send(
          bca,
          subject,
          colon({...base, 'Transfer Type': 'Transfer to BANK CONTOH', 'Transfer Method': 'BI FAST', 'Beneficiary Name': 'SITI CONTOH', 'Amount': 'IDR 100,000.00', 'Fee': 'IDR 2,500.00'})));
      expect((t.type, t.amount, t.fee), (TxType.bifast, 102500, 2500));
    });

    test('virtual account: dompet menjadi top-up', () {
      Map<String, String> va(String company) => {
            ...base,
            'Transfer Type': 'Transfer to BCA Virtual Account',
            'Company/Product Name': company,
            'Total Payment': 'IDR 51,000.00',
          };
      final wallet = ok(send(bca, subject, colon(va('GOPAY / TOPUP'))));
      expect((wallet.type, wallet.merchant), (TxType.topup, 'GoPay'));
      final other = ok(send(bca, subject, colon(va('DANA PENSIUN CONTOH / IURAN'))));
      expect((other.type, other.merchant), (TxType.other, 'DANA PENSIUN CONTOH'));
    });

    test('status, pocket, notifikasi, dan tata letak asing', () {
      final qris = {...base, 'Transaction Type': 'QRIS Payment', 'Payment to': 'X', 'Total Payment': 'IDR 5,000.00'};
      ParserResult r(Map<String, String> m, [String s = subject]) => send(bca, s, colon(m));
      expect(r({...qris, 'Status': 'Failed'}), isA<Ignored>());
      expect(r({...qris, 'Status': 'Unsuccessful'}), isA<Ignored>());
      expect(r({...qris, 'Status': 'Pending'}), isA<ParseFailed>());
      expect(r({...qris, 'Total Payment': 'IDR 0.00'}), isA<ParseFailed>());
      expect(r({...qris, 'Total Payment': 'IDR -5,000.00'}), isA<ParseFailed>());
      expect(r({...qris, 'Total Payment': 'IDR 5.000,00'}), isA<ParseFailed>());
      expect(r({...qris, 'Transaction Type': 'Something New'}), isA<ParseFailed>());
      expect(r(qris, 'Jurnal Baru'), isA<ParseFailed>());
      expect(r({...qris, 'Transaction Type': 'Pocket Transaction', 'Status': 'Apa saja'}), isA<Ignored>());
      expect(send(bca, 'Aktivasi', 'Akun myBCA kamu sudah aktif.'), isA<Ignored>());
    });
  });

  group('kartu kredit BCA', () {
    final body = {
      'Nomor Customer': '0000',
      'Nomor Kartu': '0000-XXXX-XXXX-0000',
      'Merchant / ATM': 'TOKO CONTOH',
      'Jenis Transaksi': 'E-COMMERCE',
      'Otentikasi': '3D SECURE',
      'Pada Tanggal': '27-01-2026 00:00:01 WIB',
      'Sejumlah': 'Rp2.000.000,00',
    };

    test('dua alamat pengirim', () {
      for (final sender in [card, card2]) {
        final t = ok(send(sender, 'Credit Card Transaction', colon(body)));
        expect((t.bank, t.type, t.amount, t.merchant), (Bank.bca, TxType.card, 2000000, 'TOKO CONTOH'));
        expect(t.occurredAt, DateTime.utc(2026, 1, 26, 17, 0, 1));
      }
    });

    test('bukan rupiah, nol, ditolak, dan pengembalian', () {
      ParserResult r(Map<String, String> m, [String s = 'Credit Card Transaction']) => send(card, s, cells(m));
      expect(r({...body, 'Sejumlah': 'USD 10.00'}), isA<ParseFailed>());
      expect(r({...body, 'Sejumlah': 'Rp0'}), isA<ParseFailed>());
      expect(r({...body, 'Jenis Transaksi': 'REFUND'}), isA<ParseFailed>());
      expect(r(body, 'Transaksi Kartu Kredit Ditolak'), isA<Ignored>());
      expect(r({...body, 'Status': 'Dibatalkan'}), isA<Ignored>());
      expect(send(card, 'Info', 'Tagihan bulanan sudah bisa dilihat.'), isA<Ignored>());
    });
  });

  group('Jago', () {
    String body(bool english, String to, String amount) => english
        ? 'From:\nBUDI CONTOH\nTo\n$to\nAmount:\n$amount\nTransaction Date\n07 December 2026 14:02 WIB'
        : 'Dari\nBUDI CONTOH\nKe\n$to\nJumlah\n$amount\nTanggal transaksi\n07 Desember 2026 14:02 WIB';
    final at = DateTime.utc(2026, 12, 7, 7, 2);

    test('transfer, dua bahasa', () {
      for (final (subject, english) in [
        ('You have made a transfer', true),
        ('Kamu telah melakukan transfer', false),
      ]) {
        final t = ok(send(jago, subject, body(english, 'SITI CONTOH\nBANK CONTOH • 0000', 'Rp150.000')));
        expect((t.bank, t.type, t.amount, t.merchant, t.occurredAt),
            (Bank.jago, TxType.transfer, 150000, 'SITI CONTOH', at), reason: subject);
      }
    });

    test('pembayaran QR dan bukan QR, dua bahasa', () {
      for (final (subject, english) in [
        ('You have made a payment to TOKO CONTOH', true),
        ('Kamu telah membayar TOKO CONTOH', false),
      ]) {
        final qr = ok(send(jago, subject, body(english, 'TOKO CONTOH\n000000000000000000', 'Rp25.000')));
        expect((qr.type, qr.merchant), (TxType.qris, 'TOKO CONTOH'));
        final other = ok(send(jago, subject, body(english, 'TOKO CONTOH\n0000000000', 'Rp25.000')));
        expect(other.type, TxType.other);
      }
    });

    test('lewat partner dan top-up e-wallet', () {
      final via = ok(send(jago, 'You have made a transaction via MITRA',
          'Jago partner:\nMITRA CONTOH\nAmount\nRp10.000\nTransaction Date\n07 December 2026 14:02 WIB'));
      expect((via.type, via.merchant), (TxType.other, 'MITRA CONTOH'));
      final top = ok(send(jago, 'You have done an e-Wallet top up', body(true, '000000000000', 'Rp50.000')));
      expect((top.type, top.merchant), (TxType.topup, null));
    });

    test('kartu debit dan uang dikembalikan memakai waktu diterima', () {
      final debit = ok(send(jago, 'You have made a transaction using your debit card',
          'Hi BUDI, you made a transaction of Rp64.900 using your Jago debit card.'));
      expect((debit.type, debit.amount, debit.merchant, debit.occurredAt), (TxType.card, 64900, null, received));
      for (final (sentence, to) in [
        ('Your outgoing transfer of Rp25.000 to SITI CONTOH has been reversed.', 'SITI CONTOH'),
        ('Your outgoing transfer of Rp25.000 has been reversed.', null),
      ]) {
        final t = ok(send(jago, 'Money has been reversed', sentence));
        expect((t.type, t.direction, t.amount, t.merchant, t.occurredAt),
            (TxType.refund, Direction.inbound, 25000, to, received));
      }
    });

    test('uang masuk, akun, promo, rusak, dan tata letak asing', () {
      for (final subject in [
        'Your Jago Pocket has received Rp10.000',
        'Your password has been changed',
        'Your Jago card activation is successful',
        'Your Pocket is inactive',
      ]) {
        expect(send(jago, subject, body(true, 'X', 'Rp10.000')), isA<Ignored>(), reason: subject);
      }
      expect(send('info@jago.com', 'You have made a transfer', body(true, 'X', 'Rp10.000')), isA<Ignored>());
      expect(send(jago, 'You have made a transfer', body(true, 'X', 'Rp0')), isA<ParseFailed>());
      expect(send(jago, 'You have made a transfer', body(true, 'X', 'Rp -5.000')), isA<ParseFailed>());
      expect(send(jago, 'You have made a transfer failed', body(true, 'X', 'Rp5.000')), isA<Ignored>());
      expect(send(jago, 'Something new', body(true, 'X', 'Rp5.000')), isA<ParseFailed>());
      expect(send(jago, 'Promo akhir tahun', 'Diskon sampai Rp5.000'), isA<Ignored>());
    });
  });

  group('SeaBank', () {
    const transferSubject = 'Notifikasi Transfer SeaBank';
    Map<String, String> body(Map<String, String> extra, {String amount = 'Rp10.000'}) => {
          'Waktu Transaksi': '02 Nov 2025 20:40',
          'Transfer Dari': 'BUDI CONTOH',
          'Jumlah': amount,
          'No. Referensi': '2000000000',
          ...extra,
        };

    test('transfer sesama dan BI-FAST dengan biaya', () {
      final same = ok(send(sea, transferSubject, cells(body({
        'Jenis Transaksi': 'Real Time - Sesama Rekening SeaBank',
        'Nama Penerima': 'SITI CONTOH',
        'Rekening Tujuan': 'SeaBank - XXXX0000',
      }))));
      expect((same.bank, same.type, same.amount, same.merchant), (Bank.seabank, TxType.transfer, 10000, 'SITI CONTOH'));
      expect(same.occurredAt, DateTime.utc(2025, 11, 2, 13, 40));
      final fast = ok(send(sea, transferSubject, cells(body({
        'Jenis Transaksi': 'Real Time (BI-FAST)',
        'Nama Penerima': 'SITI CONTOH',
        'Biaya': 'Rp2.500',
      }, amount: 'IDR 70.000'))));
      expect((fast.type, fast.amount, fast.fee), (TxType.bifast, 72500, 2500));
    });

    test('top-up e-wallet: DNID = DANA, dompet asing tanpa nama', () {
      ParsedTransaction top(String target) => ok(send(sea, 'Notifikasi Top Up e-Wallet di SeaBank',
          cells(body({'Jenis Transaksi': 'Top Up', 'Rekening Tujuan': target}))));
      final dana = top('DNID BUDXXX CONXXX - 0000 - IDR');
      expect((dana.type, dana.merchant, dana.walletRecipient), (TxType.topup, 'DANA', 'BUDXXX CONXXX'));
      expect(top('GoPay BUDI CONTOH - 0000 - IDR').merchant, 'GoPay');
      final unknown = top('DOMPETBARU - 0000 - IDR');
      expect((unknown.type, unknown.merchant), (TxType.topup, null));
    });

    test('bayar instan dan QRIS', () {
      const subject = 'Notifikasi Transaksi SeaBank Bayar Instan';
      final shop = ok(send(sea, subject, cells(body({'Jenis Transaksi': 'Bayar Instan', 'Nama Merchant': 'Shopee'}))));
      expect((shop.type, shop.merchant), (TxType.other, 'Shopee'));
      final qris = ok(send(sea, subject, cells(body({'Jenis Transaksi': 'QRIS', 'Nama Merchant': 'TOKO CONTOH'}))));
      expect(qris.type, TxType.qris);
    });

    test('akun, gagal, rusak, dan tata letak asing', () {
      for (final subject in ['Selamat datang di SeaBank', 'Touch ID diaktifkan', 'Akun terhubung', 'Akun tidak aktif']) {
        expect(send(sea, subject, 'Halo BUDI CONTOH.'), isA<Ignored>(), reason: subject);
      }
      final m = body({'Jenis Transaksi': 'Real Time (BI-FAST)'});
      expect(send(sea, 'Transfer Gagal', cells(m)), isA<Ignored>());
      expect(send(sea, transferSubject, cells({...m, 'Jumlah': 'Rp0'})), isA<ParseFailed>());
      expect(send(sea, transferSubject, cells({...m, 'Jenis Transaksi': 'Terjadwal'})), isA<ParseFailed>());
      expect(send(sea, 'Notifikasi Baru', cells(m)), isA<ParseFailed>());
    });
  });

  test('uang masuk, pengembalian, pengingat, dan status gagal tidak jadi belanja', () {
    final seabank = cells({
      'Waktu Transaksi': '02 Nov 2025 20:40',
      'Jenis Transaksi': 'Real Time (BI-FAST)',
      'Jumlah': 'Rp10.000',
    });
    expect(send(sea, 'Notifikasi Transfer Masuk SeaBank', seabank), isA<Ignored>());
    expect(send(sea, 'Notifikasi Transfer SeaBank', '$seabank\nStatus\nGagal'), isA<Ignored>());
    final transfer = cells({
      'To': 'SITI CONTOH',
      'Amount': 'Rp150.000',
      'Transaction Date': '07 December 2026 14:02 WIB',
    });
    expect(send(jago, 'You have made a transfer', '$transfer\nStatus\nFailed'), isA<Ignored>());
    expect(send(jago, 'Reminder: your scheduled transfer is tomorrow', transfer), isA<ParseFailed>());
    expect(ok(send(jago, 'You have made a payment to RECEIVED COFFEE', transfer)).amount, 150000);
    expect(
        send(jago, 'Kamu telah bertransaksi dengan kartu debit',
            'Transaksi sebesar Rp64.900 dengan kartu debit Jago.'),
        isA<ParseFailed>());
    expect(
        send(jago, 'Uang kamu telah dikembalikan', 'Transfer Rp25.000 ke SITI telah dikembalikan.'),
        isA<ParseFailed>());
    expect(
        send(card, 'Reversal Transaksi Kartu Kredit',
            cells({'Pada Tanggal': '27-01-2026 00:00:01 WIB', 'Sejumlah': 'Rp2.000.000,00'})),
        isA<ParseFailed>());
    expect(send(bri, 'Pemindahan Dana', 'Jenis Transaksi\nTransfer Sesama BRI\nStatus Gagal\nNominal\nRp5.000'),
        isA<Ignored>());
  });

  test('pengirim palsu atau tidak lolos DKIM/DMARC diabaikan', () {
    final body = cells({'Tanggal': '05 Mar 2026 , 12:00 WIB', 'Total': 'Rp5.000'});
    for (final sender in [bri, bca, card, card2, jago, sea]) {
      final r = send(sender, 'Pembelian', body, results: 'mx.google.com; dkim=fail; dmarc=fail');
      expect((r as Ignored).reason, 'pengirim tidak terverifikasi', reason: sender);
    }
    for (final sender in ['bankbri@bri.co.id.contoh.com', 'bca@bca-co.id', 'alerts@seabank.co.id.id']) {
      expect((send(sender, 'Pembelian', body) as Ignored).reason, 'pengirim tidak dikenal');
    }
  });

  test('angka Inggris hanya lewat fungsinya sendiri', () {
    expect(parseEnglishIdr('IDR 1,250,000.00'), 1250000);
    expect(parseEnglishIdr('IDR 1.250.000,00'), isNull);
    expect(parseRupiah('IDR 1,250,000.00'), isNull);
    expect(parseEnglishIdr('USD 100.00'), isNull);
  });
}
