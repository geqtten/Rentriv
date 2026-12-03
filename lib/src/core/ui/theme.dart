import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

const ink = Color(0xff202938);
const accent = Color(0xff46567d);
const accentTint = Color(0xffe7ecf5);
const muted = Color(0xff626d80);
const canvas = Color(0xfff4f4f7);
const stroke = Color(0xffe0e4eb);
const round = 18.0;
const success = Color(0xff365e4d);
const successTint = Color(0xffeaf0eb);
const warning = Color(0xff805315);
const warningTint = Color(0xfff8efdf);
const danger = Color(0xff963b32);
const dangerTint = Color(0xfff9ecea);

ThemeData appTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: canvas,
    cupertinoOverrideTheme: const CupertinoThemeData(primaryColor: accent),
    colorScheme: const ColorScheme.light(
      primary: accent,
      secondary: accent,
      secondaryContainer: accentTint,
      onSecondaryContainer: accent,
      primaryContainer: accentTint,
      onPrimaryContainer: ink,
      surface: Colors.white,
      onSurface: ink,
      onPrimary: Colors.white,
      outline: stroke,
      error: danger,
    ),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return base.copyWith(
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: canvas,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
      toolbarHeight: 60,
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 22,
        fontWeight: FontWeight.w700,
      ),
    ),
    textTheme: base.textTheme
        .copyWith(
          headlineLarge: const TextStyle(
            fontSize: 34,
            height: 1.08,
            letterSpacing: -1.2,
            fontWeight: FontWeight.w800,
          ),
          headlineMedium: const TextStyle(
            fontSize: 29,
            height: 1.14,
            letterSpacing: -.55,
            fontWeight: FontWeight.w800,
          ),
          titleLarge: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
          titleMedium: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          bodyMedium: const TextStyle(fontSize: 14, height: 1.35),
        )
        .apply(bodyColor: ink, displayColor: ink),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        shape: shape,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        shape: shape,
        side: const BorderSide(color: stroke),
        backgroundColor: Colors.white,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      hintStyle: const TextStyle(color: muted),
      prefixIconColor: muted,
      suffixIconColor: accent,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: stroke),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: stroke),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: accent,
      showCheckmark: false,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(9))),
      labelStyle: TextStyle(color: ink, fontWeight: FontWeight.w600),
      secondaryLabelStyle: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
    ),
    dividerTheme: const DividerThemeData(color: stroke, space: 1),
  );
}
