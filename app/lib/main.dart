import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app/app.dart';
import 'app/splash_screen.dart';
import 'app/theme.dart';
import 'core/services.dart';
import 'core/mode/app_side.dart';
import 'core/mode/side_features.dart';
import 'core/platform/desktop.dart';
import 'core/platform/selftest.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'romaji/romaji_engine.dart';
import 'features/readings/mecari/mecari_static.dart';
import 'features/readings/mecari/mecari_widgets.dart';
import 'features/tour/first_run_tour.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DesktopPlatform.init(); // Windows / Linux: SQLite via FFI (no-op on phones)
  // CI smoke test of a packaged desktop build (only when CN_SELFTEST is set; see selftest.dart)
  if (DesktopSelfTest.enabled) await DesktopSelfTest.prepare();
  SplashGate.logoParts = LogoParts.load(); // the intro's logo, read while the preferences load
  // restore the saved theme before the first frame, so even the splash is themed
  try {
    final prefs = await SharedPreferences.getInstance();
    ThemeController.I.restore(prefs);
    // «کشوهای جدا»: which side (Persian speaker ↔ Japanese speaker) before the first frame
    registerBuiltInSideFeatures();
    await AppSideController.I.load(prefs);
    // the first-run tour, once (not in the packaged-desktop smoke test, which expects Home)
    FirstRunTour.restore(prefs, skip: DesktopSelfTest.enabled);
    SplashGate.introMode = prefs.getString('intro_mode') ?? 'full';
    SplashGate.introSound = prefs.getBool('intro_sound') ?? false;
  } catch (_) {}
  applySystemBars();

  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Vazirmatn'], await rootBundle.loadString('assets/fonts/OFL-Vazirmatn.txt'));
    yield LicenseEntryWithLineBreaks(['Noto Sans JP'], await rootBundle.loadString('assets/fonts/OFL-NotoSansJP.txt'));
    yield LicenseEntryWithLineBreaks(['Google Mecari', 'pymecari', 'uMecari'],
        '${await rootBundle.loadString('assets/mecari/NOTICE.txt')}\n\n${await rootBundle.loadString('assets/mecari/LICENSE-Apache-2.0.txt')}');
  });
  // Mecari readings (bundled lessons) and the furigana / pitch switches
  unawaited(MecariStatic.load());
  unawaited(MecariPrefs.load());
  // Start-up runs WHILE the intro plays; the splash waits for it (and for its own last frame) before it
  // cross-fades into Home, so neither cuts the other.
  SplashGate.startup = AppServices.init().then((_) {
    // the on-device analyzer warms up in the background so the first romaji line appears quickly
    unawaited(RomajiEngine.instance.warmUp().catchError((Object _) {}));
  });
  runApp(const CrimsonNoirApp());
  DesktopSelfTest.start();
}
