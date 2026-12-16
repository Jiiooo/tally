import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/category_style.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'auth_provider.dart';
import 'register_screen.dart';
import 'registration.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final auth = context.watch<AuthProvider>();

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0, box.maxHeight - 72),
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Buku Kas',
                      style: tt.headlineMedium?.copyWith(
                        fontSize: 28,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Catat pengeluaran non-tunai otomatis dari email m-banking.',
                      style: tt.headlineMedium?.copyWith(
                        fontSize: 30,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 32),
                    Text(
                      'Mendukung Livin\' Mandiri, wondr BNI, dan blu BCA Digital.',
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(height: 24),
                    const _SampleTransaction(),
                    const Spacer(),
                    const SizedBox(height: 24),
                    GoogleButton(
                      label: 'Masuk dengan Google',
                      busy: auth.isLoading,
                      onPressed: () => authenticate(
                        context,
                        context.read<AuthProvider>().signInWithGoogle,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: auth.isLoading
                          ? null
                          : () => _openRegister(context),
                      child: const Text('Daftar dengan Google'),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Email dibaca di perangkatmu. Isi email tidak disimpan di server.',
                      style: tt.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openRegister(BuildContext context) {
    final auth = context.read<AuthProvider>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider.value(
          value: auth,
          child: const RegisterScreen(),
        ),
      ),
    );
  }
}

/// Jalankan Masuk/Daftar. Berhasil: tutup layar di atas gerbang. Ditolak:
/// kembali ke layar awal dengan pesannya.
Future<void> authenticate(
  BuildContext context,
  Future<String?> Function() action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  messenger.hideCurrentSnackBar();
  final message = await action();
  if (message == 'SILENT_CANCEL') return;
  if (message == null || message == alreadyRegisteredMessage) {
    navigator.popUntil((r) => r.isFirst);
  }
  if (message != null) messenger.showSnackBar(SnackBar(content: Text(message)));
}

/// Tombol Google netral dengan tanda "G" sesuai pedoman branding Sign in with Google.
/// Warna tetap milik Google, bukan token tema. Aset: play-services-base 18.5.0.
class GoogleButton extends StatelessWidget {
  const GoogleButton({
    super.key,
    required this.label,
    required this.busy,
    required this.onPressed,
  });
  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return OutlinedButton.icon(
      onPressed: busy ? null : onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: dark ? const Color(0xFF131314) : Colors.white,
        disabledBackgroundColor: dark ? const Color(0xFF131314) : Colors.white,
        foregroundColor: dark
            ? const Color(0xFFE3E3E3)
            : const Color(0xFF1F1F1F),
        side: BorderSide(
          color: dark ? const Color(0xFF8E918F) : const Color(0xFF747775),
        ),
      ),
      icon: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: 'Memproses',
              ),
            )
          : Image.asset(
              'assets/images/google_g.png',
              width: 18,
              height: 18,
              excludeFromSemantics: true,
            ),
      label: Text(label),
    );
  }
}

/// Contoh fiktif hasil catatan otomatis. Bentuknya mengikuti baris transaksi,
/// tapi tidak bisa diketuk.
class _SampleTransaction extends StatelessWidget {
  const _SampleTransaction();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Contoh', style: small),
          const SizedBox(height: 4),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CategoryAvatar(
                  Category(
                    id: '',
                    name: 'Makan & Minum',
                    icon: 'restaurant',
                    color: '#D9822B',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Warung Bu Tini',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text('QRIS · Mandiri · 19:07', style: small),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(Fmt.rupiah(37000), style: theme.textTheme.amountRow),
              ],
            ),
          ),
          const Divider(),
        ],
      ),
    );
  }
}
