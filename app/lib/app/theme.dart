import 'package:flutter/material.dart';

/// Brand palette. These five colors are the ONLY colors used in the app
/// (opacity variations of them are allowed).
class CN {
  CN._();
  static const Color crimson = Color(0xFFE65B66);
  static const Color obsidian = Color(0xFF0B0B0F);
  static const Color graphite = Color(0xFF24242B);
  static const Color gold = Color(0xFFD6B87A);
  static const Color pearl = Color(0xFFF4F1EA);

  static const String faFont = 'Vazirmatn';
  static const String jaFont = 'NotoSansJP';

  static Color pearlDim = pearl.withValues(alpha: 0.62);
  static Color pearlFaint = pearl.withValues(alpha: 0.38);
  static Color line = pearl.withValues(alpha: 0.08);
  static Color graphiteHigh = Color.alphaBlend(pearl.withValues(alpha: 0.04), graphite);

  static const Duration fast = Duration(milliseconds: 220);
  static const Duration medium = Duration(milliseconds: 380);
  static const Duration slow = Duration(milliseconds: 700);

  static List<BoxShadow> softShadow([Color? glow]) => [
    BoxShadow(color: obsidian.withValues(alpha: 0.55), blurRadius: 18, offset: const Offset(0, 8)),
    if (glow != null) BoxShadow(color: glow.withValues(alpha: 0.18), blurRadius: 24, spreadRadius: -4),
  ];

  static BoxDecoration card({Color? border, Color? glow, double radius = 20}) => BoxDecoration(
    color: graphite,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: border ?? line),
    boxShadow: softShadow(glow),
  );
}

class CNTheme {
  CNTheme._();

  static ThemeData dark() {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: CN.crimson,
      onPrimary: CN.pearl,
      secondary: CN.gold,
      onSecondary: CN.obsidian,
      error: CN.crimson,
      onError: CN.pearl,
      surface: CN.graphite,
      onSurface: CN.pearl,
      surfaceContainerHighest: CN.graphite,
      outline: Color(0x33F4F1EA),
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: Brightness.dark,
      fontFamily: CN.faFont,
      fontFamilyFallback: const [CN.jaFont],
      scaffoldBackgroundColor: CN.obsidian,
      canvasColor: CN.obsidian,
      splashFactory: InkSparkle.splashFactory,
    );
    final text = base.textTheme.apply(
      bodyColor: CN.pearl,
      displayColor: CN.pearl,
      fontFamily: CN.faFont,
      fontFamilyFallback: const [CN.jaFont],
    );
    return base.copyWith(
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        bodyMedium: text.bodyMedium?.copyWith(height: 1.7),
        bodyLarge: text.bodyLarge?.copyWith(height: 1.7),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        foregroundColor: CN.pearl,
        titleTextStyle: TextStyle(fontFamily: CN.faFont, fontSize: 18, fontWeight: FontWeight.w700, color: CN.pearl),
      ),
      cardTheme: CardThemeData(
        color: CN.graphite,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: CN.line),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: CN.graphite,
        hintStyle: TextStyle(color: CN.pearlFaint),
        labelStyle: TextStyle(color: CN.pearlDim),
        floatingLabelStyle: const TextStyle(color: CN.crimson),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: CN.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: CN.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: CN.crimson, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: CN.crimson,
          foregroundColor: CN.pearl,
          textStyle: const TextStyle(fontFamily: CN.faFont, fontWeight: FontWeight.w700, fontSize: 15),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: CN.pearl,
          side: BorderSide(color: CN.pearl.withValues(alpha: 0.2)),
          textStyle: const TextStyle(fontFamily: CN.faFont, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: CN.crimson,
          textStyle: const TextStyle(fontFamily: CN.faFont, fontWeight: FontWeight.w600),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? CN.pearl : CN.pearlDim),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? CN.crimson : CN.obsidian.withValues(alpha: 0.6),
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? CN.crimson : CN.pearl.withValues(alpha: 0.2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: CN.graphite,
        contentTextStyle: const TextStyle(fontFamily: CN.faFont, color: CN.pearl, fontSize: 14),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: CN.crimson.withValues(alpha: 0.4)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: CN.graphite,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: const TextStyle(fontFamily: CN.faFont, fontSize: 18, fontWeight: FontWeight.w700, color: CN.pearl),
        contentTextStyle: const TextStyle(fontFamily: CN.faFont, fontSize: 14, color: CN.pearl, height: 1.7),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: CN.graphite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dividerTheme: DividerThemeData(color: CN.line, thickness: 1),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: CN.crimson),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: CN.graphite, borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontFamily: CN.faFont, color: CN.pearl, fontSize: 12),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: CN.graphite,
        selectedColor: CN.crimson.withValues(alpha: 0.22),
        side: BorderSide(color: CN.line),
        labelStyle: const TextStyle(fontFamily: CN.faFont, color: CN.pearl, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? CN.crimson.withValues(alpha: 0.2) : CN.graphite,
          ),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? CN.pearl : CN.pearlDim),
          side: WidgetStateProperty.resolveWith(
            (s) => BorderSide(color: s.contains(WidgetState.selected) ? CN.crimson : CN.pearl.withValues(alpha: 0.12)),
          ),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: CN.faFont, fontSize: 13, fontWeight: FontWeight.w600)),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder(backgroundColor: CN.obsidian)},
      ),
    );
  }
}
