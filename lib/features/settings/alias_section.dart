import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/limits.dart';
import '../../sync/sync_controller.dart';

/// Nama lain milik sendiri: transfer ke nama ini tidak dihitung pengeluaran.
class AliasSection extends StatefulWidget {
  const AliasSection({super.key});

  @override
  State<AliasSection> createState() => _AliasSectionState();
}

class _AliasSectionState extends State<AliasSection> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final c = context.read<SyncController>();
    await c.addAlias(_input.text);
    if (mounted && c.aliasError == null) _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SyncController>();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Rekening sendiri', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
            'Transfer atau top-up ke nama profil Google-mu atau nama di bawah tidak dihitung '
            'sebagai pengeluaran.'),
        for (final alias in c.aliases)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(alias),
            trailing: IconButton(
              tooltip: 'Hapus $alias',
              icon: const Icon(Icons.close),
              onPressed: () => c.removeAlias(alias),
            ),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _input,
          maxLength: maxAlias,
          textCapitalization: TextCapitalization.characters,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            labelText: 'Nama penerima',
            suffixIcon: IconButton(
              tooltip: 'Tambah nama',
              icon: const Icon(Icons.add),
              onPressed: _add,
            ),
          ),
        ),
        if (c.aliasError case final error?) ...[
          const SizedBox(height: 8),
          Text(error, style: TextStyle(color: theme.colorScheme.error)),
        ],
      ],
    );
  }
}
