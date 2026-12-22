// Every colour theme the app offers, in the order the pickers show them (grouped by category).
//
// To add a theme: add a `ThemePalette` (see crimson_noir.dart for a hand-made one; palettes_spec.dart
// is generated from THEMES_SPEC.md) with a unique id, its English name, a category and the six base
// colours for light and dark; then add it to [cnThemes]. All other tokens (text tiers, borders,
// AA button text, gradients, audio / copy colours), the Material theme, the pickers and the tests
// follow automatically.
import 'crimson_noir.dart';
import 'palettes_spec.dart';
import 'theme_tokens.dart';

export 'crimson_noir.dart';
export 'palettes_spec.dart';
export 'theme_tokens.dart';

final List<ThemePalette> cnThemes = [
  crimsonNoirPalette,
  // special
  mikuPalette, transPalette, komiPalette, yunoPalette, sunnyPalette, autumnPalette, santoorPalette,
  mangaPalette, yakumoPalette, rainbowPalette, zurkhanehPalette, vangoghPalette, davinciPalette,
  // minimal
  oceanPalette, sagePalette, lavenderPalette, sandPalette,
];

ThemePalette themeById(String? id) => cnThemes.firstWhere((t) => t.id == id, orElse: () => crimsonNoirPalette);
