import 'package:flutter/material.dart';

/// Warna identitas PKG. Gunakan ColorScheme untuk konten adaptif.
class PkgTheme {
  const PkgTheme._();

  static const seed = Color(0xFF006C58);
  static const gold = Color(0xFFFFD479);

  static ThemeData light() => _base(Brightness.light);
  static ThemeData dark() => _base(Brightness.dark);

  static ThemeData _base(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      primary: dark ? const Color(0xFF79DFBF) : seed,
      onPrimary: dark ? const Color(0xFF00382C) : Colors.white,
      secondary: dark ? const Color(0xFF75D6D5) : const Color(0xFF00696C),
      onSecondary: dark ? const Color(0xFF003738) : Colors.white,
      tertiary: dark ? gold : const Color(0xFF805500),
      onTertiary: dark ? const Color(0xFF402C00) : Colors.white,
      tertiaryContainer: dark ? const Color(0xFF584000) : const Color(0xFFFFE6AE),
      onTertiaryContainer: dark ? gold : const Color(0xFF493100),
      surface: dark ? const Color(0xFF101C1A) : Colors.white,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: colors);
    final text = base.textTheme;
    final typography = text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      titleLarge: text.titleLarge?.copyWith(fontSize: 20, height: 1.25, fontWeight: FontWeight.w700, letterSpacing: -0.3),
      bodyMedium: text.bodyMedium?.copyWith(height: 1.4, letterSpacing: .1),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    );
    final field = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: colors.outline),
    );
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    return base.copyWith(
      scaffoldBackgroundColor: dark ? const Color(0xFF091412) : const Color(0xFFF4F8F6),
      textTheme: typography,
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        dragHandleColor: colors.outline,
      ),
      dialogTheme: DialogThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: colors.surfaceContainerLow,
        border: field,
        enabledBorder: field,
        focusedBorder: field.copyWith(borderSide: BorderSide(color: colors.primary, width: 2)),
        errorMaxLines: 4,
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.outlineVariant),
        ),
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: colors.primary,
        toolbarHeight: 56,
        titleTextStyle: typography.titleLarge,
        centerTitle: false,
        scrolledUnderElevation: 2,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        indicatorColor: colors.primaryContainer,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final active = states.contains(WidgetState.selected);
          return text.labelMedium?.copyWith(
            color: active ? colors.primary : colors.onSurfaceVariant,
            fontWeight: active ? FontWeight.w800 : FontWeight.w500,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colors.surface,
        indicatorColor: colors.primaryContainer,
        selectedLabelTextStyle: typography.labelLarge?.copyWith(color: colors.primary),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        elevation: 3,
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48), shape: buttonShape,
      )),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48), shape: buttonShape,
      )),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.inverseSurface,
        actionTextColor: colors.inversePrimary,
      ),
    );
  }
}
