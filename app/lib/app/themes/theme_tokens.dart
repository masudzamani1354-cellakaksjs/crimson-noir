// Theme engine: ThemePalette (one theme, light + dark) and ThemeTokens (every colour a widget may use,
// precomputed once). Components never hold a hex value; they read CN.* (lib/app/theme.dart), which
// reads the active ThemeTokens.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/mode/app_side.dart';

enum ThemeCategory { normal, special, minimal }

extension ThemeCategoryFa on ThemeCategory {
  String get labelFa => switch (this) {
    ThemeCategory.normal => tr('عادی', 'ふつう'),
    ThemeCategory.special => tr('ویژه', 'とくべつ'),
    ThemeCategory.minimal => tr('مینیمال', 'ミニマル'),
  };
}

class ThemePalette {
  ThemePalette({
    required this.id,
    required this.name,
    required this.nameFa,
    required this.category,
    required this.light,
    required this.dark,
    this.spectrum,
  });

  /// Stable id stored in the settings.
  final String id;

  /// The name shown to the user (English, laid out LTR).
  final String name;

  /// The Persian description from the spec (not shown as the name).
  final String nameFa;
  final ThemeCategory category;
  final ThemeTokens light;
  final ThemeTokens dark;

  /// Full-spectrum gradient (Rainbow): progress bars, active borders, main animations.
  final List<Color>? spectrum;

  ThemeTokens tokens(bool darkMode) => darkMode ? dark : light;
}

/// Every colour token of one theme in one mode. Built once by [ThemeTokens.from].
class ThemeTokens {
  ThemeTokens._({
    required this.isDark,
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.background,
    required this.surface,
    required this.textPrimary,
    required this.textSecondary,
    required this.textFaint,
    required this.textDisabled,
    required this.border,
    required this.surfaceHigh,
    required this.buttonText,
    required this.onSecondary,
    required this.onAccent,
    required this.primaryText,
    required this.secondaryText,
    required this.accentText,
    required this.gradientStart,
    required this.gradientEnd,
    required this.success,
    required this.warning,
    required this.error,
    required this.errorText,
    required this.audio,
    required this.onAudio,
    required this.copyAll,
    required this.onCopyAll,
    required this.copySection,
    required this.onCopySection,
    required this.logoMark,
    required this.logoOutline,
  });

  /// Derive the full token set from the spec's six base colours (+ optional overrides).
  factory ThemeTokens.from({
    required Color primary,
    required Color secondary,
    required Color accent,
    required Color background,
    required Color surface,
    required Color textPrimary,
    required bool dark,
    Color? audio,
    Color? copyAll,
    Color? copySection,
    Color? error,
    Color? logoMark,
  }) {
    final surfaceHigh = Color.alphaBlend(textPrimary.withValues(alpha: 0.04), surface);
    // the darkest/lightest of the three backgrounds text must read on
    final bgs = [background, surface, surfaceHigh];
    double worst(Color fg) => bgs.map((b) => contrast(fg, b)).reduce(math.min);
    Color alphaFor(double floor) {
      for (var a = floor; a < 1; a += 0.01) {
        if (worst(textPrimary.withValues(alpha: a)) >= 4.5) return textPrimary.withValues(alpha: double.parse(a.toStringAsFixed(2)));
      }
      return textPrimary;
    }

    Color readable(Color c, double ratio) {
      for (var t = 0.0; t <= 1.0001; t += 0.02) {
        final x = Color.lerp(c, textPrimary, t)!;
        if (worst(x) >= ratio) return x;
      }
      return textPrimary;
    }

    final audioBase = audio ?? (dark ? const Color(0xFF2ED3C6) : const Color(0xFF0E8C84));
    final audioC = _uiReadable(audioBase, bgs, textPrimary);
    final copyAllC = copyAll ?? (dark ? textPrimary : textPrimary);
    final copySectionC = copySection ?? (dark ? const Color(0xFFF4A08C) : const Color(0xFFC4573F));
    final errorBase = error ?? (dark ? const Color(0xFFF2626B) : const Color(0xFFC62E3A));
    return ThemeTokens._(
      isDark: dark,
      primary: primary,
      secondary: secondary,
      accent: accent,
      background: background,
      surface: surface,
      textPrimary: textPrimary,
      textSecondary: alphaFor(0.70),
      textFaint: alphaFor(0.55),
      textDisabled: textPrimary.withValues(alpha: 0.38),
      border: Color.alphaBlend(textPrimary.withValues(alpha: 0.14), background).withValues(alpha: 1),
      surfaceHigh: surfaceHigh,
      buttonText: onColor(primary, [background, textPrimary]),
      onSecondary: onColor(secondary, [background, textPrimary]),
      onAccent: onColor(accent, [background, textPrimary]),
      primaryText: readable(primary, 4.5),
      secondaryText: readable(secondary, 4.5),
      accentText: readable(accent, 4.5),
      gradientStart: primary,
      gradientEnd: secondary,
      success: readable(accent, 3),
      warning: readable(accent, 3),
      error: _uiReadable(errorBase, bgs, textPrimary),
      errorText: readable(errorBase, 4.5),
      audio: audioC,
      onAudio: onColor(audioC, [background, textPrimary]),
      copyAll: copyAllC,
      onCopyAll: onColor(copyAllC, [background, textPrimary]),
      copySection: copySectionC,
      onCopySection: onColor(copySectionC, [background, textPrimary]),
      logoMark: logoMark ?? primary,
      logoOutline: textPrimary,
    );
  }

  final bool isDark;
  final Color primary, secondary, accent, background, surface, textPrimary;

  /// textPrimary at ~70% (raised if needed to keep 4.5:1 on every surface).
  final Color textSecondary;

  /// Captions / hints (≥ 55%, 4.5:1).
  final Color textFaint;

  /// Disabled controls only.
  final Color textDisabled;

  /// Same-family border: textPrimary blended ~14% into the background.
  final Color border;
  final Color surfaceHigh;

  /// Text / icons on primary, secondary, accent buttons (WCAG AA, picked automatically).
  final Color buttonText, onSecondary, onAccent;

  /// primary / secondary / accent moved toward textPrimary just enough for small text (4.5:1).
  final Color primaryText, secondaryText, accentText;
  final Color gradientStart, gradientEnd;
  final Color success, warning, error, errorText;
  final Color audio, onAudio;
  final Color copyAll, onCopyAll, copySection, onCopySection;

  /// CN logo: the swoosh/letters colour and its outline.
  final Color logoMark, logoOutline;

  /// Reading candidates and learning tips.
  Color get candidate => accentText;

  /// The base colours of this token set; any opacity or blend of two is on-theme.
  List<Color> get palette => [
    primary, secondary, accent, background, surface, textPrimary, audio, copyAll, copySection, error,
    buttonText, onSecondary, onAccent, onAudio, onCopyAll, onCopySection, primaryText, secondaryText, accentText, errorText,
    border, success,
  ];

  // ───────────── colour maths ─────────────
  static double luminance(Color c) {
    double f(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
  }

  /// WCAG contrast of [fg] (composited on [bg]) against [bg].
  static double contrast(Color fg, Color bg) {
    final a = luminance(Color.alphaBlend(fg, bg)), b = luminance(bg);
    return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
  }

  /// The candidate reading best on [c]; falls back to black / white when neither reaches 4.5:1.
  static Color onColor(Color c, List<Color> options) {
    final best = options.reduce((a, b) => contrast(a, c) >= contrast(b, c) ? a : b);
    if (contrast(best, c) >= 4.5) return best;
    const black = Color(0xFF000000), white = Color(0xFFFFFFFF);
    return contrast(black, c) >= contrast(white, c) ? black : white;
  }

  /// [c] for icons / UI parts (3:1 on every background), moved toward [toward] if needed.
  static Color _uiReadable(Color c, List<Color> bgs, Color toward) {
    for (var t = 0.0; t <= 1.0001; t += 0.02) {
      final x = Color.lerp(c, toward, t)!;
      if (bgs.every((b) => contrast(x, b) >= 3)) return x;
    }
    return toward;
  }

}
