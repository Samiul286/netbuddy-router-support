import 'package:flutter/material.dart';

class AppTheme {
  static const Color background = Color(0xFF101114);
  static const Color sheetBackground = Color(0xFF16171B);
  static const Color cardBackground = Color(0xFF1C1D21);
  static const Color elevatedCard = Color(0xFF22242A);
  static const Color borderColor = Color(0xFF2C2E35);
  static const Color secondaryButtonBg = Color(0xFF23252A);
  static const Color primaryBlue = Color(0xFF2878E5);
  static const Color successGreen = Color(0xFF22C55E);
  static const Color errorRed = Color(0xFFEF4444);
  static const Color primaryText = Color(0xFFFFFFFF);
  static const Color secondaryText = Color(0xFF9CA3AF);
  static const Color mutedText = Color(0xFF6B7280);

  static ThemeData darkTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.dark(
        primary: primaryBlue,
        onPrimary: primaryText,
        surface: cardBackground,
        onSurface: primaryText,
        error: errorRed,
        onError: primaryText,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: primaryText,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: cardBackground,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
    );
  }
}
