import 'package:flutter/material.dart';

import '../quick_entry/quick_services.dart';
import '../quick_entry/voice_guide.dart';
import '../../core/language.dart';

/// Tulisan di layar Google, menurut bahasa HP.
typedef GoogleLabels = ({
  String warning,
  String advanced,
  String goToApp,
  String readEmail,
  String proceed,
});

GoogleLabels googleLabels(String languageCode) => isIndonesian(languageCode)
    ? (
        warning: 'Google belum memverifikasi aplikasi ini',
        advanced: 'Lanjutan',
        goToApp: 'Buka Tally (tidak aman)',
        readEmail: 'Baca email-mu',
        proceed: 'Lanjutkan',
      )
    : (
        warning: 'Google hasn’t verified this app',
        advanced: 'Advanced',
        goToApp: 'Go to Tally (unsafe)',
        readEmail: 'Read your email',
        proceed: 'Continue',
      );

/// Bingkai gambar bagan: bukan tiruan layar Google, hanya letak yang diketuk.
/// Dilewati TalkBack; kalimat di halaman menyebut hal yang sama.
class _Frame extends StatelessWidget {
  const _Frame({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          border: Border.all(color: cs.outlineVariant),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }
}

/// Contoh fiktif email dari bank.
class BankEmailMockup extends StatelessWidget {
  const BankEmailMockup({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return _Frame(children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.mail_outline_rounded, color: cs.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Bank-mu', 'Your bank'), style: theme.textTheme.titleMedium),
            Text(tr('Pembayaran berhasil · Rp 37.000', 'Payment successful · Rp 37.000'),
                style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          ]),
        ),
      ]),
    ]);
  }
}

class WarningMockup extends StatelessWidget {
  const WarningMockup({super.key, required this.labels});
  final GoogleLabels labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Frame(children: [
      Icon(Icons.warning_amber_rounded, size: 32, color: theme.colorScheme.secondary),
      const SizedBox(height: 8),
      Text(labels.warning, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
      const SizedBox(height: 20),
      _Numbered(number: 1, label: labels.advanced),
      const SizedBox(height: 12),
      _Numbered(number: 2, label: labels.goToApp),
    ]);
  }
}

class PermissionMockup extends StatelessWidget {
  const PermissionMockup({super.key, required this.labels});
  final GoogleLabels labels;

  @override
  Widget build(BuildContext context) => _Frame(children: [
        _Numbered(number: 1, label: labels.readEmail, icon: Icons.check_box_rounded),
        const SizedBox(height: 12),
        _Numbered(number: 2, label: labels.proceed),
      ]);
}

class _Numbered extends StatelessWidget {
  const _Numbered({required this.number, required this.label, this.icon});
  final int number;
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(children: [
      TapTarget(order: number - 1, child: Text('$number')),
      const SizedBox(width: 12),
      if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
      Expanded(child: Text(label, style: theme.textTheme.titleMedium)),
    ]);
  }
}
