import 'package:flutter/material.dart';
import 'digimapper_colors.dart';

class AppTheme {
  // Brand Colors (Mapped to DigiMapper Palette)
  static const Color primaryGreen = DigiMapperColors.green;
  static const Color lightGreen = DigiMapperColors.lime;
  static const Color darkGreen = DigiMapperColors.darkGreen;
  static const Color accentColor = DigiMapperColors.lime;
  
  // Neutral Colors
  static const Color darkGrey = DigiMapperColors.bgDark;
  static const Color surfaceGrey = DigiMapperColors.surfaceDark;
  static const Color backgroundGrey = DigiMapperColors.bgDark;
  static const Color textWhite = DigiMapperColors.textPrimary;
  static const Color textGrey = DigiMapperColors.textSecondary;

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      primaryColor: primaryGreen,
      scaffoldBackgroundColor: backgroundGrey,
      colorScheme: const ColorScheme.dark(
        primary: primaryGreen,
        secondary: accentColor,
        surface: surfaceGrey,
        onPrimary: Colors.white,
        onSecondary: Colors.black,
        onSurface: textWhite,
        error: DigiMapperColors.error,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surfaceGrey,
        foregroundColor: textWhite,
        elevation: 0,
        centerTitle: true,
      ),
      cardTheme: CardThemeData(
        color: surfaceGrey,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          color: textWhite,
          fontSize: 32,
          fontWeight: FontWeight.bold,
          letterSpacing: -0.5,
        ),
        headlineMedium: TextStyle(
          color: textWhite,
          fontSize: 24,
          fontWeight: FontWeight.w600,
        ),
        titleLarge: TextStyle(
          color: textWhite,
          fontSize: 20,
          fontWeight: FontWeight.w500,
        ),
        bodyLarge: TextStyle(
          color: textWhite,
          fontSize: 16,
        ),
        bodyMedium: TextStyle(
          color: textGrey,
          fontSize: 14,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primaryGreen,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: Colors.white,
        elevation: 0,
        indicatorColor: const Color(0xFFECFDF5),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(
              color: Color(0xFF10B981),
              size: 20,
            );
          }
          return const IconThemeData(
            color: Color(0xFF64748B),
            size: 19,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            );
          }
          return const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            color: Color(0xFF64748B),
          );
        }),
      ),
    );
  }
}
