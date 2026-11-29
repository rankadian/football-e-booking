import 'package:flutter/material.dart';

/// Resolved light or dark UI color tokens ensuring crisp contrast across
/// both Siang (Daylight Light Mode) and Malam (Night Dark Mode).
class AppPalette {
  final bool isDark;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceMuted;
  final Color surfaceOverlay;
  final Color border;
  final Color borderSubtle;
  final Color divider;
  final Color dragHandle;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color primary;
  final Color primaryFill;
  final Color onPrimaryFill;
  final Color accent;
  final Color accentFill;
  final Color onAccentFill;
  final Color vipGold;
  final Color danger;
  final Color occupied;
  final Color accessibleBg;
  final Color accessibleFg;
  final Color accessibleBorder;
  final Color contrastButtonBg;
  final Color contrastButtonFg;

  const AppPalette({
    required this.isDark,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceMuted,
    required this.surfaceOverlay,
    required this.border,
    required this.borderSubtle,
    required this.divider,
    required this.dragHandle,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.primaryFill,
    required this.onPrimaryFill,
    required this.accent,
    required this.accentFill,
    required this.onAccentFill,
    required this.vipGold,
    required this.danger,
    required this.occupied,
    required this.accessibleBg,
    required this.accessibleFg,
    required this.accessibleBorder,
    required this.contrastButtonBg,
    required this.contrastButtonFg,
  });

  bool get isLight => !isDark;

  static const AppPalette dark = AppPalette(
    isDark: true,
    background: AppTheme.background,
    surface: AppTheme.surface,
    surfaceElevated: AppTheme.surfaceElevated,
    surfaceMuted: Color(0xFF0A101E),
    surfaceOverlay: Color(0xB8000000),
    border: Color(0x22FFFFFF),
    borderSubtle: Color(0x14FFFFFF),
    divider: Color(0x1FFFFFFF),
    dragHandle: Color(0x3DFFFFFF),
    textPrimary: AppTheme.textPrimary,
    textSecondary: AppTheme.textSecondary,
    textMuted: Color(0x66FFFFFF),
    primary: AppTheme.primary,
    primaryFill: AppTheme.primary,
    onPrimaryFill: Colors.black,
    accent: AppTheme.accent,
    accentFill: AppTheme.accent,
    onAccentFill: Colors.black,
    vipGold: AppTheme.vipGold,
    danger: AppTheme.danger,
    occupied: AppTheme.occupied,
    accessibleBg: Color(0xFF083344),
    accessibleFg: Color(0xFFA5F3FC),
    accessibleBorder: Color(0xFF67E8F9),
    contrastButtonBg: Color(0xF0FFFFFF),
    contrastButtonFg: Color(0xFF0F172A),
  );

  static const AppPalette light = AppPalette(
    isDark: false,
    background: Color(0xFFF1F5F9),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFF8FAFC),
    surfaceMuted: Color(0xFFE2E8F0),
    surfaceOverlay: Color(0xEBFFFFFF),
    border: Color(0xFFCBD5E1),
    borderSubtle: Color(0xFFE2E8F0),
    divider: Color(0xFFE2E8F0),
    dragHandle: Color(0xFFCBD5E1),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF64748B),
    primary: Color(0xFF047857),
    primaryFill: Color(0xFF059669),
    onPrimaryFill: Colors.white,
    accent: Color(0xFF0369A1),
    accentFill: Color(0xFF0284C7),
    onAccentFill: Colors.white,
    vipGold: Color(0xFFB45309),
    danger: Color(0xFFDC2626),
    occupied: Color(0xFFCBD5E1),
    accessibleBg: Color(0xFFECFEFF),
    accessibleFg: Color(0xFF0E7490),
    accessibleBorder: Color(0xFF0891B2),
    contrastButtonBg: Color(0xFF0F172A),
    contrastButtonFg: Colors.white,
  );

  /// Deepens bright stand/venue accent colors in light mode so text and icons stay readable.
  Color readableCategory(Color base) {
    if (isDark) return base;
    return Color.lerp(base, const Color(0xFF0F172A), 0.36)!;
  }

  /// Provides rich non-glaring button fills for category colors in light mode.
  Color buttonFillForCategory(Color base) {
    if (isDark) return base;
    return Color.lerp(base, const Color(0xFF0F172A), 0.34)!;
  }

  /// Returns black or white foreground text matching [background] brightness.
  Color onColor(Color bg) {
    return ThemeData.estimateBrightnessForColor(bg) == Brightness.light
        ? const Color(0xFF0F172A)
        : Colors.white;
  }
}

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

  /// Active theme palette resolved from the nearest [Theme].
  static AppPalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
  }

  static ThemeData get lightTheme {
    const p = AppPalette.light;
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: p.background,
      colorScheme: ColorScheme.light(
        primary: p.primaryFill,
        secondary: p.accent,
        surface: p.surface,
        error: p.danger,
        onSurface: p.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        foregroundColor: p.textPrimary,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: p.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        titleTextStyle: TextStyle(
          color: p.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
        contentTextStyle: TextStyle(color: p.textSecondary, fontSize: 12.5),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF0F172A),
        contentTextStyle: const TextStyle(
          color: Color(0xFFF8FAFC),
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: p.border),
        ),
      ),
    );
  }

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
      dialogTheme: const DialogThemeData(
        backgroundColor: surface,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
        contentTextStyle: TextStyle(color: textSecondary, fontSize: 12.5),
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
