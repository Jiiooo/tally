import 'package:flutter/material.dart';

import 'alias_section.dart';
import 'sync_section.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          SyncSection(),
          SizedBox(height: 24),
          AliasSection(),
        ],
      ),
    );
  }
}
