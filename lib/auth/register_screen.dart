import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/language_controller.dart';
import '../core/motion.dart';
import '../core/tally_logo.dart';
import 'auth_provider.dart';
import 'language_switch.dart';
import 'login_screen.dart';
import 'registration.dart';
import '../core/language.dart';

/// Daftar: jelaskan dulu apa yang terjadi pada email, baru minta akun Google.
class RegisterScreen extends StatelessWidget {
  const RegisterScreen({super.key, this.unknownAccount = false});

  /// Datang dari "Masuk" dengan akun yang belum terdaftar.
  final bool unknownAccount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final busy = context.watch<AuthProvider>().isLoading;
    final language = context.watch<LanguageController?>();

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
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    const DrawnTallyLogo(size: 56),
                    if (language != null) LanguageSwitch(controller: language),
                  ],
                ),
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text(tr('Daftar di Tally', 'Sign up for Tally'),
                      style: theme.textTheme.headlineMedium?.copyWith(fontSize: 30)),
                ),
                const SizedBox(height: 8),
                if (unknownAccount)
                  Semantics(
                    liveRegion: true,
                    child: Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                          color: cs.surfaceContainer, borderRadius: BorderRadius.circular(16)),
                      child: Text(notRegisteredMessage, style: theme.textTheme.titleMedium),
                    ),
                  ),
                point(Icons.mark_email_read_outlined, tr('Membaca email bank', 'Reads your bank emails'),
                    tr('Tally membaca email notifikasi bank di Gmail-mu. Hanya baca: tidak bisa mengirim atau menghapus email.', "Tally reads bank notification emails in your Gmail. Read only: it can't send or delete email.")),
                point(Icons.phone_android_outlined, tr('Diproses di HP-mu', 'Processed on your phone'),
                    tr('Isi email tidak dikirim ke server. Yang disimpan hanya catatan hasilnya, seperti nominal, penerima, dan waktu.', 'Email content is never sent to a server. Only the results are saved, such as amount, recipient, and time.')),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: SizedBox(
              width: double.infinity,
              child: PressableScale(
                child: GoogleButton(
                  label: tr('Daftar dengan Google', 'Sign up with Google'),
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
