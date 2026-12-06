import 'package:flutter/material.dart';

ThemeData adminTheme(bool dark) {
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF138573),
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: dark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
        onPrimary: dark ? const Color(0xFF04201C) : Colors.white,
        surface: dark ? const Color(0xFF131A22) : Colors.white,
        onSurface: dark ? const Color(0xFFF1F5F9) : const Color(0xFF172535),
        onSurfaceVariant: dark
            ? const Color(0xFFA3AFBD)
            : const Color(0xFF526278),
        outline: dark ? const Color(0xFF536579) : const Color(0xFF75879D),
        outlineVariant: dark
            ? const Color(0xFF24303D)
            : const Color(0xFFD9E2EC),
        error: dark ? const Color(0xFFF87171) : const Color(0xFFB42318),
      );
  final theme = ThemeData(
    colorScheme: colors,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: dark
        ? const Color(0xFF0B0F14)
        : const Color(0xFFF1F5F9),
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
      fillColor: colors.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      helperMaxLines: 2,
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      headlineMedium: theme.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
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
