import 'dart:convert';

import 'package:expense_tracker/core/wib.dart';
import 'package:expense_tracker/data/csv_export.dart';
import 'package:expense_tracker/data/dashboard_stats.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/data/top_up.dart';
import 'package:expense_tracker/parsers/bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_ledger.dart';

/// Pembaca RFC 4180 kecil, agar tes memeriksa isi sel apa adanya.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',' || c == '\r') {
      row.add(cell.toString());
      cell.clear();
      if (c == '\r') {
        expect(text[++i], '\n', reason: 'baris diakhiri CRLF');
        rows.add(row);
        row = [];
      }
    } else {
      cell.write(c);
    }
  }
  return rows;
}

String decode(List<int> bytes) {
  expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
  return utf8.decode(bytes.sublist(3));
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  /// Semua jenis yang memengaruhi total. Data fiktif.
  final history = [
    txn('fee', 102500, DateTime(2026, 12, 3, 8), fee: 2500, type: TxType.bifast),
    txn('refund', 20000.25, DateTime(2026, 12, 4, 9), type: TxType.refund, bank: Bank.blu),
    txn('internal', 500000, DateTime(2026, 12, 5), type: TxType.transfer, internal: true),
    txn('topup', 101000, DateTime(2026, 12, 1), merchant: 'GOPAY TOPUP', fee: 1000,
        type: TxType.topup),
    txn('wallet', 60000, DateTime(2026, 12, 20), bank: Bank.gopay, manual: true),
    txn('earlier', 75000.5, DateTime(2026, 3, 2)),
    txn('lastYear', 33000, DateTime(2025, 12, 31, 23, 59)),
  ];
  final now = DateTime(2026, 12, 23, 10);

  test('jumlah kolom Dihitung sama dengan total aplikasi untuk tiap periode', () {
    final all = applyTopUps(history);
    for (final period in ExportPeriod.values) {
      final rows = exportRows(all, period, now);
      final table = parseCsv(decode(buildCsv(rows, const [food])));
      final column = table.first.indexOf('Dihitung');
      final sum = table.skip(1).fold(0, (s, r) => s + (double.parse(r[column]) * 100).round());
      final total = netTotal(all.where((t) => period.includes(t.occurredAt, now)));
      expect(sum / 100, total, reason: period.name);
    }
    // Sama dengan angka Ringkasan, yang menghitung top-up per jendela bulan.
    expect(
      netTotal(exportRows(all, ExportPeriod.month, now)),
      MonthStats.of(history, DateTime(2026, 12), today: now).total,
    );
  });

  test('kolom berurutan, angka polos, top-up terpakai dan transfer internal', () {
    final table = parseCsv(decode(buildCsv(
      exportRows(applyTopUps(history), ExportPeriod.month, now),
      const [food],
    )));
    expect(table.first, [
      'Tanggal', 'Jam', 'Sumber', 'Jenis', 'Arah', 'Nama', 'Kategori', 'Nominal', 'Biaya',
      'Dihitung', 'Transfer internal', 'Mata uang asing', 'No referensi', 'Catatan', 'Asal', //
    ]);
    // Terbaru dulu.
    expect(table.skip(1).map((r) => r[0]), [
      '2026-12-20', '2026-12-05', '2026-12-04', '2026-12-03', '2026-12-01', //
    ]);
    expect(table[1], [
      '2026-12-20', '00:00', 'GoPay', 'QRIS', 'Keluar', '', 'Makan & Minum', '60000', '0', //
      '60000', 'Tidak', '', '', '', 'Manual',
    ]);
    expect(table[2].sublist(7, 11), ['500000', '0', '0', 'Ya']);
    expect(table[3].sublist(4, 10), ['Masuk', '', 'Makan & Minum', '20000.25', '0', '-20000.25']);
    // Rp 101.000 dikurangi 60.000 yang sudah tercatat di GoPay.
    expect(table[5].sublist(7, 10), ['101000', '1000', '41000']);
  });

  test('periode mengikuti jam dinding WIB', () {
    // 31 Des 2025 17:30 UTC = 1 Jan 2026 00:30 WIB.
    final t = txn('a', 1000, toWib(DateTime.utc(2025, 12, 31, 17, 30)));
    expect(exportRows([t], ExportPeriod.year, DateTime(2026, 1, 1)), [t]);
    expect(exportRows([t], ExportPeriod.month, DateTime(2025, 12, 31)), isEmpty);
  });

  test('nama berkas per periode', () {
    expect(ExportPeriod.values.map((p) => p.fileName(now)), [
      'tally-2026-12.csv', 'tally-2026.csv', 'tally-semua.csv', //
    ]);
  });

  test('teks yang bisa jadi rumus diberi apostrof', () {
    for (final bad in [
      '=1+1', '+62', '-5', '@SUM(A1)', '＝1', '＠x', '  =1', '\ttab', '\rcr', //
    ]) {
      expect(guardFormula(bad), "'$bad");
    }
    expect(guardFormula('\n=1'), "'\n'=1");
    for (final fine in ['', 'Warung = Enak', 'a@b', '  biasa', '12345']) {
      expect(guardFormula(fine), fine);
    }
  });

  test('pemisah titik koma atau baris baru di dalam teks tidak membuka rumus', () {
    expect(guardFormula('toko;=1+1'), "toko;'=1+1");
    expect(guardFormula('toko; "@x";-2'), "toko; \"'@x\";'-2");
    expect(guardFormula('a\r\n=1'), "a\r\n'=1");
    expect(guardFormula('=a;=b'), "'=a;'=b");
    expect(guardFormula('Kopi; roti - 2'), 'Kopi; roti - 2');
  });

  test('semua sel teks dijaga dan dikutip; kolom angka tidak diubah', () {
    const evil = '=HYPERLINK("x"),\r\nbaris';
    final row = Txn(
      id: 'x',
      bank: Bank.mandiri,
      type: TxType.refund,
      direction: Direction.inbound,
      amount: 5000,
      occurredAt: now,
      merchant: evil,
      categoryId: 'c',
      note: '-catatan',
      referenceNo: '+123',
      foreignAmount: '@USD 1',
    );
    final cells = parseCsv(decode(buildCsv([row], const [Category(id: 'c', name: '=Kat')])))[1];
    expect(cells[5], "'$evil");
    expect(cells[6], "'=Kat");
    expect(cells.sublist(11, 14), ["'@USD 1", "'+123", "'-catatan"]);
    expect(cells[9], '-5000');
  });
}
