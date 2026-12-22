import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'registry.dart';

/// The active theme + dark mode. Widgets read it through CN.* (lib/app/theme.dart); CrimsonNoirApp
/// listens, animates ThemeData and rebuilds the tree, so a switch is live on every open page.
class ThemeController extends ChangeNotifier {
  ThemeController._();
  static final ThemeController I = ThemeController._();

  static const keyTheme = 'theme_id';
  static const keyDark = 'theme_dark';
  static const keySelected = 'hasSelectedTheme';

  ThemePalette _palette = crimsonNoirPalette;
  bool _dark = true;
  bool _hasSelected = true;

  ThemePalette get palette => _palette;
  bool get dark => _dark;
  ThemeTokens get tokens => _palette.tokens(_dark);

  /// False until the user pressed «شروع» on the first-launch picker.
  bool get hasSelectedTheme => _hasSelected;

  /// Restore the saved choice before the first frame (so the splash is already themed).
  void restore(SharedPreferences p) {
    _palette = themeById(p.getString(keyTheme));
    _dark = p.getBool(keyDark) ?? true;
    _hasSelected = p.getBool(keySelected) ?? false;
  }

  Future<void> _save({bool selected = false}) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(keyTheme, _palette.id);
      await p.setBool(keyDark, _dark);
      if (selected) await p.setBool(keySelected, true);
    } catch (_) {}
  }

  /// Called right before the colours change (the app snapshots the old frame to cross-fade).
  VoidCallback? beforeChange;

  /// Switch the theme live (and remember it).
  Future<void> select(String id) async {
    final next = themeById(id);
    if (next.id != _palette.id) {
      beforeChange?.call();
      _palette = next;
      notifyListeners();
    }
    await _save();
  }

  Future<void> setDark(bool v) async {
    if (v != _dark) {
      beforeChange?.call();
      _dark = v;
      notifyListeners();
    }
    await _save();
  }

  /// «شروع» on the first-launch picker.
  Future<void> confirmFirstChoice() async {
    _hasSelected = true;
    await _save(selected: true);
    notifyListeners();
  }

  @visibleForTesting
  void debugReset({ThemePalette? palette, bool dark = true, bool hasSelected = true}) {
    _palette = palette ?? crimsonNoirPalette;
    _dark = dark;
    _hasSelected = hasSelected;
    notifyListeners();
  }
}
