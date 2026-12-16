import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_provider.dart';
import '../../sync/sync_controller.dart';
import 'alias_section.dart';
import 'sync_section.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.onSignOut});

  /// Default: keluar lewat [AuthProvider].
  final Future<void> Function()? onSignOut;

  Future<void> _confirmSignOut(BuildContext context) async {
    final signOut = onSignOut ?? context.read<AuthProvider>().signOut;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keluar dari akun?'),
        content: const Text('Data tetap tersimpan. Masuk lagi untuk melihatnya.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Keluar')),
        ],
      ),
    );
    if (yes == true) await signOut();
  }

  @override
  Widget build(BuildContext context) {
    final email = context.watch<SyncController>().userEmail;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Akun', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text('Masuk sebagai', style: theme.textTheme.labelMedium),
          Text(email),
          const SizedBox(height: 12),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () => _confirmSignOut(context),
            child: const Text('Keluar'),
          ),
          const Divider(height: 48),
          const SyncSection(),
          const Divider(height: 48),
          const AliasSection(),
        ],
      ),
    );
  }
}
