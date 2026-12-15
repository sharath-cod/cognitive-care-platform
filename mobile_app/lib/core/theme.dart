import 'package:flutter/material.dart';

const Color kTeal = Color(0xFF00796B);
const Color kBlue = Color(0xFF1565C0);

ThemeData buildTheme({required bool highContrast}) {
  final ColorScheme scheme = highContrast
      ? const ColorScheme.light(
          primary: Color(0xFF00382F),
          onPrimary: Colors.white,
          secondary: Color(0xFF0D47A1),
          onSecondary: Colors.white,
          surface: Colors.white,
          onSurface: Colors.black,
          error: Color(0xFF7F0000),
          onError: Colors.white,
        )
      : ColorScheme.fromSeed(seedColor: kTeal, secondary: kBlue, surface: Colors.white);

  final ThemeData base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final BorderSide side = BorderSide(
    color: highContrast ? Colors.black : scheme.outline,
    width: highContrast ? 2.5 : 1.2,
  );

  return base.copyWith(
    scaffoldBackgroundColor: Colors.white,
    // Larger base typography for readability.
    textTheme: base.textTheme.apply(fontSizeFactor: 1.15),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(88, 64),
        textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(88, 64),
        side: side,
        textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderSide: side),
      enabledBorder: OutlineInputBorder(borderSide: side),
      contentPadding: const EdgeInsets.all(18),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 80,
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
  );
}
