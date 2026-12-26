import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../background/background_controller.dart';
import '../../data/ledger_controller.dart';
import '../../sync/sync_controller.dart';
import 'guide_screen.dart';
import '../../core/language.dart';

const guideRouteName = 'panduan';

/// Ditandai begitu panduan dilewati atau diselesaikan.
String guideDoneKey(String accountId) => 'guide_done_$accountId';

/// true juga bila catatannya tidak terbaca: lebih baik tidak membuka sendiri.
Future<bool> guideDone(String accountId) async {
  try {
    return (await SharedPreferences.getInstance()).getBool(guideDoneKey(accountId)) ?? false;
  } catch (e) {
    debugPrint('catatan panduan: ${e.runtimeType}');
    return true;
  }
}

Future<void> markGuideDone(String accountId) async {
  try {
    await (await SharedPreferences.getInstance()).setBool(guideDoneKey(accountId), true);
  } catch (e) {
    debugPrint('catatan panduan: ${e.runtimeType}');
  }
}

void openGuide(BuildContext context) {
  // Rute baru ada di luar provider milik akun.
  final sync = context.read<SyncController>();
  final background = context.read<BackgroundController?>();
  final ledger = context.read<LedgerController?>();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: guideRouteName),
      builder: (_) => MultiProvider(
        providers: [
          ChangeNotifierProvider<SyncController>.value(value: sync),
          ChangeNotifierProvider<BackgroundController?>.value(value: background),
          ChangeNotifierProvider<LedgerController?>.value(value: ledger),
        ],
        child: const GuideScreen(),
      ),
    ),
  );
}

/// Tombol di keadaan kosong, hanya selagi Gmail belum pernah tersambung.
class GuideButton extends StatelessWidget {
  const GuideButton({super.key});

  @override
  Widget build(BuildContext context) {
    final never = context.select<SyncController?, bool>((s) => s?.neverSynced ?? false);
    if (!never) return const SizedBox.shrink();
    return FilledButton.tonal(
      style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
      onPressed: () => openGuide(context),
      child: Text(tr('Panduan memulai', 'Getting started'), textAlign: TextAlign.center),
    );
  }
}
