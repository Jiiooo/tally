import 'package:flutter/material.dart';

import 'tally_logo.dart';

/// Tema "Midnight Cards" — lihat DESIGN.md.
class AppTheme {
  static const _dark = ColorScheme(
    brightness: Brightness.dark,
    primary: tallyLime,
    onPrimary: tallyInk,
    primaryContainer: tallyLime,
    onPrimaryContainer: tallyInk,
    secondary: Color(0xFFFF9466),
    onSecondary: Color(0xFF2A0E02),
    secondaryContainer: Color(0xFF3A2318),
    onSecondaryContainer: Color(0xFFFFD9C8),
    error: Color(0xFFFF8A80),
    onError: Color(0xFF3B0705),
    surface: Color(0xFF101114),
    onSurface: Color(0xFFF2F2F2),
    onSurfaceVariant: Color(0xFF9BA0AA),
    outline: Color(0xFF6B7079),
    outlineVariant: Color(0xFF2C2F36),
    surfaceContainerLow: Color(0xFF1C1E23),
    surfaceContainer: Color(0xFF23262C),
    surfaceContainerHigh: Color(0xFF2A2D34),
    inverseSurface: Color(0xFFF2F2F2),
    onInverseSurface: Color(0xFF15171A),
    inversePrimary: Color(0xFF456000),
  );

  static const _light = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF456000),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: tallyLime,
    onPrimaryContainer: tallyInk,
    secondary: Color(0xFFAD3F14),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFFFDFD0),
    onSecondaryContainer: Color(0xFF3A1406),
    error: Color(0xFFB3261E),
    onError: Color(0xFFFFFFFF),
    surface: Color(0xFFF2F3EF),
    onSurface: Color(0xFF15171A),
    onSurfaceVariant: Color(0xFF545A63),
    outline: Color(0xFF757B84),
    outlineVariant: Color(0xFFDDE0D8),
    surfaceContainerLow: Color(0xFFFFFFFF),
    surfaceContainer: Color(0xFFE8EBE3),
    surfaceContainerHigh: Color(0xFFDFE3D9),
    inverseSurface: Color(0xFF1C1E23),
    onInverseSurface: Color(0xFFF2F2F2),
    inversePrimary: tallyLime,
  );

  static ThemeData light() => _build(_light);
  static ThemeData dark() => _build(_dark);

  static ThemeData _build(ColorScheme cs) {
    final body = ThemeData(brightness: cs.brightness, fontFamily: 'Plus Jakarta Sans')
        .textTheme
        .apply(bodyColor: cs.onSurface, displayColor: cs.onSurface);
    const tabular = [FontFeature.tabularFigures()];
    TextStyle display(double size, double h, FontWeight w, {double ls = 0}) => TextStyle(
          fontFamily: 'Bricolage Grotesque',
          fontSize: size,
          height: h / size,
          fontWeight: w,
          // Font variabel: tanpa ini berat di atas 400 ditebalkan palsu.
          fontVariations: [FontVariation('wght', w.value.toDouble())],
          letterSpacing: ls,
          fontFeatures: tabular,
          color: cs.onSurface,
        );

    final text = body.copyWith(
      displayMedium: display(44, 48, FontWeight.w700, ls: -1),
      headlineMedium: display(32, 38, FontWeight.w700, ls: -0.5),
      titleLarge: display(24, 30, FontWeight.w700, ls: -0.2),
      titleMedium: body.titleMedium
          ?.copyWith(fontSize: 16, height: 22 / 16, fontWeight: FontWeight.w600),
      bodyMedium: body.bodyMedium?.copyWith(fontSize: 14, height: 20 / 14),
      labelMedium: body.labelMedium
          ?.copyWith(fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w500),
    );

    RoundedRectangleBorder round(double r) =>
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Plus Jakarta Sans',
      colorScheme: cs,
      scaffoldBackgroundColor: cs.surface,
      textTheme: text,
      pageTransitionsTheme: const PageTransitionsTheme(
          builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()}),
      dividerTheme: DividerThemeData(color: cs.outlineVariant, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: text.titleLarge,
      ),
      progressIndicatorTheme:
          ProgressIndicatorThemeData(color: cs.primary, linearTrackColor: cs.surfaceContainer),
      chipTheme: ChipThemeData(
        backgroundColor: cs.surfaceContainer,
        selectedColor: cs.primaryContainer,
        side: BorderSide.none,
        shape: round(12),
        labelStyle: text.labelMedium?.copyWith(color: cs.onSurface),
        secondaryLabelStyle: text.labelMedium?.copyWith(color: cs.onPrimaryContainer),
        checkmarkColor: cs.onPrimaryContainer,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: cs.primaryContainer,
          foregroundColor: cs.onPrimaryContainer,
          disabledBackgroundColor: cs.surfaceContainerHigh,
          disabledForegroundColor: cs.onSurfaceVariant,
          minimumSize: const Size.fromHeight(56),
          shape: round(18),
          textStyle: text.titleMedium,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: cs.onSurface,
          minimumSize: const Size.fromHeight(56),
          side: BorderSide(color: cs.outline),
          shape: round(18),
          textStyle: text.titleMedium,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primaryContainer,
        foregroundColor: cs.onPrimaryContainer,
        elevation: 2,
        shape: round(20),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cs.surfaceContainer,
        border:
            OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: cs.primary, width: 2)),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: cs.primary,
        selectionColor: cs.primary.withValues(alpha: 0.3),
        selectionHandleColor: cs.primary,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: round(16)),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cs.surfaceContainerLow,
        indicatorColor: cs.primaryContainer,
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => text.labelMedium?.copyWith(
            color: s.contains(WidgetState.selected) ? cs.onSurface : cs.onSurfaceVariant)),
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
  TextStyle get amountRow => headlineMedium!.copyWith(
      fontSize: 17,
      height: 22 / 17,
      letterSpacing: 0,
      fontVariations: const [FontVariation('wght', 600)],
      fontWeight: FontWeight.w600);
}
