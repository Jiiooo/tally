import 'package:flutter/material.dart';

import '../../core/language.dart';
import '../../core/language_controller.dart';

/// Pilihan bahasa. Judulnya menyebut kedua bahasa supaya yang salah pilih tetap
/// menemukannya; nama pilihan tidak diterjemahkan.
class LanguageSection extends StatelessWidget {
  const LanguageSection({super.key, required this.controller});

  final LanguageController controller;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
              header: true,
              child: Text(tr('Bahasa (Language)', 'Language (Bahasa)'),
                  style: Theme.of(context).textTheme.titleLarge)),
          const SizedBox(height: 8),
          RadioGroup<AppLanguage>(
            groupValue: controller.language,
            onChanged: (l) => controller.setLanguage(l!),
            child: const Material(
              type: MaterialType.transparency,
              child: Column(children: [
                RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: AppLanguage.id,
                    title: Text('Indonesia')),
                RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: AppLanguage.en,
                    title: Text('English')),
              ]),
            ),
          ),
        ],
      );
}
