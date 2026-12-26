import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'language.dart';

/// Baca pilihan tersimpan dari disk. Untuk isolate latar, yang tidak tahu
/// pilihan diganti di aplikasi.
Future<void> loadSavedLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  appLanguage = parseLanguage(prefs.getString(languageKey));
}

/// Pilihan bahasa, disimpan di perangkat. Default: Indonesia.
class LanguageController extends ChangeNotifier {
  LanguageController._(this._prefs);

  static Future<LanguageController> load() async {
    final prefs = await SharedPreferences.getInstance();
    appLanguage = parseLanguage(prefs.getString(languageKey));
    return LanguageController._(prefs);
  }

  final SharedPreferences _prefs;
  AppLanguage get language => appLanguage;

  Future<void> setLanguage(AppLanguage language) async {
    if (language == appLanguage) return;
    appLanguage = language;
    notifyListeners();
    await _prefs.setString(languageKey, language.name);
  }
}

/// Sesudah bahasa diganti, membangun ulang semua widget di bawahnya, juga yang
/// `const` dan yang tidak mendengarkan apa pun. Tanpa mengganti key, jadi rute,
/// posisi gulir, isian formulir, dan sinkron yang berjalan tetap.
class LanguageRebuild extends StatefulWidget {
  const LanguageRebuild({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  State<LanguageRebuild> createState() => _LanguageRebuildState();
}

class _LanguageRebuildState extends State<LanguageRebuild> {
  LanguageController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = Provider.of<LanguageController?>(context, listen: false);
    if (controller == _controller) return;
    _controller?.removeListener(_rebuild);
    _controller = controller?..addListener(_rebuild);
  }

  @override
  void dispose() {
    _controller?.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    void visit(Element element) {
      element.markNeedsBuild();
      element.visitChildren(visit);
    }

    visit(context as Element);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
