import 'package:expense_tracker/background/background_state.dart';
import 'package:expense_tracker/background/notices.dart';
import 'package:expense_tracker/core/formatters.dart';
import 'package:expense_tracker/core/language.dart';
import 'package:expense_tracker/core/language_controller.dart';
import 'package:expense_tracker/data/bills.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en');
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => appLanguage = AppLanguage.id);

  test('tr, jamak, dan urutan', () {
    expect(tr('Simpan', 'Save'), 'Simpan');
    appLanguage = AppLanguage.en;
    expect(tr('Simpan', 'Save'), 'Save');
    expect(plural(1, 'transaction'), '1 transaction');
    expect(plural(3, 'transaction'), '3 transactions');
    expect(plural(2, 'category', 'categories'), '2 categories');
    expect([for (final n in [1, 2, 3, 4, 11, 12, 13, 15, 21, 22, 23, 31]) ordinal(n)], [
      '1st', '2nd', '3rd', '4th', '11th', '12th', '13th', '15th', '21st', '22nd', '23rd', '31st',
    ]);
  });

  test('pilihan disimpan; kosong atau tak dikenal berarti Indonesia', () async {
    expect((await LanguageController.load()).language, AppLanguage.id);
    SharedPreferences.setMockInitialValues({languageKey: 'fr'});
    expect((await LanguageController.load()).language, AppLanguage.id);

    SharedPreferences.setMockInitialValues({});
    final controller = await LanguageController.load();
    var notified = 0;
    controller.addListener(() => notified++);
    await controller.setLanguage(AppLanguage.en);
    await controller.setLanguage(AppLanguage.en);
    expect(notified, 1);
    expect((await SharedPreferences.getInstance()).getString(languageKey), 'en');
    appLanguage = AppLanguage.id;
    expect((await LanguageController.load()).language, AppLanguage.en);
  });

  test('pilihan bahasa bertahan sesudah keluar akun dan hapus akun', () async {
    SharedPreferences.setMockInitialValues({languageKey: 'en'});
    await const BackgroundState().bind('u1');
    await const BackgroundState().clear();
    await const BackgroundState().forget('u1');
    expect((await SharedPreferences.getInstance()).getString(languageKey), 'en');
  });

  test('tanggal mengikuti bahasa, angka rupiah tidak', () {
    final day = DateTime(2026, 12, 15, 19, 7), now = DateTime(2026, 12, 15);
    expect(Fmt.date(day), '15 Des 2026');
    expect(dayHeader(day, now), 'Hari ini · Sel, 15 Des');
    expect(Fmt.rupiahShort(5500000), 'Rp 5,5 jt');
    appLanguage = AppLanguage.en;
    expect(Fmt.date(day), '15 Dec 2026');
    expect(day.monthLabel, 'December 2026');
    expect(billDate(day), '15 Dec');
    expect(dayHeader(day, now), 'Today · Tue, 15 Dec');
    expect(dayHeader(DateTime(2026, 12, 14), now), 'Yesterday · Mon, 14 Dec');
    expect(dayHeader(DateTime(2026, 9, 1), now), 'Tue, 1 Sep');
    expect(Fmt.rupiah(1919000), 'Rp 1.919.000');
    expect(Fmt.rupiahShort(850000), 'Rp 850K');
    expect(Fmt.rupiahShort(5500000), 'Rp 5,5M');
  });

  test('saluran notifikasi: id tetap, nama mengikuti bahasa', () {
    expect(NoticeChannel.bill.label, 'Tagihan rutin');
    appLanguage = AppLanguage.en;
    expect(NoticeChannel.bill.label, 'Recurring bills');
    expect([for (final c in NoticeChannel.values) c.id], ['transaksi', 'anggaran', 'tagihan']);
  });

  group('pesan sinkron latar yang tersimpan', () {
    const message = 'Pesan contoh.';
    final at = DateTime(2026, 12, 15);

    Future<LastRun> stored() async {
      await const BackgroundState().bind('u1');
      await const BackgroundState().record(LastRun(at, RunStatus.problem, message: message));
      return (await const BackgroundState().read('u1')).last!;
    }

    test('dipakai selama bahasanya sama', () async {
      expect((await stored()).summary, message);
      appLanguage = AppLanguage.en;
      expect((await stored()).summary, message);
    });

    test('bahasa lain: kalimat gagal umum', () async {
      final run = await stored();
      appLanguage = AppLanguage.en;
      expect(run.summary, "Didn't work. Tally will try again later.");
    });

    test('catatan lama tanpa bahasa tetap terbaca', () async {
      SharedPreferences.setMockInitialValues({
        'bg_owner': 'u1',
        'bg_last':
            '{"at":"2026-12-15T00:00:00.000Z","status":"problem","count":0,"message":"$message"}',
      });
      final run = (await const BackgroundState().read('u1')).last!;
      expect(run.summary, message);
      appLanguage = AppLanguage.en;
      expect(run.summary, "Didn't work. Tally will try again later.");
    });
  });
}
