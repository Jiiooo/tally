/// Semua pengelompokan dan tampilan waktu memakai WIB (UTC+7), tidak tergantung
/// zona perangkat. Nilai "WIB" adalah DateTime yang field-nya jam dinding WIB.
library;

const _offset = Duration(hours: 7);

DateTime toWib(DateTime instant) => instant.toUtc().add(_offset);

/// Kebalikan [toWib]: field jam dinding WIB menjadi instan UTC.
DateTime fromWib(DateTime w) =>
    DateTime.utc(w.year, w.month, w.day, w.hour, w.minute, w.second).subtract(_offset);
