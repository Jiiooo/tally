import '../../core/language.dart';

import 'package:flutter/material.dart';

/// Yang harus diketik sebelum tombol hapus aktif.
String get deleteConfirmWord => tr('HAPUS', 'DELETE');

/// Konfirmasi hapus akun. [onDelete] mengembalikan null bila akun terhapus,
/// atau pesan untuk ditampilkan di sini.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({
    super.key,
    required this.email,
    required this.onDelete,
    required this.onExport,
  });

  final String email;
  final Future<String?> Function() onDelete;
  final void Function(BuildContext context) onExport;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _word = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    // Diambil sebelum menunggu: gerbang login berganti selagi berjalan.
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _message = null;
    });
    final message = await widget.onDelete();
    if (message == null) {
      navigator.popUntil((route) => route.isFirst);
    } else if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Hapus akun', 'Delete account'))),
        body: ListView(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            Text(
              tr('Akun yang dihapus', 'Account to delete'),
              style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            Text(widget.email, style: theme.textTheme.titleMedium),
            const SizedBox(height: 16),
            Text(
              tr('Semua transaksi, kategori, aturan, anggaran, dan akun Tally-mu dihapus dari server.', 'All your transactions, categories, rules, budgets, and your Tally account are deleted from the server.'),
            ),
            const SizedBox(height: 8),
            Text(
              tr('Tidak bisa dibatalkan.', "This can't be undone."),
              style: theme.textTheme.titleMedium?.copyWith(color: cs.error),
            ),
            const SizedBox(height: 8),
            Text(tr('Email bank di Gmail tidak disentuh.', "Bank emails in Gmail aren't touched.")),
            const SizedBox(height: 20),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: _busy ? null : () => widget.onExport(context),
              child: Text(tr('Ekspor dulu', 'Export first')),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _word,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: tr('Ketik HAPUS untuk melanjutkan', 'Type DELETE to continue')),
            ),
            const SizedBox(height: 16),
            if (_message != null) ...[
              Semantics(
                liveRegion: true,
                child: Text(_message!, style: theme.textTheme.bodyMedium?.copyWith(color: cs.error)),
              ),
              const SizedBox(height: 16),
            ],
            ValueListenableBuilder(
              valueListenable: _word,
              builder: (context, value, _) => FilledButton(
                style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
                onPressed: !_busy && value.text.trim() == deleteConfirmWord ? _delete : null,
                child: Text(tr('Hapus akun selamanya', 'Delete account forever')),
              ),
            ),
            if (_busy) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(semanticsLabel: tr('Menghapus akun', 'Deleting account')),
              const SizedBox(height: 8),
              Text(tr('Menghapus akun… Jangan tutup aplikasi.', 'Deleting account… Keep the app open.')),
            ],
          ],
        ),
      ),
    );
  }
}
