import 'package:flutter/material.dart';

import '../../core/theme_controller.dart';

/// Pilihan Gelap / Terang / Ikuti sistem.
class ThemeSection extends StatelessWidget {
  const ThemeSection({super.key, required this.controller});

  final ThemeController controller;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
              header: true, child: Text('Tema', style: Theme.of(context).textTheme.titleLarge)),
          const SizedBox(height: 8),
          RadioGroup<ThemeMode>(
            groupValue: controller.mode,
            onChanged: (m) => controller.setMode(m!),
            child: const Material(
              type: MaterialType.transparency,
              child: Column(children: [
                RadioListTile(
                    contentPadding: EdgeInsets.zero, value: ThemeMode.dark, title: Text('Gelap')),
                RadioListTile(
                    contentPadding: EdgeInsets.zero, value: ThemeMode.light, title: Text('Terang')),
                RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: ThemeMode.system,
                    title: Text('Ikuti sistem')),
              ]),
            ),
          ),
        ],
      );
}
