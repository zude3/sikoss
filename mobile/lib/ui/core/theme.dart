import 'package:flutter/material.dart';

const ink = Color(0xFF162F3E);
const muted = Color(0xFF4A6778);
const primary = Color(0xFF22677C);
const background = Color(0xFFF3F8F9);
const border = Color(0xFFD3E4EB);
const tint = Color(0xFFE2F1F4);
const green = Color(0xFF235747);
const red = Color(0xFF9E3329);
const amber = Color(0xFF83510A);
const gradient = LinearGradient(colors: [Color(0xFF347BAC), Color(0xFF2D796C)]);

ThemeData sikosTheme() {
  final colors = ColorScheme.fromSeed(seedColor: primary).copyWith(
    primary: primary,
    onPrimary: Colors.white,
    surface: background,
    onSurface: ink,
    error: red,
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: border),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: background,
    appBarTheme: const AppBarTheme(
      backgroundColor: background,
      foregroundColor: ink,
      elevation: 0,
      titleTextStyle: TextStyle(
        color: ink,
        fontWeight: FontWeight.w700,
        fontSize: 17,
      ),
      toolbarHeight: 52,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      enabledBorder: inputBorder,
      border: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: background,
      indicatorColor: tint,
      height: 68,
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: primary,
        backgroundColor: Colors.white,
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    dividerColor: border,
  );
}
