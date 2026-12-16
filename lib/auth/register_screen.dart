import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/motion.dart';
import '../core/tally_logo.dart';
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

    Widget point(IconData icon, String title, String body) => Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
              color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(24)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: cs.primaryContainer, borderRadius: BorderRadius.circular(15)),
              child: Icon(icon, color: cs.onPrimaryContainer),
            ),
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
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Align(alignment: Alignment.centerLeft, child: DrawnTallyLogo(size: 56)),
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text('Daftar di Tally',
                      style: theme.textTheme.headlineMedium?.copyWith(fontSize: 30)),
                ),
                const SizedBox(height: 8),
                point(Icons.mark_email_read_outlined, 'Membaca email bank',
                    'Tally membaca email notifikasi bank di Gmail-mu. Hanya baca: tidak bisa mengirim atau menghapus email.'),
                point(Icons.phone_android_outlined, 'Diproses di HP-mu',
                    'Isi email tidak dikirim ke server. Yang disimpan hanya catatan hasilnya, seperti nominal, penerima, dan waktu.'),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                      color: cs.surfaceContainer, borderRadius: BorderRadius.circular(18)),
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
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: SizedBox(
              width: double.infinity,
              child: PressableScale(
                child: GoogleButton(
                  label: 'Daftar dengan Google',
                  busy: busy,
                  onPressed: () =>
                      authenticate(context, context.read<AuthProvider>().registerWithGoogle),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
