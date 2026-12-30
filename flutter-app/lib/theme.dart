import 'package:flutter/material.dart';

class Brand {
  static const navy = Color(0xFF16324F);
  static const teal = Color(0xFF2A9D8F);
  static const gold = Color(0xFFE9C46A);
  static const coral = Color(0xFFE76F51);
  static const plum = Color(0xFF6D597A);
  static const bg = Color(0xFFF5F2ED);
  static const card = Colors.white;
  static const textDark = Color(0xFF22333B);
  static const textMuted = Color(0xFF7A8B94);

  /// رنگ مختص هر نسل برای آمار نسل‌ها — هر نسل رنگ مميز دارد
  static const _genPalette = [
    Color(0xFF2A9D8F), // teal
    Color(0xFFE76F51), // coral
    Color(0xFFE9C46A), // gold
    Color(0xFF6D597A), // plum
    Color(0xFF4A7C8A), // steel blue
    Color(0xFF8FAB99), // sage
    Color(0xFFC47B5A), // warm brown
    Color(0xFF5B8C7E), // forest
  ];

  static Color generationColor(int gen) {
    final idx = gen.clamp(0, _genPalette.length - 1);
    return _genPalette[idx];
  }

  static const gradient = LinearGradient(
    colors: [Color(0xFF16324F), Color(0xFF1F6F6B), Color(0xFF2A9D8F)],
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
  );

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: navy,
        primary: navy,
        secondary: teal,
        surface: card,
      ),
      scaffoldBackgroundColor: bg,
      fontFamily: 'Vazirmatn',
    );
    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: navy,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: navy,
        ),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 1.5,
        shadowColor: Colors.black12,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const Color(0xFFE0DAD2) == Colors.transparent
              ? BorderSide.none
              : const BorderSide(color: Color(0xFFE0DAD2)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFE0DAD2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: teal, width: 2),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: navy,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.dragged) ||
                  states.contains(WidgetState.hovered)
              ? 7.0
              : 5.5,
        ),
        radius: const Radius.circular(8),
        crossAxisMargin: 2.0,
        mainAxisMargin: 4.0,
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.dragged)
              ? navy.withOpacity(0.50)
              : navy.withOpacity(0.30),
        ),
        trackColor: WidgetStateProperty.all(Colors.transparent),
        trackBorderColor: WidgetStateProperty.all(Colors.transparent),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          textStyle: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          textStyle: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: const Color(0xFFEAF4F2),
        labelStyle: const TextStyle(
            fontFamily: 'Vazirmatn', fontSize: 12, color: navy),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: navy,
        unselectedItemColor: textMuted,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle:
            TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.bold),
        unselectedLabelStyle: TextStyle(fontFamily: 'Vazirmatn'),
      ),
      textTheme: base.textTheme.apply(fontFamily: 'Vazirmatn'),
    );
  }
}
