import 'package:flutter/material.dart';

import '../../core/empty_state.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: const EmptyState(
        icon: Icons.settings_outlined,
        title: 'Pengaturan',
        message: 'Akan diisi pada milestone berikutnya.',
      ),
    );
  }
}
