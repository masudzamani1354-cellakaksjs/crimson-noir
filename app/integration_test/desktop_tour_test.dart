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
import 'package:crimson_noir/audio/engines/voicevox_device.dart';
import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/dsp/wav.dart';
import 'package:crimson_noir/core/storage/settings_store.dart';
import 'package:crimson_noir/features/readings/mecari/mecari_device.dart';
import 'package:crimson_noir/main.dart' as app;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('desktop tour', (t) async {
    // first-run choices already made (the theme picker is its own screenshot below), real server URL
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hasSelectedTheme', true);
    await prefs.setString('intro_mode', 'short');
    await prefs.setString('base_url', Platform.environment['CN_BASE_URL'] ?? _serverUrl);
    final token = Platform.environment['CN_ACCESS_TOKEN'] ?? '';
    if (token.isNotEmpty) await const SecureSecretStore().write('access_token', token);
    proof('os=${Platform.operatingSystem} ${Platform.operatingSystemVersion} cpus=${Platform.numberOfProcessors} token=${token.isNotEmpty}');

    // engines first (downloads), so the voice screen can show a real test
    final vv = VoicevoxDevice.instance;
    proof('voicevox shipped=${await vv.shipped()} world=${await vv.worldShipped()}');
    try {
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
    try {
      final md = MecariDevice.instance;
      if (!await md.store.installed()) await md.store.download((_) {});
      md.reset();
      final a = await md.analyze('橋を渡って東京に行きました。');
      proof('mecari shipped=${await md.shipped()} analysis=${a == null ? 'null' : jsonEncode([for (final tk in a.tokens) '${tk.surface}:${tk.reading}'])}');
    } catch (e) {
      proof('mecari FAILED: $e');
    }

    app.main();
    await _wait(t, 3000);
    // intro + start-up: the splash leaves by itself (on slow software GL it takes longer); the tour starts only
    // after it, so the splash's own hand-over to Home cannot replace a screen the tour opened
    final introSw = Stopwatch()..start();
    while (find.byType(SplashScreen).evaluate().isNotEmpty && introSw.elapsed.inSeconds < 120) {
      await _wait(t, 250);
    }
    proof('intro left after ${introSw.elapsedMilliseconds + 3000} ms${find.byType(SplashScreen).evaluate().isNotEmpty ? ' (STILL SHOWN after 120 s)' : ''}');
    await _wait(t, 2000 * _slow);
    await _shot(t, 'home');
    await _translate(t, 'سلام! امروز هوا خیلی خوبه، بریم بیرون قدم بزنیم؟', 'translator_fa_to_ja');
    await _translate(t, '今日はとてもいい天気ですね。散歩に行きませんか？', 'translator_ja_to_fa');
    await _go(t, '/academy');
    await _shot(t, 'academy');
    await _go(t, '/academy/hiragana');
    await _shot(t, 'academy_hiragana');
    await _go(t, '/academy/practice?char=%E3%81%82');
    await _shot(t, 'stroke_practice');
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
    _router.push('/conversation');
    await _wait(t, 2000 * _slow);
    await _shot(t, 'conversation');
    _router.pop();
    await _wait(t, 500);
    if (kDebugMode) proof('tour done: $_n screens in ${_dir.path}');
  }, timeout: const Timeout(Duration(minutes: 20)));
}
