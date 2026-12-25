import 'package:flutter/material.dart';

import '../../core/widgets/home_palette.dart';

final _lightTheme = _buildAdminTheme(false);
final _darkTheme = _buildAdminTheme(true);

ThemeData adminTheme(bool dark) => dark ? _darkTheme : _lightTheme;

ThemeData _buildAdminTheme(bool dark) {
  final colors =
      ColorScheme.fromSeed(
        seedColor: HomePalette.accent,
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: dark ? HomePalette.accent : const Color(0xFF0F766E),
        onPrimary: dark ? const Color(0xFF04201C) : Colors.white,
        primaryContainer: dark
            ? const Color(0xFF143134)
            : const Color(0xFFD8F5F0),
        onPrimaryContainer: dark ? HomePalette.accent : const Color(0xFF115E59),
        surface: dark ? HomePalette.surface : Colors.white,
        surfaceContainerLow: dark
            ? HomePalette.sidebar
            : const Color(0xFFF8FAFC),
        surfaceContainerHighest: dark
            ? const Color(0xFF1C2834)
            : const Color(0xFFEAF0F6),
        onSurface: dark ? const Color(0xFFF1F5F9) : const Color(0xFF12202F),
        onSurfaceVariant: dark ? HomePalette.muted : const Color(0xFF4C6074),
        outline: dark ? const Color(0xFF657589) : const Color(0xFF64748B),
        outlineVariant: dark ? HomePalette.border : const Color(0xFFDCE5EC),
        error: dark ? const Color(0xFFFF9C9C) : const Color(0xFFB42318),
      );
  final theme = ThemeData(
    colorScheme: colors,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: dark
        ? HomePalette.background
        : HomePalette.lightBackground,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        side: BorderSide(color: colors.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    dividerColor: colors.outlineVariant,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: colors.onSurface,
        fontFamily: 'Inter',
        fontSize: 17,
        fontWeight: FontWeight.w700,
      ),
      shape: Border(bottom: BorderSide(color: colors.outlineVariant)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: colors.surfaceContainerLow,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      helperMaxLines: 2,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colors.surface,
      selectedColor: colors.primaryContainer,
      secondarySelectedColor: colors.primaryContainer,
      side: BorderSide(color: colors.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      secondaryLabelStyle: TextStyle(color: colors.onPrimaryContainer),
      checkmarkColor: colors.onPrimaryContainer,
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      headlineMedium: theme.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -.65,
      ),
      titleLarge: theme.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 18,
      ),
      titleMedium: theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

Color adminWarningColor(ColorScheme colors) =>
    colors.brightness == Brightness.dark
    ? const Color(0xFFFBBF24)
    : const Color(0xFF92400E);

Color adminSuccessColor(ColorScheme colors) =>
    colors.brightness == Brightness.dark
    ? const Color(0xFF5EE4BA)
    : const Color(0xFF087759);
