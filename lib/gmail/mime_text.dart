/// Ambil teks dari payload MIME Gmail. Pure function.
library;

import 'dart:convert';

import 'package:googleapis/gmail/v1.dart';

/// Batas byte yang di-decode per bagian; sisanya dipotong. Email bank jauh di
/// bawah ini, sedangkan body raksasa bisa dikirim siapa saja.
const maxBodyBytes = 256 * 1024;

/// Body teks yang besar dikirim Gmail sebagai `attachmentId`: ambil datanya dan
/// taruh di `body.data` agar [extractPlainText] bisa membacanya.
Future<void> inlineAttachmentBodies(
  MessagePart? part,
  Future<String?> Function(String attachmentId) load,
) async {
  if (part == null) return;
  final mime = part.mimeType?.toLowerCase();
  final id = part.body?.attachmentId;
  if ((part.filename ?? '').isEmpty &&
      (mime == 'text/plain' || mime == 'text/html') &&
      part.body?.data == null &&
      id != null) {
    part.body!.data = await load(id);
  }
  for (final child in part.parts ?? const <MessagePart>[]) {
    await inlineAttachmentBodies(child, load);
  }
}

/// Utamakan `text/plain`; bila tidak ada/kosong, strip `text/html`.
String extractPlainText(MessagePart? payload) {
  if (payload == null) return '';
  String? plain;
  String? html;
  void walk(MessagePart part) {
    final isAttachment = (part.filename ?? '').isNotEmpty;
    if (!isAttachment && part.body?.data != null) {
      final mime = part.mimeType?.toLowerCase();
      if (mime == 'text/plain') plain ??= _decode(part);
      if (mime == 'text/html') html ??= _decode(part);
    }
    part.parts?.forEach(walk);
  }

  walk(payload);
  if (plain != null && plain!.trim().isNotEmpty) return plain!;
  return html == null ? '' : htmlToText(html!);
}

String _decode(MessagePart part) {
  var bytes = part.body!.dataAsBytes;
  if (bytes.length > maxBodyBytes) bytes = bytes.sublist(0, maxBodyBytes);
  final contentType = part.headers
          ?.where((h) => h.name?.toLowerCase() == 'content-type')
          .firstOrNull
          ?.value
          ?.toLowerCase() ??
      '';
  if (contentType.contains('iso-8859-1') || contentType.contains('windows-1252')) {
    return latin1.decode(bytes, allowInvalid: true);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

final _rawBlockOpen = RegExp(r'(head|style|script|title)\b', caseSensitive: false);
final _lineTag =
    RegExp(r'/?(br|p|div|tr|td|th|table|h[1-6]|li|ul|ol)\b', caseSensitive: false);
/// `<` yang tidak diikuti ini adalah teks biasa ("1 < 2"), bukan tag.
final _tagStart = RegExp(r'[a-zA-Z/!?]');
final _whitespace = RegExp(r'\s+');

/// Strip HTML; batas blok/sel menjadi baris baru agar label dan nilai terpisah.
///
/// Pemindai satu lintasan, bukan regex: HTML berasal dari pengirim mana pun, dan
/// pembuka tanpa penutup membuat regex backtracking kuadratik. Setiap penutup
/// yang ternyata tidak ada dicari sekali saja.
String htmlToText(String html) {
  final out = StringBuffer();
  void text(int from, [int? to]) =>
      out.write(html.substring(from, to).replaceAll(_whitespace, ' '));
  final unclosed = <String>{};
  var copied = 0; // awal teks yang belum ditulis
  var at = 0; // posisi pencarian '<'
  while (true) {
    final open = html.indexOf('<', at);
    if (open < 0) break;
    if (_tagStart.matchAsPrefix(html, open + 1) == null) {
      at = open + 1;
      continue;
    }
    int? end; // posisi sesudah konstruksi yang dibuang
    var replacement = ' ';
    if (html.startsWith('<!--', open) && !unclosed.contains('<!--')) {
      final close = html.indexOf('-->', open + 4);
      close < 0 ? unclosed.add('<!--') : end = close + 3;
    }
    if (end == null) {
      final gt = html.indexOf('>', open + 1);
      if (gt < 0) break; // tidak ada tag lagi
      final name = _rawBlockOpen.matchAsPrefix(html, open + 1)?.group(1)?.toLowerCase();
      if (name != null && !unclosed.contains(name)) {
        final closing = RegExp('</$name\\s*>', caseSensitive: false)
            .allMatches(html, gt + 1)
            .firstOrNull;
        closing == null ? unclosed.add(name) : end = closing.end;
      }
      if (end == null) {
        end = gt + 1;
        replacement = _lineTag.matchAsPrefix(html, open + 1) != null ? '\n' : '';
      }
    }
    text(copied, open);
    out.write(replacement);
    copied = at = end;
  }
  text(copied);
  return _unescape(out.toString())
      .split('\n')
      .map((l) => l.replaceAll(RegExp('[  ]+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .join('\n');
}

const _entities = {
  'nbsp': ' ', 'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'",
  'bull': '•', 'middot': '·', 'ndash': '–', 'mdash': '—', 'zwnj': '', 'copy': '©',
  'ldquo': '“', 'rdquo': '”', 'lsquo': '‘', 'rsquo': '’',
};

String _unescape(String s) =>
    s.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (m) {
      final e = m[1]!;
      if (e.startsWith('#')) {
        final code = e[1] == 'x' || e[1] == 'X'
            ? int.tryParse(e.substring(2), radix: 16)
            : int.tryParse(e.substring(1));
        return code == null || code > 0x10ffff ? m[0]! : String.fromCharCode(code);
      }
      return _entities[e] ?? m[0]!;
    });
