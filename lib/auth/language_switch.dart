import 'package:flutter/material.dart';

import '../core/language.dart';
import '../core/language_controller.dart';

/// Pilihan bahasa kecil di layar Masuk dan Daftar, supaya orang baru bisa
/// membaca semuanya sebelum masuk. Nama bahasa tidak diterjemahkan.
class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key, required this.controller});

  final LanguageController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    Widget option(AppLanguage value, String label) {
      final selected = controller.language == value;
      return Semantics(
        inMutuallyExclusiveGroup: true,
        selected: selected,
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            backgroundColor: selected ? cs.surfaceContainer : null,
            foregroundColor: selected ? cs.onSurface : cs.onSurfaceVariant,
            textStyle: theme.textTheme.labelLarge
                ?.copyWith(fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
          ),
          onPressed: () => controller.setLanguage(value),
          child: Text(label),
        ),
      );
    }

    return Wrap(children: [
      option(AppLanguage.id, 'Indonesia'),
      option(AppLanguage.en, 'English'),
    ]);
  }
}
