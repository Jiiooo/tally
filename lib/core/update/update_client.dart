import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'update_info.dart';

/// Satu GET ke `version.json`, tanpa header pengenal, tanpa mengikuti pengalihan.
/// Melempar bila gagal, bukan 200, atau lebih besar dari [maxUpdateBytes].
class UpdateClient {
  UpdateClient({http.Client Function()? connect, this.timeout = const Duration(seconds: 10)})
    : _connect = connect ?? _plain;

  final http.Client Function() _connect;
  final Duration timeout;

  static http.Client _plain() => IOClient(HttpClient()..userAgent = null);

  Future<List<int>> fetch() async {
    final client = _connect();
    try {
      return await _read(client).timeout(timeout);
    } finally {
      client.close();
    }
  }

  Future<List<int>> _read(http.Client client) async {
    final request = http.Request('GET', Uri.parse(versionUrl))..followRedirects = false;
    final response = await client.send(request);
    if (response.statusCode != 200) throw http.ClientException('status ${response.statusCode}');
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      bytes.addAll(chunk);
      if (bytes.length > maxUpdateBytes) throw http.ClientException('terlalu besar');
    }
    return bytes;
  }
}
