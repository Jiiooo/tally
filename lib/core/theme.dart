import 'package:flutter/material.dart';

/// Tema "Buku Kas" — lihat DESIGN.md.
class AppTheme {
  static const _light = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF14574A),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFCFE8DF),
    onPrimaryContainer: Color(0xFF06201A),
    secondary: Color(0xFFB8472A),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFF6DDD3),
    onSecondaryContainer: Color(0xFF3A1308),
    error: Color(0xFFB3261E),
    onError: Color(0xFFFFFFFF),
    surface: Color(0xFFFAF7F2),
    onSurface: Color(0xFF1C1B18),
    onSurfaceVariant: Color(0xFF5E5A52),
    outline: Color(0xFF8A8578),
    outlineVariant: Color(0xFFD9D3C6),
    surfaceContainerLow: Color(0xFFF3EFE7),
    surfaceContainer: Color(0xFFEDE8DE),
  );

  static const _dark = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF8FD0BC),
    onPrimary: Color(0xFF00382E),
    primaryContainer: Color(0xFF1F4A3F),
    onPrimaryContainer: Color(0xFFCFE8DF),
    secondary: Color(0xFFF0A58C),
    onSecondary: Color(0xFF4A1A0B),
    secondaryContainer: Color(0xFF6B2C18),
    onSecondaryContainer: Color(0xFFF6DDD3),
    error: Color(0xFFF2B8B5),
    onError: Color(0xFF601410),
    surface: Color(0xFF16150F),
    onSurface: Color(0xFFECE8DE),
    onSurfaceVariant: Color(0xFFB5B0A3),
    outline: Color(0xFF8A8578),
    outlineVariant: Color(0xFF3A382E),
    surfaceContainerLow: Color(0xFF1E1D16),
    surfaceContainer: Color(0xFF26251D),
  );

  static ThemeData light() => _build(_light);
  static ThemeData dark() => _build(_dark);

  static ThemeData _build(ColorScheme cs) {
    final body = ThemeData(brightness: cs.brightness, fontFamily: 'Plus Jakarta Sans')
        .textTheme
        .apply(bodyColor: cs.onSurface, displayColor: cs.onSurface);
    const tabular = [FontFeature.tabularFigures()];
    TextStyle amount(double size, double h, FontWeight w, {double ls = 0}) =>
        TextStyle(
          fontFamily: 'Bricolage Grotesque',
          fontSize: size,
          height: h / size,
          fontWeight: w,
          letterSpacing: ls,
          fontFeatures: tabular,
          color: cs.onSurface,
        );

    final text = body.copyWith(
      displayMedium: amount(44, 48, FontWeight.w700, ls: -0.5),
      headlineMedium: amount(32, 38, FontWeight.w600),
      titleLarge: body.titleLarge?.copyWith(fontSize: 22, height: 28 / 22, fontWeight: FontWeight.w600),
      titleMedium: body.titleMedium?.copyWith(fontSize: 16, height: 22 / 16, fontWeight: FontWeight.w600),
      bodyMedium: body.bodyMedium?.copyWith(fontSize: 14, height: 20 / 14),
      labelMedium: body.labelMedium?.copyWith(
          fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w500, letterSpacing: 0.2),
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Plus Jakarta Sans',
      colorScheme: cs,
      scaffoldBackgroundColor: cs.surface,
      textTheme: text,
      dividerTheme: DividerThemeData(color: cs.outlineVariant, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: cs.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cs.surfaceContainer,
        selectedColor: cs.primaryContainer,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: text.labelMedium,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: text.titleMedium,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          side: BorderSide(color: cs.outlineVariant),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: text.titleMedium,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cs.surfaceContainer,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cs.surfaceContainerLow,
        indicatorColor: cs.primaryContainer,
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? cs.onPrimaryContainer
                : cs.onSurfaceVariant)),
      ),
    );
  }
}

extension AmountStyle on TextTheme {
  /// Nominal di daftar (DESIGN.md `amountRow`).
  TextStyle get amountRow => headlineMedium!.copyWith(fontSize: 16, height: 22 / 16);
}
