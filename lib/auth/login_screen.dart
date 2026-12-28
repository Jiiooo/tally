import '../sync/errors.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/bank_style.dart';
import '../core/formatters.dart';
import '../core/language_controller.dart';
import '../core/motion.dart';
import '../core/splash/splash_target.dart';
import '../core/tally_logo.dart';
import '../parsers/bank_parser.dart';
import 'auth_provider.dart';
import 'language_switch.dart';
import 'register_screen.dart';
import 'registration.dart';
import '../core/language.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final auth = context.watch<AuthProvider>();
    final language = context.watch<LanguageController?>();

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
                    // Huruf besar di layar sempit: pilihan bahasa turun ke
                    // baris sendiri.
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          const SplashTarget(child: DrawnTallyLogo(size: 52)),
                          const SizedBox(width: 12),
                          Text('Tally', style: tt.headlineMedium),
                        ]),
                        if (language != null) LanguageSwitch(controller: language),
                      ],
                    ),
                    const SizedBox(height: 32),
                    if (auth.notice != null) ...[
                      Semantics(
                        liveRegion: true,
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainer,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(relocalize(auth.notice!), style: tt.titleMedium),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                    Entrance(
                      child: Text(
                        tr('Pengeluaran tercatat otomatis dari email m\u2060-\u2060banking.', 'Your spending, recorded automatically from m\u2060-\u2060banking emails.'),
                        style: tt.displayMedium?.copyWith(fontSize: 36, height: 1.12),
                      ),
                    ),
                    const SizedBox(height: 32),
                    Text(
                      tr('Mendukung Livin\' Mandiri, wondr BNI, BRImo, myBCA, blu, Jago, dan SeaBank.', "Works with Livin' Mandiri, wondr BNI, BRImo, myBCA, blu, Jago, and SeaBank."),
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(height: 24),
                    const Entrance(delay: 150, child: _SampleCards()),
                    const Spacer(),
                    const SizedBox(height: 24),
                    PressableScale(
                      child: GoogleButton(
                        label: tr('Masuk dengan Google', 'Sign in with Google'),
                        busy: auth.isLoading,
                        onPressed: () => authenticate(
                          context,
                          context.read<AuthProvider>().signInWithGoogle,
                          onUnknownAccount: () => _openRegister(context, unknownAccount: true),
                        ),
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
                      child: Text(tr('Daftar dengan Google', 'Sign up with Google')),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      tr('Email dibaca di perangkatmu. Isi email tidak disimpan di server.', 'Emails are read on your phone. Their content is never stored on a server.'),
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

  void _openRegister(BuildContext context, {bool unknownAccount = false}) {
    final auth = context.read<AuthProvider>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider.value(
          value: auth,
          child: RegisterScreen(unknownAccount: unknownAccount),
        ),
      ),
    );
  }
}

/// Jalankan Masuk/Daftar. Berhasil: tutup layar di atas gerbang. Masuk dengan
/// akun yang belum dikenal: [onUnknownAccount]. Sudah terdaftar: kembali ke
/// layar awal dengan pesannya.
Future<void> authenticate(
  BuildContext context,
  Future<String?> Function() action, {
  VoidCallback? onUnknownAccount,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  messenger.hideCurrentSnackBar();
  final message = await action();
  if (message == 'SILENT_CANCEL') return;
  if (message == notRegisteredMessage && onUnknownAccount != null) {
    if (context.mounted) onUnknownAccount();
    return;
  }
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
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: tr('Memproses', 'Working'),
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

/// Contoh fiktif hasil catatan otomatis: tiga kartu bank yang membuka seperti
/// kipas sekali saat layar muncul. Tidak bisa diketuk.
class _SampleCards extends StatelessWidget {
  const _SampleCards();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final scale = MediaQuery.textScalerOf(context);
    final height = 48 + scale.scale(84);
    Widget card(Bank bank, Widget child) {
      final c = bankCardColors(bank, theme.brightness);
      return Container(
        height: height,
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: c.fill,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, -2))
          ],
        ),
        child: child,
      );
    }

    final ink = bankCardColors(Bank.mandiri, theme.brightness).ink;
    final small = theme.textTheme.labelMedium?.copyWith(color: ink);
    return MergeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: CoverScope.of(context) ? 0 : 1),
        duration: const Duration(milliseconds: 1100),
        curve: const Interval(0.25, 1, curve: Curves.easeOutBack),
        builder: (context, t, _) => SizedBox(
          height: height + 52,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: 24,
              right: 24,
              top: 40 - 40 * t,
              child: ExcludeSemantics(child: card(Bank.blu, const SizedBox())),
            ),
            Positioned(
              left: 12,
              right: 12,
              top: 40 - 20 * t,
              child: ExcludeSemantics(child: card(Bank.bni, const SizedBox())),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 40,
              child: card(
                Bank.mandiri,
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(tr('Contoh', 'Sample'), style: small),
                    Expanded(
                        child: Text(' · QRIS · Mandiri · 19:07',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: small)),
                  ]),
                  const Spacer(),
                  Text(Fmt.rupiah(37000),
                      maxLines: 1,
                      softWrap: false,
                      style: theme.textTheme.headlineMedium?.copyWith(color: ink)),
                  Text('Warung Bu Tini',
                      maxLines: 1,
                      style: theme.textTheme.titleMedium?.copyWith(color: ink)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
