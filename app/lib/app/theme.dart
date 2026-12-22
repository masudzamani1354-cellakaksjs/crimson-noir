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

  // Text tiers. Every tier keeps WCAG AA (4.5:1) on Obsidian, Graphite and graphiteHigh
  // (see test/theme_contrast_test.dart). pearlDisabled is only for disabled controls (exempt).
  static final Color pearlDim = pearl.withValues(alpha: 0.62);
  static final Color pearlFaint = pearl.withValues(alpha: 0.55);
  static final Color pearlDisabled = pearl.withValues(alpha: 0.38);
  static final Color line = pearl.withValues(alpha: 0.08);
  static final Color graphiteHigh = Color.alphaBlend(pearl.withValues(alpha: 0.04), graphite);

  /// Crimson for small TEXT on Graphite surfaces: crimson lifted 12% toward Pearl so it keeps
  /// 4.5:1 on Graphite (plain crimson is 4.44:1). Icons, borders and fills keep [crimson].
  static final Color crimsonText = Color.alphaBlend(pearl.withValues(alpha: 0.12), crimson);

  /// Semantic state tokens, all from the palette.
  static const Color success = gold;
  static const Color error = crimson;
  static const Color selected = crimson;

  /// The one colour outside the five: the turquoise of the animated speaker (audio only).
  /// Mirrors VoiceColors.turquoise in lib/audio/widgets/speak.dart.
  static const Color audio = Color(0xFF2ED3C6);

  /// Salmon (کالباسی) of the «کپی بخش» button, asked for by the user; Obsidian text on it is 9.6:1.
  static const Color salmon = Color(0xFFF4A08C);

  /// Ink / pressed / focus overlays in crimson.
  static final Color pressed = crimson.withValues(alpha: 0.16);
  static final Color hover = crimson.withValues(alpha: 0.08);

  /// The colours the app may paint with (opaque RGB; any opacity or blend between two of them is
  /// allowed). Used by test/theme_colors_test.dart.
  static const List<Color> palette = [crimson, obsidian, graphite, gold, pearl, audio, salmon];

  /// True when the user asked the OS to reduce / remove motion.
  static bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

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
      primaryContainer: Color(0xFF3A1D22), // crimson 22% over obsidian
      onPrimaryContainer: CN.pearl,
      secondaryContainer: Color(0xFF2C2820), // gold 15% over obsidian
      onSecondaryContainer: CN.gold,
      tertiary: CN.gold,
      onTertiary: CN.obsidian,
      errorContainer: Color(0xFF3A1D22),
      onErrorContainer: CN.pearl,
      surfaceDim: CN.obsidian,
      surfaceBright: Color(0xFF2E2E35),
      surfaceContainerLowest: CN.obsidian,
      surfaceContainerLow: Color(0xFF17171C),
      surfaceContainer: CN.graphite,
      surfaceContainerHigh: CN.graphite,
      surfaceContainerHighest: Color(0xFF2E2E35),
      onSurfaceVariant: Color(0xB3F4F1EA),
      outline: Color(0x33F4F1EA),
      outlineVariant: Color(0x14F4F1EA),
      shadow: CN.obsidian,
      scrim: CN.obsidian,
      inverseSurface: CN.pearl,
      onInverseSurface: CN.obsidian,
      inversePrimary: CN.crimson,
      surfaceTint: Colors.transparent,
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
      splashColor: CN.pressed,
      highlightColor: CN.hover,
      hoverColor: CN.hover,
      focusColor: CN.crimson.withValues(alpha: 0.2),
      disabledColor: CN.pearlDisabled,
      dividerColor: CN.line,
      iconTheme: const IconThemeData(color: CN.pearl),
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
        floatingLabelStyle: TextStyle(color: CN.crimsonText),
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
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: CN.crimson.withValues(alpha: 0.7)),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: CN.crimson, width: 1.6),
        ),
        errorStyle: TextStyle(color: CN.crimsonText),
        prefixIconColor: CN.pearlDim,
        suffixIconColor: CN.pearlDim,
        counterStyle: TextStyle(color: CN.pearlFaint),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: CN.crimson,
        selectionColor: CN.crimson.withValues(alpha: 0.35),
        selectionHandleColor: CN.crimson,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: CN.pearl,
          disabledForegroundColor: CN.pearlDisabled,
          highlightColor: CN.pressed,
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: CN.crimson,
        foregroundColor: CN.pearl,
        splashColor: Color(0x33F4F1EA),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: CN.pearlDim,
        textColor: CN.pearl,
        selectedColor: CN.crimsonText,
        subtitleTextStyle: TextStyle(fontFamily: CN.faFont, fontSize: 12.5, color: CN.pearlDim, height: 1.5),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? CN.pearlDisabled.withValues(alpha: 0.2)
              : (s.contains(WidgetState.selected) ? CN.crimson : Colors.transparent),
        ),
        checkColor: const WidgetStatePropertyAll(CN.pearl),
        side: BorderSide(color: CN.pearlDim, width: 1.6),
        overlayColor: WidgetStatePropertyAll(CN.pressed),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? CN.crimson : CN.pearlDim),
        overlayColor: WidgetStatePropertyAll(CN.pressed),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: CN.crimson,
        inactiveTrackColor: CN.pearl.withValues(alpha: 0.14),
        thumbColor: CN.crimson,
        overlayColor: CN.pressed,
        valueIndicatorColor: CN.graphite,
        valueIndicatorTextStyle: const TextStyle(fontFamily: CN.faFont, color: CN.pearl),
        activeTickMarkColor: CN.pearl.withValues(alpha: 0.6),
        inactiveTickMarkColor: CN.pearl.withValues(alpha: 0.25),
        disabledActiveTrackColor: CN.pearlDisabled,
        disabledThumbColor: CN.pearlDisabled,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: CN.graphite,
        surfaceTintColor: Colors.transparent,
        textStyle: const TextStyle(fontFamily: CN.faFont, color: CN.pearl, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: CN.line)),
      ),
      menuTheme: const MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(CN.graphite),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      dropdownMenuTheme: const DropdownMenuThemeData(
        textStyle: TextStyle(fontFamily: CN.faFont, color: CN.pearl),
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(CN.graphite),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      badgeTheme: const BadgeThemeData(backgroundColor: CN.gold, textColor: CN.obsidian),
      tabBarTheme: TabBarThemeData(
        labelColor: CN.pearl,
        unselectedLabelColor: CN.pearlDim,
        indicatorColor: CN.crimson,
        dividerColor: CN.line,
        overlayColor: WidgetStatePropertyAll(CN.pressed),
        labelStyle: const TextStyle(fontFamily: CN.faFont, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontFamily: CN.faFont, fontWeight: FontWeight.w500),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: CN.graphite,
        indicatorColor: CN.crimson.withValues(alpha: 0.18),
        surfaceTintColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? CN.crimson : CN.pearlDim),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: CN.graphite,
        selectedItemColor: CN.crimson,
        unselectedItemColor: CN.pearlDim,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: CN.crimson,
        collapsedIconColor: CN.pearlDim,
        textColor: CN.pearl,
        collapsedTextColor: CN.pearl,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(CN.crimson.withValues(alpha: 0.45)),
        radius: const Radius.circular(8),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: CN.crimson,
          foregroundColor: CN.pearl,
          disabledBackgroundColor: CN.graphiteHigh,
          disabledForegroundColor: CN.pearlDisabled,
          overlayColor: CN.pearl,
          textStyle: const TextStyle(fontFamily: CN.faFont, fontWeight: FontWeight.w700, fontSize: 15),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: CN.pearl,
          disabledForegroundColor: CN.pearlDisabled,
          overlayColor: CN.crimson,
          side: BorderSide(color: CN.pearl.withValues(alpha: 0.2)),
          textStyle: const TextStyle(fontFamily: CN.faFont, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: CN.crimsonText,
          disabledForegroundColor: CN.pearlDisabled,
          overlayColor: CN.crimson,
          textStyle: const TextStyle(fontFamily: CN.faFont, fontWeight: FontWeight.w600),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? CN.pearlDisabled : (s.contains(WidgetState.selected) ? CN.pearl : CN.pearlDim),
        ),
        overlayColor: WidgetStatePropertyAll(CN.pressed),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? CN.crimson : CN.obsidian.withValues(alpha: 0.6),
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? CN.crimson : CN.pearl.withValues(alpha: 0.2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: CN.graphite,
        actionTextColor: CN.gold,
        closeIconColor: CN.pearlDim,
        contentTextStyle: const TextStyle(fontFamily: CN.faFont, color: CN.pearl, fontSize: 14),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: CN.crimson.withValues(alpha: 0.4)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: CN.graphite,
        surfaceTintColor: Colors.transparent,
        barrierColor: CN.obsidian.withValues(alpha: 0.72),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: const TextStyle(fontFamily: CN.faFont, fontSize: 18, fontWeight: FontWeight.w700, color: CN.pearl),
        contentTextStyle: const TextStyle(fontFamily: CN.faFont, fontSize: 14, color: CN.pearl, height: 1.7),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: CN.graphite,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Color(0xB80B0B0F),
        dragHandleColor: Color(0x52F4F1EA),
        showDragHandle: false,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dividerTheme: DividerThemeData(color: CN.line, thickness: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: CN.crimson,
        linearTrackColor: CN.pearl.withValues(alpha: 0.1),
        circularTrackColor: Colors.transparent,
        refreshBackgroundColor: CN.graphite,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: CN.graphite, borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontFamily: CN.faFont, color: CN.pearl, fontSize: 12),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: CN.graphite,
        selectedColor: CN.crimson.withValues(alpha: 0.22),
        disabledColor: CN.graphite,
        checkmarkColor: CN.pearl,
        deleteIconColor: CN.pearlDim,
        secondarySelectedColor: CN.crimson.withValues(alpha: 0.22),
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
        builders: {TargetPlatform.android: CNPageTransitionsBuilder(), TargetPlatform.iOS: CNPageTransitionsBuilder()},
      ),
    );
  }
}

/// The app's page transition (pushed routes and tab routes): the new page fades in, rises 4% and
/// settles from 98% scale; the page underneath dims and recedes a touch. Instant under reduced
/// motion.
Widget cnPageTransition(BuildContext context, Animation<double> a, Animation<double> sa, Widget child) {
  if (CN.reduceMotion(context)) return child;
  final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  final back = CurvedAnimation(parent: sa, curve: Curves.easeOutCubic);
  return FadeTransition(
    opacity: Tween<double>(begin: 1, end: 0.55).animate(back),
    child: ScaleTransition(
      scale: Tween<double>(begin: 1, end: 0.985).animate(back),
      child: FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved),
          child: ScaleTransition(scale: Tween<double>(begin: 0.98, end: 1).animate(curved), child: child),
        ),
      ),
    ),
  );
}

/// MaterialPageRoute pushes use the same motion as go_router pages.
class CNPageTransitionsBuilder extends PageTransitionsBuilder {
  const CNPageTransitionsBuilder();
  @override
  Duration get transitionDuration => const Duration(milliseconds: 380);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 280);
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> a, Animation<double> sa, Widget child) =>
      cnPageTransition(context, a, sa, child);
}
