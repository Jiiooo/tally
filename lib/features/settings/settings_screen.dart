import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/empty_state.dart';
import 'gmail_debug_section.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: kDebugMode
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: const [GmailDebugSection()],
            )
          : const EmptyState(
              icon: Icons.settings_outlined,
              title: 'Pengaturan',
              message: 'Akan diisi pada milestone berikutnya.',
            ),
    );
  }
}
