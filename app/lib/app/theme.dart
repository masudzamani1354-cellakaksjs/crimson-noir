import 'package:flutter/material.dart';

import 'themes/registry.dart';
import 'themes/theme_controller.dart';

export 'themes/registry.dart';
export 'themes/theme_controller.dart';

/// Colour tokens of the ACTIVE theme (ThemeController) — the only way components get a colour.
/// Themes live in lib/app/themes/ (see APP_NOTES.md, "Themes").
class CN {
  CN._();

  // Legacy brand constants (Crimson Noir dark), kept ONLY for lib/audio/** until the voice work
  // moves to the tokens below. Do not use them in new code.
  static const Color crimson = Color(0xFFE65B66);
  static const Color obsidian = Color(0xFF0B0B0F);
  static const Color graphite = Color(0xFF24242B);
  static const Color gold = Color(0xFFD6B87A);
  static const Color pearl = Color(0xFFF4F1EA);
  static Color get pearlDim => t.textSecondary;
  static Color get pearlFaint => t.textFaint;

  static ThemeTokens get t => ThemeController.I.tokens;
  static ThemePalette get palette => ThemeController.I.palette;
  static bool get isDark => t.isDark;

  // surfaces
  static Color get bg => t.background;
  static Color get surface => t.surface;
  static Color get surfaceHigh => t.surfaceHigh;
  static Color get line => t.border.withValues(alpha: 0.55);
  static Color get border => t.border;

  // brand colours
  static Color get primary => t.primary;
  static Color get secondary => t.secondary;
  static Color get accent => t.accent;
  static Color get onPrimary => t.buttonText;
  static Color get onSecondary => t.onSecondary;
  static Color get onAccent => t.onAccent;

  /// AA-safe small-text versions.
  static Color get primaryText => t.primaryText;
  static Color get secondaryText => t.secondaryText;
  static Color get accentText => t.accentText;

  // text
  static Color get text => t.textPrimary;
  static Color get textDim => t.textSecondary;
  static Color get textFaint => t.textFaint;
  static Color get textDisabled => t.textDisabled;

  // states
  static Color get success => t.success;
  static Color get warning => t.warning;
  static Color get error => t.error;
  static Color get errorText => t.errorText;
  static Color get candidate => t.candidate;

  // features
  static Color get audio => t.audio;
  static Color get onAudio => t.onAudio;
  static Color get copyAll => t.copyAll;
  static Color get onCopyAll => t.onCopyAll;
  static Color get copySection => t.copySection;
  static Color get onCopySection => t.onCopySection;
  static Color get logoMark => t.logoMark;
  static Color get logoOutline => t.logoOutline;

  /// Main gradient: primary → secondary, or the full spectrum (Rainbow).
  static List<Color> get gradient => palette.spectrum ?? [t.gradientStart, t.gradientEnd];
  static List<Color>? get spectrum => palette.spectrum;

  /// Text / icon colour that reads best (AA) on [c].
  static Color on(Color c) => ThemeTokens.onColor(c, [bg, text]);

  /// Ink / pressed / focus overlays.
  static Color get pressed => t.primary.withValues(alpha: 0.16);
  static Color get hover => t.primary.withValues(alpha: 0.08);

  static const String faFont = 'Vazirmatn';
  static const String jaFont = 'NotoSansJP';

  /// True when the user asked the OS to reduce / remove motion.
  static bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  // kept for older call sites; new code uses [CNMotion]
  static const Duration fast = CNMotion.short;
  static const Duration medium = CNMotion.medium;
  static const Duration slow = CNMotion.long;

  static List<BoxShadow> softShadow([Color? glow]) => [
    BoxShadow(color: (isDark ? bg : text).withValues(alpha: isDark ? 0.55 : 0.10), blurRadius: 18, offset: const Offset(0, 8)),
    if (glow != null) BoxShadow(color: glow.withValues(alpha: 0.18), blurRadius: 24, spreadRadius: -4),
  ];

  static BoxDecoration card({Color? border, Color? glow, double radius = 20}) => BoxDecoration(
    color: surface,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: border ?? line),
    boxShadow: softShadow(glow),
  );
}

class CNTheme {
  CNTheme._();

  static ThemeData dark() {
    final b = CN.isDark ? Brightness.dark : Brightness.light;
    Color mix(Color c, double a, Color on) => Color.alphaBlend(c.withValues(alpha: a), on);
    final scheme = ColorScheme(
      brightness: b,
      primary: CN.primary,
      onPrimary: CN.onPrimary,
      secondary: CN.secondary,
      onSecondary: CN.onSecondary,
      error: CN.error,
      onError: CN.on(CN.error),
      surface: CN.surface,
      onSurface: CN.text,
      primaryContainer: mix(CN.primary, 0.22, CN.bg),
      onPrimaryContainer: CN.text,
      secondaryContainer: mix(CN.accent, 0.15, CN.bg),
      onSecondaryContainer: CN.accentText,
      tertiary: CN.accent,
      onTertiary: CN.onAccent,
      errorContainer: mix(CN.error, 0.22, CN.bg),
      onErrorContainer: CN.text,
      surfaceDim: CN.bg,
      surfaceBright: mix(CN.text, 0.08, CN.surface),
      surfaceContainerLowest: CN.bg,
      surfaceContainerLow: Color.lerp(CN.bg, CN.surface, 0.5)!,
      surfaceContainer: CN.surface,
      surfaceContainerHigh: CN.surface,
      surfaceContainerHighest: mix(CN.text, 0.08, CN.surface),
      onSurfaceVariant: CN.textDim,
      outline: CN.border,
      outlineVariant: CN.line,
      shadow: CN.bg,
      scrim: CN.bg,
      inverseSurface: CN.text,
      onInverseSurface: CN.bg,
      inversePrimary: CN.primary,
      surfaceTint: Colors.transparent,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: b,
      fontFamily: CN.faFont,
      fontFamilyFallback: const [CN.jaFont],
      scaffoldBackgroundColor: CN.bg,
      canvasColor: CN.bg,
      splashFactory: InkSparkle.splashFactory,
      splashColor: CN.pressed,
      highlightColor: CN.hover,
      hoverColor: CN.hover,
      focusColor: CN.primary.withValues(alpha: 0.2),
      disabledColor: CN.textDisabled,
      dividerColor: CN.line,
      iconTheme: IconThemeData(color: CN.text),
    );
    final text = base.textTheme.apply(
      bodyColor: CN.text,
      displayColor: CN.text,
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
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        foregroundColor: CN.text,
        titleTextStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 18, fontWeight: FontWeight.w700, color: CN.text),
      ),
      cardTheme: CardThemeData(
        color: CN.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: CN.line),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: CN.surface,
        hintStyle: TextStyle(color: CN.textFaint),
        labelStyle: TextStyle(color: CN.textDim),
        floatingLabelStyle: TextStyle(color: CN.primaryText),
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
          borderSide: BorderSide(color: CN.primary, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: CN.primary.withValues(alpha: 0.7)),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: CN.primary, width: 1.6),
        ),
        errorStyle: TextStyle(color: CN.primaryText),
        prefixIconColor: CN.textDim,
        suffixIconColor: CN.textDim,
        counterStyle: TextStyle(color: CN.textFaint),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: CN.primary,
        selectionColor: CN.primary.withValues(alpha: 0.35),
        selectionHandleColor: CN.primary,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: CN.text,
          disabledForegroundColor: CN.textDisabled,
          highlightColor: CN.pressed,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: CN.primary,
        foregroundColor: CN.onPrimary,
        splashColor: CN.onPrimary.withValues(alpha: 0.2),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: CN.textDim,
        textColor: CN.text,
        selectedColor: CN.primaryText,
        subtitleTextStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 12.5, color: CN.textDim, height: 1.5),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? CN.textDisabled.withValues(alpha: 0.2)
              : (s.contains(WidgetState.selected) ? CN.primary : Colors.transparent),
        ),
        checkColor: WidgetStatePropertyAll(CN.onPrimary),
        side: BorderSide(color: CN.textDim, width: 1.6),
        overlayColor: WidgetStatePropertyAll(CN.pressed),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? CN.primary : CN.textDim),
        overlayColor: WidgetStatePropertyAll(CN.pressed),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: CN.primary,
        inactiveTrackColor: CN.text.withValues(alpha: 0.14),
        thumbColor: CN.primary,
        overlayColor: CN.pressed,
        valueIndicatorColor: CN.surface,
        valueIndicatorTextStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], color: CN.text),
        activeTickMarkColor: CN.text.withValues(alpha: 0.6),
        inactiveTickMarkColor: CN.text.withValues(alpha: 0.25),
        disabledActiveTrackColor: CN.textDisabled,
        disabledThumbColor: CN.textDisabled,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: CN.surface,
        surfaceTintColor: Colors.transparent,
        textStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], color: CN.text, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: CN.line)),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(CN.surface),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], color: CN.text),
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(CN.surface),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      badgeTheme: BadgeThemeData(backgroundColor: CN.accent, textColor: CN.onAccent),
      tabBarTheme: TabBarThemeData(
        labelColor: CN.text,
        unselectedLabelColor: CN.textDim,
        indicatorColor: CN.primary,
        dividerColor: CN.line,
        overlayColor: WidgetStatePropertyAll(CN.pressed),
        labelStyle: const TextStyle(fontFamily: CN.faFont, fontFamilyFallback: [CN.jaFont], fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontFamily: CN.faFont, fontFamilyFallback: [CN.jaFont], fontWeight: FontWeight.w500),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: CN.surface,
        indicatorColor: CN.primary.withValues(alpha: 0.18),
        surfaceTintColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? CN.primary : CN.textDim),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: CN.surface,
        selectedItemColor: CN.primary,
        unselectedItemColor: CN.textDim,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: CN.primary,
        collapsedIconColor: CN.textDim,
        textColor: CN.text,
        collapsedTextColor: CN.text,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(CN.primary.withValues(alpha: 0.45)),
        radius: const Radius.circular(8),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: CN.primary,
          foregroundColor: CN.onPrimary,
          disabledBackgroundColor: CN.surfaceHigh,
          disabledForegroundColor: CN.textDisabled,
          overlayColor: CN.onPrimary,
          textStyle: const TextStyle(fontFamily: CN.faFont, fontFamilyFallback: [CN.jaFont], fontWeight: FontWeight.w700, fontSize: 15),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: CN.text,
          disabledForegroundColor: CN.textDisabled,
          overlayColor: CN.primary,
          side: BorderSide(color: CN.text.withValues(alpha: 0.2)),
          textStyle: const TextStyle(fontFamily: CN.faFont, fontFamilyFallback: [CN.jaFont], fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: CN.primaryText,
          disabledForegroundColor: CN.textDisabled,
          overlayColor: CN.primary,
          textStyle: const TextStyle(fontFamily: CN.faFont, fontFamilyFallback: [CN.jaFont], fontWeight: FontWeight.w600),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? CN.textDisabled : (s.contains(WidgetState.selected) ? CN.text : CN.textDim),
        ),
        overlayColor: WidgetStatePropertyAll(CN.pressed),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? CN.primary : CN.bg.withValues(alpha: 0.6),
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? CN.primary : CN.text.withValues(alpha: 0.2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: CN.surface,
        actionTextColor: CN.accent,
        closeIconColor: CN.textDim,
        contentTextStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], color: CN.text, fontSize: 14),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: CN.primary.withValues(alpha: 0.4)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: CN.surface,
        surfaceTintColor: Colors.transparent,
        barrierColor: CN.bg.withValues(alpha: 0.72),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 18, fontWeight: FontWeight.w700, color: CN.text),
        contentTextStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 14, color: CN.text, height: 1.7),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: CN.surface,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: CN.bg.withValues(alpha: 0.72),
        dragHandleColor: CN.textDisabled,
        showDragHandle: false,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dividerTheme: DividerThemeData(color: CN.line, thickness: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: CN.primary,
        linearTrackColor: CN.text.withValues(alpha: 0.1),
        circularTrackColor: Colors.transparent,
        refreshBackgroundColor: CN.surface,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(8)),
        textStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], color: CN.text, fontSize: 12),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: CN.surface,
        selectedColor: CN.primary.withValues(alpha: 0.22),
        disabledColor: CN.surface,
        checkmarkColor: CN.text,
        deleteIconColor: CN.textDim,
        secondarySelectedColor: CN.primary.withValues(alpha: 0.22),
        side: BorderSide(color: CN.line),
        labelStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], color: CN.text, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? CN.primary.withValues(alpha: 0.2) : CN.surface,
          ),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? CN.text : CN.textDim),
          side: WidgetStateProperty.resolveWith(
            (s) => BorderSide(color: s.contains(WidgetState.selected) ? CN.primary : CN.text.withValues(alpha: 0.12)),
          ),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: CN.faFont, fontFamilyFallback: [CN.jaFont], fontSize: 13, fontWeight: FontWeight.w600)),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: CNPageTransitionsBuilder(), TargetPlatform.iOS: CNPageTransitionsBuilder()},
      ),
    );
  }
}

/// The motion system: every duration and curve in the app comes from here, so all movement shares one rhythm.
/// Under reduced motion ([CN.reduceMotion]) [of] turns durations to zero and the shared widgets switch animation off.
class CNMotion {
  CNMotion._();

  /// press feedback, ripples, small state changes
  static const Duration instant = Duration(milliseconds: 100);

  /// toggles, chips, icons swapping, size changes of a row
  static const Duration short = Duration(milliseconds: 180);

  /// cards expanding, sheets, list entrances, progress bars
  static const Duration medium = Duration(milliseconds: 300);

  /// emphasis: score counters, celebrations, hero flights
  static const Duration long = Duration(milliseconds: 520);

  /// pushed pages (shared axis) and their way back
  static const Duration page = Duration(milliseconds: 340);
  static const Duration pageReverse = Duration(milliseconds: 260);

  /// tab switches (fade-through)
  static const Duration tab = Duration(milliseconds: 220);

  /// Decorative loops (a breathing icon, a pulsing «جدید» badge, a glowing button) run this many cycles and then
  /// rest, so a screen left alone draws no frames at all ([loopFew]). Loops that show work in progress (loaders,
  /// "AI is writing" dots, the playing-word highlight) still run until the work ends.
  static const int loopTimes = 3;

  /// list item stagger: delay per item and the cap (long lists never wait)
  static const int staggerStepMs = 40;
  static const int staggerMaxMs = 320;

  /// Material 3 "emphasized decelerate": things arriving
  static const Curve enter = Cubic(0.05, 0.7, 0.1, 1.0);

  /// Material 3 "emphasized accelerate": things leaving
  static const Curve exit = Cubic(0.3, 0.0, 0.8, 0.15);

  /// everything else that moves from A to B
  static const Curve standard = Cubic(0.2, 0.0, 0.0, 1.0);

  /// a small overshoot for presses released and badges popping in
  static const Curve spring = Curves.easeOutBack;

  /// [d], or zero under reduced motion.
  static Duration of(BuildContext context, Duration d) => CN.reduceMotion(context) ? Duration.zero : d;
}

/// The app's page transition for pushed pages: Material "shared axis" along the reading direction — the new page
/// slides in 30 dp from the end side and fades in; the page underneath slides 30 dp toward the start and fades
/// out. Right-to-left pages (Persian side) move the other way. Translation + opacity only (no scale, no blur), so a
/// mid-range phone composites it without re-rastering the page. Instant under reduced motion.
Widget cnPageTransition(BuildContext context, Animation<double> a, Animation<double> sa, Widget child) {
  if (CN.reduceMotion(context)) return child;
  final rtl = Directionality.maybeOf(context) == TextDirection.rtl;
  final dir = rtl ? -1.0 : 1.0;
  return _SharedAxis(primary: a, secondary: sa, dir: dir, child: child);
}

class _SharedAxis extends StatelessWidget {
  const _SharedAxis({required this.primary, required this.secondary, required this.dir, required this.child});
  final Animation<double> primary, secondary;
  final double dir;
  final Widget child;

  static final Animatable<double> _inFade = CurveTween(curve: const Interval(0.25, 1.0, curve: CNMotion.standard));
  static final Animatable<double> _outFade = Tween<double>(begin: 1, end: 0).chain(CurveTween(curve: const Interval(0.0, 0.35, curve: CNMotion.exit)));

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([primary, secondary]),
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final pIn = primary.status == AnimationStatus.reverse ? CNMotion.exit.transform(primary.value) : CNMotion.enter.transform(primary.value);
        final sOut = CNMotion.standard.transform(secondary.value);
        final dx = dir * (30 * (1 - pIn) - 30 * sOut);
        final opacity = (_inFade.evaluate(primary) * (secondary.value == 0 ? 1.0 : _outFade.evaluate(secondary))).clamp(0.0, 1.0);
        Widget w = Transform.translate(offset: Offset(dx, 0), child: child);
        if (opacity < 1) w = Opacity(opacity: opacity, child: w);
        return w;
      },
    );
  }
}

/// Fade-through for content that replaces content in place (tab roots, a step changing): the new content fades in
/// and settles from 96% scale after a short delay. Instant under reduced motion.
Widget cnFadeThrough(BuildContext context, Animation<double> a, Animation<double> sa, Widget child) {
  if (CN.reduceMotion(context)) return child;
  final fade = CurvedAnimation(parent: a, curve: const Interval(0.3, 1.0, curve: CNMotion.standard));
  final scale = Tween<double>(begin: 0.96, end: 1).animate(CurvedAnimation(parent: a, curve: const Interval(0.3, 1.0, curve: CNMotion.enter)));
  final out = Tween<double>(begin: 1, end: 0).animate(CurvedAnimation(parent: sa, curve: const Interval(0.0, 0.3, curve: CNMotion.exit)));
  return FadeTransition(
    opacity: out,
    child: FadeTransition(opacity: fade, child: ScaleTransition(scale: scale, child: child)),
  );
}

/// MaterialPageRoute pushes use the same motion as go_router pages.
class CNPageTransitionsBuilder extends PageTransitionsBuilder {
  const CNPageTransitionsBuilder();
  @override
  Duration get transitionDuration => CNMotion.page;
  @override
  Duration get reverseTransitionDuration => CNMotion.pageReverse;
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> a, Animation<double> sa, Widget child) =>
      cnPageTransition(context, a, sa, child);
}
