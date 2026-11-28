import 'package:flutter/material.dart';

class AppTheme {
  static const Color background = Color(0xFF060A13);
  static const Color surface = Color(0xFF0F172A);
  static const Color surfaceElevated = Color(0xFF17223B);
  static const Color surfaceGlass = Color(0xCC111C33);
  static const Color primary = Color(0xFF10B981); // Pitch Emerald
  static const Color accent = Color(0xFF38BDF8); // Electric Sky
  static const Color vipGold = Color(0xFFF59E0B);
  static const Color seatBlue = Color(0xFF2563EB);
  static const Color seatBlueRim = Color(0xFF60A5FA);
  static const Color danger = Color(0xFFEF4444);
  static const Color occupied = Color(0xFF334155);
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.dark(
        primary: primary,
        secondary: accent,
        surface: surface,
        error: danger,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceElevated,
        contentTextStyle: const TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
      ),
    );
  }
}
