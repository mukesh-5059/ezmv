import 'package:flutter/material.dart';

class MobileBreakpoints {
  static bool isTablet(BuildContext context) => MediaQuery.sizeOf(context).width >= 600;
  static bool isExpandedTablet(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

  static int gridColumns(double width) {
    if (width < 520) return 2;
    if (width < 760) return 3;
    if (width < 1060) return 4;
    return 5;
  }
}

class MobileTheme {
  static const Color background = Color(0xFF07080B);
  static const Color rail = Color(0xFF0E1015);
  static const Color surface = Color(0xFF131418);
  static const Color surfaceElevated = Color(0xFF1C1D24);
  static const Color surfaceElevatedHover = Color(0xFF252730);
  static const Color borderSubtle = Color(0xFF1C1D24);
  static const Color borderStrong = Color(0xFF30323E);
  static const Color accent = Color(0xFFE50914);
  static const Color accentBright = Color(0xFFFF3B30);
  static const Color textPrimary = Colors.white;
  static const Color textBody = Color(0xFFE0E0E6);
  static const Color textSecondary = Color(0xFF9E9EA7);
  static const Color textMuted = Color(0xFF6E717E);

  static const String fontFamily = 'Iosevka';

  static ThemeData get darkTheme {
    return ThemeData(
      brightness: Brightness.dark,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: background,
      splashFactory: InkRipple.splashFactory,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        surface: surface,
        error: accent,
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: textPrimary, letterSpacing: -0.5),
        headlineLarge: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: textPrimary, letterSpacing: -0.3),
        headlineMedium: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: textPrimary),
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: textPrimary),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: textPrimary),
        bodyLarge: TextStyle(fontSize: 15, color: textBody, height: 1.45),
        bodyMedium: TextStyle(fontSize: 13, color: textSecondary, height: 1.35),
        bodySmall: TextStyle(fontSize: 11, color: textMuted),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: Colors.white),
        titleTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 20, fontWeight: FontWeight.bold, color: textPrimary),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: rail,
        selectedItemColor: accent,
        unselectedItemColor: textMuted,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: borderSubtle),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: surfaceElevated,
        contentTextStyle: TextStyle(fontFamily: fontFamily, color: textPrimary, fontSize: 13, fontWeight: FontWeight.w500),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(10)),
          side: BorderSide(color: borderStrong),
        ),
      ),
      useMaterial3: true,
    );
  }
}
