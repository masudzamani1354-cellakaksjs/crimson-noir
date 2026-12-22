import 'package:flutter/material.dart';

import 'theme_tokens.dart';

/// «Crimson Noir» — the brand theme (category «عادی», the default).
/// Dark is the original palette; light is its paper variant (Pearl page, deep crimson, antique gold).
final crimsonNoirPalette = ThemePalette(
  id: 'crimson_noir',
  name: 'Crimson Noir',
  nameFa: 'کریمسون نوآر',
  category: ThemeCategory.normal,
  dark: ThemeTokens.from(
    primary: Color(0xFFE65B66), // Crimson
    secondary: Color(0xFF8E1B2E), // CN1 logo burgundy
    accent: Color(0xFFD6B87A), // Champagne Gold
    background: Color(0xFF0B0B0F), // Obsidian
    surface: Color(0xFF24242B), // Graphite
    textPrimary: Color(0xFFF4F1EA), // Pearl White
    dark: true,
    audio: Color(0xFF2ED3C6), // turquoise speaker
    copyAll: Color(0xFFF4F1EA), // Pearl White
    copySection: Color(0xFFF4A08C), // salmon (کالباسی)
    error: Color(0xFFE65B66),
    logoMark: Color(0xFF8E1B2E),
  ),
  light: ThemeTokens.from(
    primary: Color(0xFFC8414D), // deep crimson
    secondary: Color(0xFF8E1B2E),
    accent: Color(0xFF9C7631), // antique gold
    background: Color(0xFFF6F2EA), // Pearl paper
    surface: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF16151B), // near Obsidian
    dark: false,
    audio: Color(0xFF0E8C84),
    copyAll: Color(0xFF16151B),
    copySection: Color(0xFFC4573F),
    error: Color(0xFFC8414D),
    logoMark: Color(0xFF8E1B2E),
  ),
);
