import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

/// Kunci antar-isolate dalam satu proses (aplikasi dan worker latar).
///
/// Kunci berkas tidak bisa dipakai: di Android ia milik proses, bukan isolate.
/// Di sini pemegang mendaftarkan sebuah port bernama dan menjawab "ping". Nama
/// yang pemiliknya tidak menjawab milik isolate yang sudah mati dan diambil alih.
class IsolateLock {
  const IsolateLock(
    this.name, {
    this.probe = const Duration(seconds: 3),
    this.retry = const Duration(milliseconds: 100),
  });

  /// Refresh token Supabase.
  static const session = IsolateLock('tally.session');

  /// Satu sinkron sekaligus.
  static const sync = IsolateLock('tally.sync');

  /// Dipegang selama aplikasi tampil di layar.
  static const ui = IsolateLock('tally.ui');

  /// Anggaran: baca, beri tahu, simpan.
  static const budget = IsolateLock('tally.budget');

  /// Menampilkan notifikasi latar; keluar akun menunggunya.
  static const notify = IsolateLock('tally.notify');

  final String name;

  /// Berapa lama pemegang boleh diam sebelum dianggap mati.
  final Duration probe;
  final Duration retry;

  /// Fungsi pelepas, atau null bila masih dipegang pemilik hidup setelah [wait].
  /// Tidak reentrant. Tanpa rebutan, selesai tanpa menunggu pesan apa pun.
  Future<void Function()?> acquire({Duration wait = Duration.zero}) async {
    final waited = Stopwatch()..start();
    while (true) {
      final port = ReceivePort();
      port.listen((message) {
        if (message is SendPort) message.send(true);
      });
      if (IsolateNameServer.registerPortWithName(port.sendPort, name)) {
        return () {
          if (IsolateNameServer.lookupPortByName(name) == port.sendPort) {
            IsolateNameServer.removePortNameMapping(name);
          }
          port.close();
        };
      }
      port.close();
      if (!await isHeld()) continue;
      if (waited.elapsed >= wait) return null;
      await Future<void>.delayed(retry);
    }
  }

  /// true bila ada pemilik yang masih menjawab. Nama milik isolate mati dibersihkan.
  Future<bool> isHeld() async {
    final owner = IsolateNameServer.lookupPortByName(name);
    if (owner == null) return false;
    final reply = ReceivePort();
    try {
      owner.send(reply.sendPort);
      await reply.first.timeout(probe);
      return true;
    } on TimeoutException {
      // Hanya pemilik yang baru saja di-ping; pemilik baru tidak boleh tergusur.
      if (IsolateNameServer.lookupPortByName(name) == owner) {
        IsolateNameServer.removePortNameMapping(name);
      }
      return false;
    } finally {
      reply.close();
    }
  }
}
