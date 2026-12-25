import 'package:flutter/material.dart';

const ink = Color(0xff14352F);
const teal = Color(0xff087C6D);
const mint = Color(0xffDDF6ED);
const pageBackground = Color(0xffF2F6F4);

ThemeData dengueTheme() {
  final colors = ColorScheme.fromSeed(
    seedColor: teal,
    brightness: Brightness.light,
    surface: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'DengueRoboto',
    colorScheme: colors,
    scaffoldBackgroundColor: pageBackground,
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        color: ink,
        fontWeight: FontWeight.w800,
        fontSize: 32,
        letterSpacing: -1,
      ),
      headlineMedium: TextStyle(
        color: ink,
        fontWeight: FontWeight.w800,
        fontSize: 26,
        letterSpacing: -.5,
      ),
      titleLarge: TextStyle(
        color: ink,
        fontWeight: FontWeight.w700,
        fontSize: 20,
      ),
      titleMedium: TextStyle(color: ink, fontWeight: FontWeight.w600),
      bodyMedium: TextStyle(color: ink, height: 1.45),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xffF8FAF9),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xffCDDAD5)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xffCDDAD5)),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: teal,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xffDDE7E2)),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: ink,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 42, this.light = false});
  final double size;
  final bool light;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: light ? Colors.white : teal,
      borderRadius: BorderRadius.circular(size * .28),
    ),
    child: Icon(
      Icons.health_and_safety_outlined,
      color: light ? teal : Colors.white,
      size: size * .62,
    ),
  );
}
