import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'auth_provider.dart';
import 'login_screen.dart';

/// Daftar: jelaskan dulu apa yang terjadi pada email, baru minta akun Google.
class RegisterScreen extends StatelessWidget {
  const RegisterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final busy = context.watch<AuthProvider>().isLoading;

    Widget point(IconData icon, String title, String body) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: cs.primary),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(body,
                    style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
          ]),
        );

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              children: [
                Semantics(
                  header: true,
                  child: Text('Daftar di Buku Kas',
                      style: theme.textTheme.headlineMedium?.copyWith(fontSize: 30)),
                ),
                const SizedBox(height: 8),
                point(Icons.mark_email_read_outlined, 'Membaca email bank',
                    'Buku Kas membaca email notifikasi bank di Gmail-mu. Hanya baca: tidak bisa mengirim atau menghapus email.'),
                const Divider(),
                point(Icons.phone_android_outlined, 'Diproses di HP-mu',
                    'Isi email tidak dikirim ke server. Yang disimpan hanya catatan hasilnya, seperti nominal, penerima, dan waktu.'),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                      color: cs.surfaceContainer, borderRadius: BorderRadius.circular(14)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.info_outline, color: cs.onSurfaceVariant, semanticLabel: 'Info'),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Aplikasi masih diuji. Sebelum Gmail bisa dibaca, pemilik aplikasi harus '
                        'menambahkan alamat Gmail-mu sebagai pengguna uji.',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ]),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: SizedBox(
              width: double.infinity,
              child: GoogleButton(
                label: 'Daftar dengan Google',
                busy: busy,
                onPressed: () =>
                    authenticate(context, context.read<AuthProvider>().registerWithGoogle),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
