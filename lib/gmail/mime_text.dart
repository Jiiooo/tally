/// Ambil teks dari payload MIME Gmail. Pure function.
library;

import 'dart:convert';

import 'package:googleapis/gmail/v1.dart';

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
  final bytes = part.body!.dataAsBytes;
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

/// Strip HTML; batas blok/sel menjadi baris baru agar label dan nilai terpisah.
String htmlToText(String html) {
  final text = html
      .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ')
      .replaceAll(
          RegExp(r'<(head|style|script|title)\b[^>]*>.*?</\1\s*>',
              dotAll: true, caseSensitive: false),
          ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(
          RegExp(r'</?(br|p|div|tr|td|th|table|h[1-6]|li|ul|ol)\b[^>]*>', caseSensitive: false),
          '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '');
  return _unescape(text)
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'[  ]+'), ' ').trim())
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
