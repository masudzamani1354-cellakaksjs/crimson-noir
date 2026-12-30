// Desktop self-test of a RELEASE build (CI only; nothing changes unless the variable is set).
//
//   CN_SELFTEST=/path/selftest.log [CN_SELFTEST_SHOTS=/dir] ./crimson_noir
//
// The real app starts as usual (first-launch picker skipped, full intro), and then, through the app's own
// services: waits for Home, runs the on-device engines (VOICEVOX dictionary + voice model downloaded exactly like
// «بسته‌های دانلودی», one sentence synthesised; Mecari model, one analysis), walks a few pages and switches themes
// while recording Flutter's FrameTiming (build / raster ms per frame), takes OS screenshots (Linux: ImageMagick
// `import`, Windows: PowerShell) and exits. Every result line starts with "CN-PROOF" (stdout and the log file).
// Used by .github/workflows/build-desktop.yml to smoke-test the packaged app on several Linux distributions.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/router.dart' show rootNavigatorKey;
import '../../app/splash_screen.dart' show firstRunLocation;
import '../../app/themes/theme_controller.dart';
import '../../audio/asr/tinyasr_ffi.dart' show TinyAsrLib;
import '../../audio/dsp/wav.dart';
import '../../audio/engines/voicevox_device.dart';
import '../../audio/engines/voicevox_ffi.dart' show VvProsody;
import '../../features/readings/mecari/mecari_device.dart';
import '../../features/update/app_update.dart' show AppUpdateGate;
import '../mode/app_side.dart';
import 'desktop.dart';

class DesktopSelfTest {
  DesktopSelfTest._();

  static String? get _log => isDesktop ? Platform.environment['CN_SELFTEST'] : null;
  static bool get enabled => (_log ?? '').isNotEmpty;

  static IOSink? _sink;
  static final Stopwatch _clock = Stopwatch();

  static void proof(String s) {
    final line = 'CN-PROOF [${(_clock.elapsedMilliseconds / 1000).toStringAsFixed(1)}s] $s';
    // ignore: avoid_print
    print(line);
    _sink?.writeln(line);
  }

  /// Before the saved preferences are read (main()): skip the first-launch picker, play the full intro.
  static Future<void> prepare() async {
    if (!enabled) return;
    _clock.start();
    _sink = File(_log!).openWrite(mode: FileMode.append);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hasSelectedTheme', true);
    await prefs.setString('intro_mode', Platform.environment['CN_SELFTEST_INTRO'] ?? 'full');
    proof('selftest start: ${Platform.operatingSystem} ${Platform.operatingSystemVersion} '
        'cpus=${Platform.numberOfProcessors} exe=${Platform.resolvedExecutable}');
    _phase = 'intro';
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  /// After runApp().
  static void start() {
    if (!enabled) return;
    unawaited(_run().catchError((Object e, StackTrace st) {
      proof('selftest FAILED: $e');
    }).whenComplete(() async {
      await _sink?.flush();
      await _sink?.close();
      exit(0);
    }));
  }

  // ---------------------------------------------------------------- frame timing
  static String? _phase;
  static final Map<String, List<FrameTiming>> _frames = {};

  static void _onTimings(List<FrameTiming> ts) {
    final ph = _phase;
    if (ph == null) return;
    (_frames[ph] ??= []).addAll(ts);
  }

  /// One line per phase: frames, average/worst build and raster ms, frames over budget (16.7 ms at 60 Hz) and the
  /// frames that would have been dropped at 60 Hz (a frame whose build+raster span took n budgets hides n-1 vsyncs).
  static String frameSummary(String phase, List<FrameTiming> fs) {
    if (fs.isEmpty) return 'frames $phase: none recorded';
    double ms(Duration d) => d.inMicroseconds / 1000;
    final b = [for (final f in fs) ms(f.buildDuration)];
    final r = [for (final f in fs) ms(f.rasterDuration)];
    final tot = [for (final f in fs) ms(f.totalSpan)];
    const budget = 1000 / 60;
    final over = [for (var i = 0; i < fs.length; i++) if (b[i] > budget || r[i] > budget) i].length;
    final dropped = tot.fold<int>(0, (a, t) => a + math.max(0, (t / budget).ceil() - 1));
    double avg(List<double> l) => l.reduce((a, c) => a + c) / l.length;
    double worst(List<double> l) => l.reduce(math.max);
    String f1(double v) => v.toStringAsFixed(1);
    return 'frames $phase: n=${fs.length} build avg ${f1(avg(b))} worst ${f1(worst(b))} ms · raster avg ${f1(avg(r))} '
        'worst ${f1(worst(r))} ms · over 16.7ms: $over · dropped@60Hz≈$dropped';
  }

  static Future<void> _phaseRun(String name, Future<void> Function() body) async {
    // timings arrive in batches (about once a second in release): flush the previous phase first
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    _phase = name;
    await body();
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    _phase = null;
    proof(frameSummary(name, _frames[name] ?? const []));
  }

  // ---------------------------------------------------------------- screenshots
  static int _shotN = 0;
  static Future<void> shot(String name) async {
    final dir = Platform.environment['CN_SELFTEST_SHOTS'];
    if (dir == null || dir.isEmpty) return;
    Directory(dir).createSync(recursive: true);
    final file = p.join(dir, '${(++_shotN).toString().padLeft(2, '0')}_$name.png');
    try {
      final ProcessResult r;
      if (Platform.isWindows) {
        r = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          [
            'Add-Type -AssemblyName System.Windows.Forms,System.Drawing; ',
            r'$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; ',
            r'$bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height; ',
            r'$g=[System.Drawing.Graphics]::FromImage($bmp); ',
            r'$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size); ',
            "\$bmp.Save('$file',[System.Drawing.Imaging.ImageFormat]::Png)",
          ].join(),
        ]);
      } else {
        r = await Process.run('import', ['-window', 'root', file]);
      }
      proof('shot ${p.basename(file)} exit=${r.exitCode}${r.exitCode == 0 ? '' : ' ${r.stderr}'.trim()}');
    } catch (e) {
      proof('shot ${p.basename(file)} failed: $e');
    }
  }

  // ---------------------------------------------------------------- the run
  static String _location() {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null) return '';
    try {
      return GoRouter.of(ctx).routerDelegate.currentConfiguration.uri.path;
    } catch (_) {
      return '';
    }
  }

  static Future<void> _go(String loc, {String? midShot}) async {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null) return;
    GoRouter.of(ctx).go(loc);
    if (midShot != null) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await shot(midShot);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1800));
  }

  static Future<void> _run() async {
    // 1) intro → Home
    unawaited(Future<void>.delayed(const Duration(milliseconds: 1100), () => shot('intro_mid')));
    final sw = Stopwatch()..start();
    var pickedSide = false, sawUpdate = false;
    while (_location() != '/' && sw.elapsed.inSeconds < 120) {
      if (_location() == '/side-setup' && !pickedSide) {
        // a fresh install opens the first-run side picker (Persian-speaker / Japanese-speaker): answer it the way a
        // user would (Persian-speaker side) so the run reaches Home
        pickedSide = true;
        await shot('side_setup');
        await AppSideController.I.set(AppSide.fa);
        final ctx = rootNavigatorKey.currentContext;
        if (ctx != null && ctx.mounted) GoRouter.of(ctx).go('/');
        proof('first-run side picker shown; picked the Persian-speaker side');
      }
      if (_location() == '/update' && !sawUpdate) {
        // a branch build's commit is not the server's latest (main), so the desktop update card opens at launch:
        // record it, then put it off for this session the way a user would («later») and go on to Home
        sawUpdate = true;
        await shot('update_card');
        proof('update card shown (server ${AppUpdateGate.pending?.info.commit ?? '?'}); put off for this run');
        AppUpdateGate.deferred = true;
        final ctx = rootNavigatorKey.currentContext;
        if (ctx != null && ctx.mounted) GoRouter.of(ctx).go(firstRunLocation());
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final home = _location() == '/';
    proof(home ? 'home reached after ${sw.elapsedMilliseconds} ms' : 'home NOT reached after 120 s (at "${_location()}")');
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    _phase = null;
    proof(frameSummary('intro', _frames['intro'] ?? const []));
    await shot('home');

    // 2) engines, through the app's own services
    final vv = VoicevoxDevice.instance;
    try {
      proof('voicevox shipped=${await vv.shipped()} world=${await vv.worldShipped()}');
      if (await vv.shipped()) {
        if (!await vv.dictInstalled()) await vv.downloadDict((_) {});
        if (!(await vv.installedModels()).contains('0.vvm')) {
          await vv.download('0.vvm', 'https://github.com/VOICEVOX/voicevox_vvm/releases/download/0.17.1/{vvm}', (_) {});
        }
        final t = Stopwatch()..start();
        await vv.preload('0.vvm', style: 3);
        final load = t.elapsedMilliseconds;
        t.reset();
        final r = await vv.tts('今日はとてもいい天気ですね。', 3, '0.vvm', const VvProsody());
        final pcm = decodeWav(r.wav);
        proof('voicevox tts ok: ${r.wav.length} bytes, ${pcm.sampleRate} Hz, ${pcm.seconds.toStringAsFixed(2)} s, '
            'rms=${rms(pcm.samples).toStringAsFixed(3)}, moras=${r.moras.length} [${r.moras.map((m) => m.$1).join()}], '
            'load=${load}ms synth=${t.elapsedMilliseconds}ms');
      }
    } catch (e) {
      proof('voicevox tts FAILED: $e (lastError ${vv.lastError})');
    }
    try {
      final md = MecariDevice.instance;
      if (!await md.store.installed()) await md.store.download((_) {});
      md.reset();
      final a = await md.analyze('橋を渡って東京に行きました。');
      proof('mecari shipped=${await md.shipped()} analysis='
          '${a == null ? 'null' : jsonEncode([for (final tk in a.tokens) '${tk.surface}:${tk.reading}'])}');
    } catch (e) {
      proof('mecari FAILED: $e');
    }
    // TinyASR (Linux microphone): the bundled library loads on this system (glibc floor) and speaks API version 10
    if (Platform.isLinux) {
      final path = TinyAsrLib.defaultPath();
      try {
        if (!TinyAsrLib.bundled(path)) {
          proof('tinyasr FAILED: not bundled ($path)');
        } else {
          final l = TinyAsrLib.open(path);
          proof('tinyasr ok: version ${l.version} from $path');
        }
      } catch (e) {
        proof('tinyasr FAILED: $e');
      }
    }

    // 3) page transitions (one mid-transition screenshot)
    await _phaseRun('transitions', () async {
      await _go('/academy', midShot: 'transition_mid');
      await _go('/academy/hiragana');
      await _go('/dictionary');
      await _go('/translator');
      await _go('/');
    });
    await _go('/academy/practice?char=%E3%81%82');
    await shot('stroke_practice');
    await _go('/');

    // 4) themes (light and dark), one mid-switch screenshot
    const themes = [('miku', false), ('santoor', true), ('sunny', false), ('crimson_noir', true)];
    await _phaseRun('theme_switch', () async {
      var first = true;
      for (final (id, dark) in themes) {
        await ThemeController.I.setDark(dark);
        await ThemeController.I.select(id);
        if (first) {
          first = false;
          await Future<void>.delayed(const Duration(milliseconds: 90));
          await shot('theme_switch_mid');
        }
        await Future<void>.delayed(const Duration(milliseconds: 1600));
        await shot('themes_${id}_${dark ? 'dark' : 'light'}');
      }
    });
    proof('selftest done');
  }
}
