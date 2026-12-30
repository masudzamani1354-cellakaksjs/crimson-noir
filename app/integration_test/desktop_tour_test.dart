// Desktop tour (Windows / Linux CI): runs the REAL app (main()) in a real desktop window, walks the main screens,
// and saves a screenshot of each — an OS screen capture (Linux: ImageMagick `import -window root` under Xvfb;
// Windows: PowerShell CopyFromScreen) plus the app's own frame (Flutter layer → PNG) as a fallback.
// It also runs the on-device engines through the app's own services (VOICEVOX dictionary + a voice model
// downloaded exactly like «بسته‌های دانلودی» does, the Mecari model likewise) and logs proof lines starting
// with "CN-PROOF". Nothing is faked: translations go to the real server; without an access token
// (CN_ACCESS_TOKEN) the translator shows the server's real «unauthorized» answer.
//
//   CN_SHOTS_DIR=… flutter test integration_test/desktop_tour_test.dart -d linux|windows
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/splash_screen.dart';
import 'package:crimson_noir/app/themes/theme_controller.dart';
import 'package:crimson_noir/audio/engines/voicevox_device.dart';
import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/dsp/wav.dart';
import 'package:crimson_noir/core/platform/selftest.dart' show DesktopSelfTest;
import 'package:crimson_noir/core/storage/settings_store.dart';
import 'package:crimson_noir/features/academy/stroke_engine.dart' show kvgSize;
import 'package:crimson_noir/features/academy/stroke_widgets.dart';
import 'package:crimson_noir/features/readings/mecari/mecari_device.dart';
import 'package:crimson_noir/main.dart' as app;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show SystemMouseCursors;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const _serverUrl = 'https://crimson-noir-api.crimson-noir.workers.dev';

void proof(String s) {
  // ignore: avoid_print
  print('CN-PROOF $s');
}

final String _os = Platform.isWindows ? 'windows' : 'linux';
final Directory _dir = Directory(Platform.environment['CN_SHOTS_DIR'] ?? p.join(Directory.systemTemp.path, 'cn_desktop_shots'))
  ..createSync(recursive: true);

Future<void> _wait(WidgetTester t, int ms) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 50));
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

int _n = 0;
Future<void> _shot(WidgetTester t, String name) async {
  await _wait(t, 1500 * _slow); // Xvfb shows a frame late: give the screen time to catch up
  final base = '${(++_n).toString().padLeft(2, '0')}_${_os}_$name';
  // 1) the OS screen (shows the real window, title bar included)
  final screen = p.join(_dir.path, '$base.png');
  try {
    final ProcessResult r;
    if (Platform.isWindows) {
      r = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        'Add-Type -AssemblyName System.Windows.Forms,System.Drawing; '
            r'$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; '
            r'$bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height; '
            r'$g=[System.Drawing.Graphics]::FromImage($bmp); '
            r'$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size); '
            "\$bmp.Save('$screen',[System.Drawing.Imaging.ImageFormat]::Png)",
      ]);
    } else {
      r = await Process.run('import', ['-window', 'root', screen]);
    }
    proof('shot $base.png exit=${r.exitCode} ${r.stderr}'.trim());
  } catch (e) {
    proof('shot $base.png failed: $e');
  }
  // 2) the app's own last frame (independent of the desktop session)
  try {
    final view = t.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final size = view.size;
    final img = await layer.toImage(Offset.zero & size, pixelRatio: view.flutterView.devicePixelRatio);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File(p.join(_dir.path, 'app_$base.png')).writeAsBytesSync(bytes!.buffer.asUint8List());
  } catch (e) {
    proof('frame $base failed: $e');
  }
}

GoRouter get _router => GoRouter.of(rootNavigatorKey.currentContext!);

/// Linux CI draws with software GL (Xvfb, llvmpipe) in a debug build: a few frames a second, so screens need longer.
final int _slow = Platform.isLinux ? 3 : 1;

/// Waits up to [seconds] for [f] to find something; true when it did.
Future<bool> _waitFor(WidgetTester t, Finder f, {int seconds = 30}) async {
  final sw = Stopwatch()..start();
  while (f.evaluate().isEmpty && sw.elapsed.inSeconds < seconds) {
    await _wait(t, 250);
  }
  return f.evaluate().isNotEmpty;
}

Future<void> _go(WidgetTester t, String loc) async {
  _router.go(loc);
  await _wait(t, 1200 * _slow);
}

Future<void> _translate(WidgetTester t, String text, String name) async {
  await _go(t, '/translator');
  final input = find.byKey(const Key('translator-input'));
  if (!await _waitFor(t, input)) {
    await _go(t, '/translator'); // once more (a late route change can replace it)
    if (!await _waitFor(t, input)) {
      proof('translator: input not shown after 60 s (screenshot shows what is on screen instead)');
      await _shot(t, name);
      return;
    }
  }
  await t.enterText(input, text);
  await _wait(t, 400);
  // the second enterText on a live desktop app can leave the old text: set the field's controller directly then
  final field = t.widget<TextField>(find.descendant(of: input, matching: find.byType(TextField), matchRoot: true).first);
  if (field.controller != null && field.controller!.text != text) {
    field.controller!.text = text;
    await _wait(t, 400);
  }
  proof('translator input now: ${field.controller?.text == text ? 'the tour text' : 'NOT the tour text'}');
  await t.tap(find.byKey(const Key('translate-button')));
  // the real server answers (or the real error appears); wait for it
  for (var i = 0; i < 60; i++) {
    await _wait(t, 500);
    if (find.text('ترجمه‌ی فارسی').evaluate().isNotEmpty || find.text('متن اصلی').evaluate().isNotEmpty) break;
    if (find.byType(ErrorWidget).evaluate().isNotEmpty) break;
  }
  await _shot(t, name);
}

// ------------------------------------------------------------------ frame timing (FrameTiming from the engine)
// The tour is a DEBUG build (JIT, assertions) on a runner WITHOUT a GPU (Linux: Xvfb + llvmpipe software GL;
// Windows: the runner's WARP/basic display adapter), so these numbers are a worst case: a release build on a real
// GPU is far faster. They are recorded to catch an animation that is broken or pathologically slow.
String? _phase;
final Map<String, List<FrameTiming>> _frames = {};
final List<String> _failures = [];

void _phaseStart(String name) => _phase = name;
Future<void> _phaseEnd(WidgetTester t) async {
  final name = _phase;
  await _wait(t, 1200); // timings arrive in batches
  _phase = null;
  if (name != null) proof(DesktopSelfTest.frameSummary(name, _frames[name] ?? const []));
}

/// The app's own frame RIGHT NOW (no settling wait): used mid-animation, to see that effects really draw.
Future<void> _frame(WidgetTester t, String name) async {
  try {
    final view = t.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final img = await layer.toImage(Offset.zero & view.size, pixelRatio: view.flutterView.devicePixelRatio);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File(p.join(_dir.path, 'mid_${_os}_$name.png')).writeAsBytesSync(bytes!.buffer.asUint8List());
    proof('mid-animation frame mid_${_os}_$name.png');
  } catch (e) {
    proof('mid-animation frame $name failed: $e');
  }
}

void _check(bool ok, String what) {
  proof('${ok ? 'PASS' : 'FAIL'} $what');
  if (!ok) _failures.add(what);
}

// ------------------------------------------------------------------ stroke practice with a real mouse
PracticeCanvas _canvas() => find.byType(PracticeCanvas).evaluate().first.widget as PracticeCanvas;

/// Draws [strokes] (KanjiVG units) on the practice canvas with mouse drags: left button down, moves every ~16 ms,
/// up — the same pointer events a real mouse sends.
Future<void> _mouseDraw(WidgetTester t, List<List<Offset>> strokes) async {
  final paint = find.byKey(const Key('practice-paint'));
  final origin = t.getTopLeft(paint);
  final k = t.getSize(paint).width / kvgSize;
  for (final s in strokes) {
    final g = await t.startGesture(origin + s.first * k, kind: PointerDeviceKind.mouse, buttons: kPrimaryMouseButton);
    for (final pt in s.skip(1)) {
      await g.moveTo(origin + pt * k);
      await t.pump(const Duration(milliseconds: 16));
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    await g.up();
    await _wait(t, 150);
  }
}

Future<void> _pressCheck(WidgetTester t) async {
  final b = find.byKey(const Key('practice-check'));
  await t.ensureVisible(b);
  await t.tap(b, kind: PointerDeviceKind.mouse);
  await _wait(t, 1500 * _slow);
}

Future<void> _strokeTour(WidgetTester t) async {
  _phaseStart('transition_to_practice');
  await _go(t, '/academy/practice?char=%E3%81%82');
  await _phaseEnd(t);
  if (!await _waitFor(t, find.byKey(const Key('practice-paint')))) {
    _check(false, 'stroke practice canvas shown');
    await _shot(t, 'stroke_practice');
    return;
  }
  final tpl = _canvas().template.polylines;
  proof('stroke practice あ: template ${tpl.length} strokes');
  await _shot(t, 'stroke_practice'); // before (empty canvas)

  // hover (the test mouse's first use: added here, removed after): the precise cursor, no stroke
  {
    final c = t.getCenter(find.byKey(const Key('practice-paint')));
    final hover = await t.createGesture(kind: PointerDeviceKind.mouse);
    await hover.addPointer(location: c - const Offset(40, 40));
    await hover.moveTo(c);
    await _wait(t, 300);
    final cursor = RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1); // a test mouse is device 1 (TestPointer)
    _check(cursor == SystemMouseCursors.precise, 'mouse hover over the canvas shows the precise cursor (got $cursor)');
    _check(_canvas().strokes.isEmpty, 'hover draws nothing');
    await hover.removePointer();
    await _wait(t, 200);
  }

  // stroke-order demo animation (mid-animation frame + timing)
  final demo = find.byKey(const Key('practice-demo'));
  if (demo.evaluate().isNotEmpty) {
    _phaseStart('stroke_demo');
    await t.tap(demo, kind: PointerDeviceKind.mouse);
    await _wait(t, 900 * _slow);
    await _frame(t, 'stroke_demo');
    await _wait(t, 3000 * _slow);
    await _phaseEnd(t);
    final close = find.byKey(const Key('practice-demo-close'));
    if (close.evaluate().isNotEmpty) await t.tap(close, kind: PointerDeviceKind.mouse);
    await _wait(t, 800 * _slow);
  }

  final paint = find.byKey(const Key('practice-paint'));
  final center = t.getCenter(paint);
  // right-click drag: no stroke
  final rc = await t.startGesture(center, kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
  await rc.moveTo(center + const Offset(60, 30));
  await t.pump(const Duration(milliseconds: 16));
  await rc.up();
  await _wait(t, 300);
  _check(_canvas().strokes.isEmpty, 'right-click drag draws no stroke');
  // scroll wheel over the canvas: no stroke, no error
  t.binding.handlePointerEvent(PointerScrollEvent(position: center, scrollDelta: const Offset(0, 120), kind: PointerDeviceKind.mouse));
  await _wait(t, 300);
  _check(_canvas().strokes.isEmpty, 'scroll wheel over the canvas draws no stroke');

  // あ drawn correctly with the mouse
  _phaseStart('mouse_drag');
  await _mouseDraw(t, tpl);
  await _phaseEnd(t);
  _check(_canvas().strokes.length == tpl.length, 'mouse drew ${_canvas().strokes.length}/${tpl.length} strokes');
  await _shot(t, 'stroke_mouse_drawn');
  await _pressCheck(t);
  final good = _canvas().report;
  proof('stroke check (correct あ): score=${good?.score} passed=${good?.passed} count=${good?.countOk} order=${good?.orderOk} '
      'direction=${good?.directionOk} shape=${good?.shapeOk}');
  _check(good != null && good.passed && good.score >= 80, 'correct あ by mouse passes with score ≥ 80 (score ${good?.score})');
  await _shot(t, 'stroke_mouse_correct_result');

  // again, drawn wrongly: strokes in reverse order and each one backwards
  final again = find.byKey(const Key('practice-clear'));
  await t.ensureVisible(again);
  await t.tap(again, kind: PointerDeviceKind.mouse);
  await _wait(t, 800 * _slow);
  _check(_canvas().strokes.isEmpty && _canvas().report == null, '«دوباره» clears the canvas');
  await _mouseDraw(t, [for (final s in tpl.reversed) s.reversed.toList()]);
  await _pressCheck(t);
  final bad = _canvas().report;
  proof('stroke check (wrong あ: reversed order and direction): score=${bad?.score} passed=${bad?.passed} '
      'order=${bad?.orderOk} direction=${bad?.directionOk}');
  _check(bad != null && !bad.passed && bad.score < (good?.score ?? 101), 'wrong あ by mouse is not passed and scores lower (score ${bad?.score})');
  await _shot(t, 'stroke_mouse_wrong_result');
}

Future<void> _themeTour(WidgetTester t) async {
  await _go(t, '/');
  const themes = [('miku', false), ('santoor', true), ('sunny', false), ('crimson_noir', true)];
  var first = true;
  for (final (id, dark) in themes) {
    _phaseStart('theme_switch_$id');
    await ThemeController.I.setDark(dark);
    await ThemeController.I.select(id);
    if (first) {
      first = false;
      await t.pump(const Duration(milliseconds: 60));
      await _frame(t, 'theme_switch');
    }
    await _wait(t, 1500 * _slow);
    await _phaseEnd(t);
    await _shot(t, 'themes_${id}_${dark ? 'dark' : 'light'}');
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  SchedulerBinding.instance.addTimingsCallback((ts) {
    final ph = _phase;
    if (ph != null) (_frames[ph] ??= []).addAll(ts);
  });

  testWidgets('desktop tour', (t) async {
    // first-run choices already made (the theme picker is its own screenshot below), real server URL
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hasSelectedTheme', true);
    await prefs.setBool('tour.done.v1', true); // the first-run tour has its own test (tour_test.dart)
    await prefs.setString('intro_mode', 'short');
    await prefs.setString('base_url', Platform.environment['CN_BASE_URL'] ?? _serverUrl);
    final token = Platform.environment['CN_ACCESS_TOKEN'] ?? '';
    if (token.isNotEmpty) await const SecureSecretStore().write('access_token', token);
    proof('os=${Platform.operatingSystem} ${Platform.operatingSystemVersion} cpus=${Platform.numberOfProcessors} token=${token.isNotEmpty}');

    // engines first (downloads), so the voice screen can show a real test
    final vv = VoicevoxDevice.instance;
    proof('voicevox shipped=${await vv.shipped()} world=${await vv.worldShipped()}');
    if (await vv.shipped()) try {
      if (!await vv.dictInstalled()) await vv.downloadDict((_) {});
      if (!(await vv.installedModels()).contains('0.vvm')) {
        await vv.download('0.vvm', 'https://github.com/VOICEVOX/voicevox_vvm/releases/download/0.17.1/{vvm}', (_) {});
      }
      final sw = Stopwatch()..start();
      await vv.preload('0.vvm', style: 3);
      final load = sw.elapsedMilliseconds;
      sw.reset();
      final r = await vv.tts('今日はとてもいい天気ですね。', 3, '0.vvm', const VvProsody());
      final pcm = decodeWav(r.wav);
      File(p.join(_dir.path, 'tts_${_os}_voicevox.wav')).writeAsBytesSync(r.wav);
      proof('voicevox tts ok: ${r.wav.length} bytes, ${pcm.sampleRate} Hz, ${pcm.seconds.toStringAsFixed(2)} s, '
          'rms=${rms(pcm.samples).toStringAsFixed(3)}, moras=${r.moras.length} [${r.moras.map((m) => m.$1).join()}], '
          'load=${load}ms synth=${sw.elapsedMilliseconds}ms');
    } catch (e) {
      proof('voicevox tts FAILED: $e (lastError ${vv.lastError})');
    }
    if (await MecariDevice.instance.shipped()) try {
      final md = MecariDevice.instance;
      if (!await md.store.installed()) await md.store.download((_) {});
      md.reset();
      final a = await md.analyze('橋を渡って東京に行きました。');
      proof('mecari shipped=${await md.shipped()} analysis=${a == null ? 'null' : jsonEncode([for (final tk in a.tokens) '${tk.surface}:${tk.reading}'])}');
    } catch (e) {
      proof('mecari FAILED: $e');
    }

    _phaseStart('intro');
    app.main();
    await _wait(t, 1200);
    await _frame(t, 'intro'); // the intro mid-animation
    await _wait(t, 1800);
    // intro + start-up: the splash leaves by itself (on slow software GL it takes longer); the tour starts only
    // after it, so the splash's own hand-over to Home cannot replace a screen the tour opened
    final introSw = Stopwatch()..start();
    while (find.byType(SplashScreen).evaluate().isNotEmpty && introSw.elapsed.inSeconds < 120) {
      await _wait(t, 250);
    }
    proof('intro left after ${introSw.elapsedMilliseconds + 3000} ms${find.byType(SplashScreen).evaluate().isNotEmpty ? ' (STILL SHOWN after 120 s)' : ''}');
    await _phaseEnd(t);
    await _wait(t, 2000 * _slow);
    await _shot(t, 'home');
    await _translate(t, 'سلام! امروز هوا خیلی خوبه، بریم بیرون قدم بزنیم؟', 'translator_fa_to_ja');
    await _translate(t, '今日はとてもいい天気ですね。散歩に行きませんか？', 'translator_ja_to_fa');
    _phaseStart('transition_to_academy');
    _router.go('/academy');
    await _wait(t, 120);
    await _frame(t, 'page_transition'); // mid-transition (fade + rise, 380 ms)
    await _wait(t, 1080 * _slow);
    await _phaseEnd(t);
    await _shot(t, 'academy');
    _phaseStart('transition_to_hiragana');
    await _go(t, '/academy/hiragana');
    await _phaseEnd(t);
    await _shot(t, 'academy_hiragana');
    await _strokeTour(t);
    await _go(t, '/dictionary');
    // the offline dictionary is unpacked on first open (dict.sqlite.gz): wait for the search box
    final search = find.byKey(const Key('dict-search'));
    final sw = Stopwatch()..start();
    while (search.evaluate().isEmpty && sw.elapsed.inSeconds < 90) {
      await _wait(t, 500);
    }
    if (search.evaluate().isNotEmpty) {
      proof('dictionary ready after ${sw.elapsedMilliseconds} ms');
      await t.enterText(search, '猫');
      await _wait(t, 2500 * _slow);
    } else {
      proof('dictionary: search box not shown after 90 s (screenshot shows what is on screen instead)');
    }
    await _shot(t, 'dictionary');
    await _go(t, '/');
    _router.push('/settings');
    await _wait(t, 3000 * _slow);
    await _shot(t, 'settings');
    _router.pop();
    _router.push('/voice');
    await _wait(t, 2500 * _slow);
    final testBtn = find.text('آزمایش موتور');
    if (testBtn.evaluate().isNotEmpty) {
      await t.ensureVisible(testBtn);
      await t.tap(testBtn);
      for (var i = 0; i < 80 && find.textContaining('کار می‌کند').evaluate().isEmpty; i++) {
        await _wait(t, 500);
      }
      final ok = find.textContaining('کار می‌کند');
      proof('voice screen engine test: ${ok.evaluate().isNotEmpty ? (ok.evaluate().first.widget as Text).data : 'no result text'}');
    } else {
      proof('voice screen: no engine test button (engine not shipped in this build)');
    }
    await _shot(t, 'voice_settings');
    _router.pop();
    _router.push('/packs');
    await _wait(t, 2000 * _slow);
    await _shot(t, 'packs');
    _router.pop();
    _router.push('/theme-setup');
    await _wait(t, 2000 * _slow);
    await _shot(t, 'theme_picker');
    _router.pop();
    await _wait(t, 800);
    await _themeTour(t);
    _router.push('/conversation');
    await _wait(t, 2000 * _slow);
    await _shot(t, 'conversation');
    _router.pop();
    await _wait(t, 500);
    if (kDebugMode) proof('tour done: $_n screens in ${_dir.path}');
    proof(_failures.isEmpty ? 'tour checks: all passed' : 'tour checks FAILED: ${_failures.join(' | ')}');
    expect(_failures, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 20)));
}
