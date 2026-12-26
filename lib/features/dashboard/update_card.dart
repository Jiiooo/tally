import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../background/background_controller.dart';
import '../../core/update/update_controller.dart';
import '../../core/update/update_info.dart';
import 'background_offer.dart';
import 'sync_warning.dart';
import '../../core/language.dart';

/// Paling banyak satu kartu kabar di Ringkasan: peringatan sinkron, lalu versi
/// baru, lalu tawaran sinkron otomatis.
class HomeNotice extends StatelessWidget {
  const HomeNotice({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.watch<BackgroundController?>()?.showWarning ?? false) return const SyncWarning();
    final update = context.watch<UpdateController?>();
    final info = update?.notice;
    if (info == null) return const BackgroundOffer();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
      ),
      child: UpdateBody(controller: update!, info: info, onLater: update.snooze),
    );
  }
}

/// Isi kabar versi baru, sama di Ringkasan dan Pengaturan.
class UpdateBody extends StatelessWidget {
  const UpdateBody({super.key, required this.controller, required this.info, this.onLater});

  final UpdateController controller;
  final UpdateInfo info;

  /// null: tanpa "Nanti saja".
  final VoidCallback? onLater;

  Future<void> _open(BuildContext context, String page) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await controller.open(page)) return;
    messenger.showSnackBar(SnackBar(content: Text(tr('Halamannya tidak bisa dibuka.', "Couldn't open the page."))));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = info.page;
    final primary = page == null
        ? null
        : FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => _open(context, page),
            child: Text(tr('Cara memperbarui', 'How to update'), textAlign: TextAlign.center),
          );
    final later = onLater == null
        ? null
        : TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onLater,
            child: Text(tr('Nanti saja', 'Later')),
          );
    // Huruf besar: dua tombol sebaris membuat labelnya pecah per suku kata.
    final stacked = MediaQuery.textScalerOf(context).scale(12) > 15;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.new_releases_outlined, color: theme.colorScheme.secondary),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(tr('Tally ${info.version} sudah ada', 'Tally ${info.version} is available'), style: theme.textTheme.titleMedium),
              ),
            ),
          ],
        ),
        for (final note in info.localizedNotes) ...[const SizedBox(height: 6), Text(note)],
        if (primary != null || later != null) ...[
          const SizedBox(height: 12),
          if (stacked || primary == null || later == null) ...[
            ?primary,
            ?later,
          ] else
            Row(
              children: [
                Expanded(child: primary),
                const SizedBox(width: 8),
                later,
              ],
            ),
        ],
      ],
    );
  }
}
