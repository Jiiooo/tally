import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_provider.dart';
import '../../background/background_controller.dart';
import '../../core/language_controller.dart';
import '../../core/motion.dart';
import '../../core/tally_logo.dart';
import '../../core/theme_controller.dart';
import '../../core/update/update_controller.dart';
import '../../data/ledger_controller.dart';
import '../../data/ledger_repository.dart';
import '../../sync/sync_controller.dart';
import '../bills/bills_screen.dart';
import '../budget/budget_screen.dart';
import '../categories/categories_screen.dart';
import '../categories/category_cleanup_screen.dart';
import '../export/export_sheet.dart';
import '../import/import_sheet.dart';
import 'about_section.dart';
import 'background_section.dart';
import 'delete_account_screen.dart';
import 'language_section.dart';
import 'sync_section.dart';
import 'theme_section.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.onSignOut, this.onDeleteAccount, this.saveFile, this.openFile});

  /// Default: keluar lewat [AuthProvider].
  final Future<void> Function()? onSignOut;

  /// Default: hapus lewat [AuthProvider].
  final Future<String?> Function()? onDeleteAccount;

  /// Default: pemilih berkas Android.
  final SaveFile? saveFile;

  /// Default: pemilih berkas Android.
  final OpenFile? openFile;

  void _import(BuildContext context) {
    final ledger = context.read<LedgerController>();
    final sync = context.read<SyncController>();
    openFile == null
        ? openImport(context, ledger: ledger, sync: sync)
        : openImport(context, ledger: ledger, sync: sync, open: openFile!);
  }

  void _export(BuildContext context, LedgerRepository repository) => saveFile == null
      ? openExport(context, repository)
      : openExport(context, repository, save: saveFile!);

  void _openDeleteAccount(BuildContext context, String email) {
    // Dibaca di sini: layar konfirmasi ada di luar provider milik akun.
    final repository = context.read<LedgerController>().repository;
    final delete = onDeleteAccount ?? context.read<AuthProvider>().deleteAccount;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeleteAccountScreen(
          email: email,
          onDelete: delete,
          onExport: (context) => _export(context, repository),
        ),
      ),
    );
  }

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
    final themeController = context.watch<ThemeController?>();
    final background = context.watch<BackgroundController?>();
    final language = context.watch<LanguageController?>();
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Entrance(
            child: _Panel(children: [
              Semantics(header: true, child: Text('Akun', style: theme.textTheme.titleLarge)),
              const SizedBox(height: 16),
              Row(children: [
                const TallyLogo(size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Masuk sebagai',
                        style: theme.textTheme.labelMedium
                            ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    Text(email, style: theme.textTheme.titleMedium),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => _confirmSignOut(context),
                child: const Text('Keluar'),
              ),
              const SizedBox(height: 4),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: () => _openDeleteAccount(context, email),
                child: const Text('Hapus akun'),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          if (language != null) ...[
            Entrance(delay: 40, child: _Panel(children: [LanguageSection(controller: language)])),
            const SizedBox(height: 16),
          ],
          const Entrance(delay: 80, child: _Panel(children: [SyncSection()])),
          const SizedBox(height: 16),
          if (background != null) ...[
            Entrance(
                delay: 120,
                child: _Panel(children: [BackgroundSection(controller: background)])),
            const SizedBox(height: 16),
          ],
          Entrance(
            delay: 160,
            child: _Panel(children: [
              Semantics(header: true, child: Text('Anggaran', style: theme.textTheme.titleLarge)),
              const SizedBox(height: 8),
              const Text('Batas belanja bulanan per kategori.'),
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => openBudgets(context, context.read<LedgerController>()),
                child: const Text('Atur anggaran'),
              ),
            ]),
          ),
          if (context.select<LedgerController, bool>((l) => l.billsAvailable)) ...[
            const SizedBox(height: 16),
            Entrance(
              delay: 170,
              child: _Panel(children: [
                Semantics(
                    header: true, child: Text('Tagihan rutin', style: theme.textTheme.titleLarge)),
                const SizedBox(height: 8),
                const Text('Diingatkan sebelum jatuh tempo, tiap bulan.'),
                const SizedBox(height: 12),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => openBills(context, context.read<LedgerController>(),
                      background: background),
                  child: const Text('Kelola tagihan rutin'),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          Entrance(
            delay: 180,
            child: _Panel(children: [
              Semantics(header: true, child: Text('Kategori', style: theme.textTheme.titleLarge)),
              const SizedBox(height: 8),
              const Text(
                  'Buat dan ubah kategori, atau pilah nama yang masih di Lainnya, sekali per nama.'),
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => openCategories(context, context.read<LedgerController>()),
                child: const Text('Kelola kategori'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => openCategoryCleanup(context, context.read<LedgerController>()),
                child: const Text('Rapikan kategori'),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          Entrance(
            delay: 200,
            child: _Panel(children: [
              Semantics(header: true, child: Text('Data', style: theme.textTheme.titleLarge)),
              const SizedBox(height: 8),
              const Text(
                  'Simpan salinan transaksimu sebagai berkas CSV, atau masukkan lagi dari salinan itu.'),
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => _export(context, context.read<LedgerController>().repository),
                child: const Text('Ekspor ke CSV'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => _import(context),
                child: const Text('Impor dari CSV'),
              ),
            ]),
          ),
          if (themeController != null) ...[
            const SizedBox(height: 16),
            Entrance(
                delay: 240,
                child: _Panel(children: [ThemeSection(controller: themeController)])),
          ],
          if (context.watch<UpdateController?>() != null) ...[
            const SizedBox(height: 16),
            const Entrance(delay: 260, child: _Panel(children: [AboutSection()])),
          ],
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(24)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}
