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
import '../../core/language.dart';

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
        title: Text(tr('Keluar dari akun?', 'Sign out?')),
        content: Text(tr('Data tetap tersimpan. Masuk lagi untuk melihatnya.', 'Your data stays saved. Sign in again to see it.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Batal', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Keluar', 'Sign out'))),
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
      appBar: AppBar(title: Text(tr('Pengaturan', 'Settings'))),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Entrance(
            child: _Panel(children: [
              Semantics(header: true, child: Text(tr('Akun', 'Account'), style: theme.textTheme.titleLarge)),
              const SizedBox(height: 16),
              Row(children: [
                const TallyLogo(size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Masuk sebagai', 'Signed in as'),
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
                child: Text(tr('Keluar', 'Sign out')),
              ),
              const SizedBox(height: 4),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: () => _openDeleteAccount(context, email),
                child: Text(tr('Hapus akun', 'Delete account')),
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
              Semantics(header: true, child: Text(tr('Anggaran', 'Budget'), style: theme.textTheme.titleLarge)),
              const SizedBox(height: 8),
              Text(tr('Batas belanja bulanan per kategori.', 'Monthly spending limit per category.')),
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => openBudgets(context, context.read<LedgerController>()),
                child: Text(tr('Atur anggaran', 'Set budget')),
              ),
            ]),
          ),
          if (context.select<LedgerController, bool>((l) => l.billsAvailable)) ...[
            const SizedBox(height: 16),
            Entrance(
              delay: 170,
              child: _Panel(children: [
                Semantics(
                    header: true, child: Text(tr('Tagihan rutin', 'Recurring bills'), style: theme.textTheme.titleLarge)),
                const SizedBox(height: 8),
                Text(tr('Diingatkan sebelum jatuh tempo, tiap bulan.', 'Reminders before the due date, every month.')),
                const SizedBox(height: 12),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => openBills(context, context.read<LedgerController>(),
                      background: background),
                  child: Text(tr('Kelola tagihan rutin', 'Manage recurring bills')),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          Entrance(
            delay: 180,
            child: _Panel(children: [
              Semantics(header: true, child: Text(tr('Kategori', 'Categories'), style: theme.textTheme.titleLarge)),
              const SizedBox(height: 8),
              Text(
                  tr('Buat dan ubah kategori, atau pilah nama yang masih di Lainnya, sekali per nama.', 'Create and edit categories, or sort the names still in Other, once per name.')),
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => openCategories(context, context.read<LedgerController>()),
                child: Text(tr('Kelola kategori', 'Manage categories')),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => openCategoryCleanup(context, context.read<LedgerController>()),
                child: Text(tr('Rapikan kategori', 'Tidy categories')),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          Entrance(
            delay: 200,
            child: _Panel(children: [
              Semantics(header: true, child: Text(tr('Data', 'Data'), style: theme.textTheme.titleLarge)),
              const SizedBox(height: 8),
              Text(
                  tr('Simpan salinan transaksimu sebagai berkas CSV, atau masukkan lagi dari salinan itu.', 'Save a copy of your transactions as a CSV file, or bring it back from that copy.')),
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => _export(context, context.read<LedgerController>().repository),
                child: Text(tr('Ekspor ke CSV', 'Export to CSV')),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => _import(context),
                child: Text(tr('Impor dari CSV', 'Import from CSV')),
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
