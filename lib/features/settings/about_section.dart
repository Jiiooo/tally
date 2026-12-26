import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/update/update_controller.dart';
import '../../core/update/update_info.dart';
import '../dashboard/update_card.dart';
import '../../core/language.dart';

/// Versi terpasang, periksa versi baru, dan kebijakan privasi.
class AboutSection extends StatefulWidget {
  const AboutSection({super.key});

  @override
  State<AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends State<AboutSection> {
  bool _checking = false;
  UpdateAnswer? _answer;

  Future<void> _check(UpdateController c) async {
    setState(() {
      _checking = true;
      _answer = null;
    });
    final answer = await c.checkNow();
    if (mounted) {
      setState(() {
        _checking = false;
        _answer = answer;
      });
    }
  }

  Future<void> _privacy(UpdateController c) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await c.open(privacyUrl)) return;
    messenger.showSnackBar(SnackBar(content: Text(tr('Halamannya tidak bisa dibuka.', "Couldn't open the page."))));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<UpdateController>();
    final theme = Theme.of(context);
    final newer = c.newer;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(header: true, child: Text(tr('Tentang Tally', 'About Tally'), style: theme.textTheme.titleLarge)),
      if (c.installed != null) ...[
        const SizedBox(height: 8),
        Text(tr('Versi ${c.installed!.name}', 'Version ${c.installed!.name}')),
      ],
      const SizedBox(height: 12),
      OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: _checking ? null : () => _check(c),
        child: Text(_checking ? tr('Memeriksa…', 'Checking…') : tr('Periksa versi baru', 'Check for updates'),
            textAlign: TextAlign.center),
      ),
      if (_answer != null) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: switch (_answer!) {
            UpdateAnswer.available when newer != null => UpdateBody(controller: c, info: newer),
            UpdateAnswer.failed => Text(tr('Belum bisa memeriksa. Periksa internetmu.', "Couldn't check. Check your internet.")),
            _ => Text(tr('Sudah versi terbaru', "You're on the latest version")),
          },
        ),
      ],
      const SizedBox(height: 4),
      TextButton(
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => _privacy(c),
        child: Text(tr('Kebijakan privasi', 'Privacy policy'), textAlign: TextAlign.center),
      ),
    ]);
  }
}
