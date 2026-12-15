import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'auth_provider.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final auth = context.watch<AuthProvider>();

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Buku Kas',
                  style: tt.headlineMedium?.copyWith(fontSize: 28, color: cs.primary)),
              const SizedBox(height: 24),
              Text('Catat pengeluaran non-tunai otomatis dari email m-banking.',
                  style: tt.headlineMedium?.copyWith(fontSize: 30, height: 1.2)),
              const SizedBox(height: 32),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: const [
                  _BankTag('Livin\' Mandiri'),
                  _BankTag('wondr BNI'),
                  _BankTag('blu BCA Digital'),
                  _BankTag('Bank Jago'),
                ],
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: auth.isLoading ? null : () => _signIn(context),
                icon: auth.isLoading
                    ? const SizedBox(
                        width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.account_circle_outlined),
                label: const Text('Masuk dengan Google'),
              ),
              const SizedBox(height: 16),
              Text(
                'Email dibaca di perangkatmu. Isi email tidak disimpan di server.',
                style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _signIn(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final err = await context.read<AuthProvider>().signInWithGoogle();
    if (err != null && err != 'SILENT_CANCEL') {
      messenger.showSnackBar(SnackBar(content: Text('Gagal masuk: $err')));
    }
  }
}

class _BankTag extends StatelessWidget {
  const _BankTag(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(label, style: Theme.of(context).textTheme.labelMedium),
    );
  }
}
