// Performance tour (CI, profile mode): runs the REAL app (main()) and walks every screen the router knows — the
// fixed scenarios below (intro, tab switches, page transitions, typing, dictionary search + entry, academy grids,
// kana/kanji stroke drawing, long lists, theme switches) and then every other parameter-free route it finds, so a
// screen added later is measured without touching this file. Each scenario is a segment; the engine's own
// FrameTiming records (build = UI thread, raster = raster thread) are grouped per segment and reduced to
// avg / p90 / p99 / worst and the share of frames over the 16.7 ms budget, together with the process RSS.
//
//   flutter drive --profile -d <device> --driver=test_driver/perf_driver.dart --target=integration_test/perf_tour_test.dart
//
// The driver writes the report (binding.reportData) to $CN_PERF_OUT (default build/perf_report.json); every segment
// is also printed as one "CN-PERF {json}" line, so a run that dies half-way still leaves its numbers in the log.
// CI runners have no GPU (Android emulator: SwiftShader; Linux: Xvfb + llvmpipe): raster numbers are relative only.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FrameTiming, FramePhase;

import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/splash_screen.dart';
import 'package:crimson_noir/app/themes/registry.dart';
import 'package:crimson_noir/app/themes/theme_controller.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/storage/settings_store.dart';
import 'package:crimson_noir/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _serverUrl = 'https://crimson-noir-api.crimson-noir.workers.dev';
const _budgetUs = 16667;

void _log(String s) {
  // ignore: avoid_print
  print(s);
}

class _Frame {
  _Frame(FrameTiming f, this.arrivalSeg)
    : start = f.timestampInMicroseconds(FramePhase.buildStart),
      build = f.buildDuration.inMicroseconds,
      raster = f.rasterDuration.inMicroseconds,
      total = f.totalSpan.inMicroseconds;
  final int start, build, raster, total;
  final String? arrivalSeg;
}

class _Seg {
  _Seg(this.name) : t0 = Timeline.now, rss0 = ProcessInfo.currentRss, asked0 = _appFrames;
  final String name;
  final int t0;
  final int rss0;
  final int asked0;
  int asked1 = -1;
  int t1 = 0;
  int rss1 = 0;
  final List<_Frame> frames = [];
  String note = '';
}

class _Recorder {
  final List<_Frame> all = [];
  final List<_Seg> segs = [];
  _Seg? cur;
  int maxRss = 0;

  void attach() => SchedulerBinding.instance.addTimingsCallback(_onTimings);
  void detach() => SchedulerBinding.instance.removeTimingsCallback(_onTimings);

  void _onTimings(List<FrameTiming> ts) {
    for (final f in ts) {
      all.add(_Frame(f, cur?.name));
    }
    maxRss = math.max(maxRss, ProcessInfo.currentRss);
  }

  void begin(String name) {
    cur = _Seg(name);
    segs.add(cur!);
  }

  void end() {
    final s = cur;
    if (s == null) return;
    s.t1 = Timeline.now;
    s.asked1 = _appFrames;
    s.rss1 = ProcessInfo.currentRss;
    maxRss = math.max(maxRss, s.rss1);
    cur = null;
  }

  /// Frames belong to the segment whose [t0, t1] holds their build start (engine and Dart share the monotonic
  /// clock on Android/Linux/Windows). If the clocks turn out not to match, frames are grouped by when their
  /// timing report arrived instead (reports come in batches, so a segment then also holds a few trailing frames).
  bool assign() {
    var matched = 0;
    for (final f in all) {
      for (final s in segs) {
        if (f.start >= s.t0 && f.start <= s.t1) {
          s.frames.add(f);
          matched++;
          break;
        }
      }
    }
    if (all.isNotEmpty && matched < all.length * 0.3) {
      for (final s in segs) {
        s.frames.clear();
      }
      for (final f in all) {
        for (final s in segs) {
          if (s.name == f.arrivalSeg) s.frames.add(f);
        }
      }
      return false;
    }
    return true;
  }
}

double _pct(List<int> sorted, double q) {
  if (sorted.isEmpty) return 0;
  final i = ((sorted.length - 1) * q).round();
  return sorted[i] / 1000.0;
}

Map<String, Object?> _stats(_Seg s) {
  final b = [for (final f in s.frames) f.build]..sort();
  final r = [for (final f in s.frames) f.raster]..sort();
  final tot = [for (final f in s.frames) f.total]..sort();
  double avg(List<int> l) => l.isEmpty ? 0 : l.reduce((a, c) => a + c) / l.length / 1000.0;
  double r2(double v) => (v * 100).roundToDouble() / 100;
  final n = s.frames.length;
  final overB = s.frames.where((f) => f.build > _budgetUs).length;
  final overR = s.frames.where((f) => f.raster > _budgetUs).length;
  final janky = s.frames.where((f) => f.build > _budgetUs || f.raster > _budgetUs).length;
  final wallMs = (s.t1 - s.t0) / 1000.0;
  return {
    'name': s.name,
    'frames': n,
    'wall_ms': r2(wallMs),
    'fps': wallMs > 0 ? r2(n * 1000 / wallMs) : 0,
    'build_avg': r2(avg(b)),
    'build_p50': r2(_pct(b, 0.5)),
    'build_p90': r2(_pct(b, 0.9)),
    'build_p99': r2(_pct(b, 0.99)),
    'build_max': r2(b.isEmpty ? 0 : b.last / 1000.0),
    'raster_avg': r2(avg(r)),
    'raster_p90': r2(_pct(r, 0.9)),
    'raster_p99': r2(_pct(r, 0.99)),
    'raster_max': r2(r.isEmpty ? 0 : r.last / 1000.0),
    'total_p90': r2(_pct(tot, 0.9)),
    'over_build_pct': n == 0 ? 0 : r2(100 * overB / n),
    'over_raster_pct': n == 0 ? 0 : r2(100 * overR / n),
    'janky_pct': n == 0 ? 0 : r2(100 * janky / n),
    if (s.asked0 >= 0 && s.asked1 >= 0) 'app_frames': s.asked1 - s.asked0,
    'rss_start_mb': r2(s.rss0 / 1048576),
    'rss_end_mb': r2(s.rss1 / 1048576),
    if (s.note.isNotEmpty) 'note': s.note,
  };
}

/// The test binding asks the engine for a new frame after every frame it draws (LiveTestWidgetsFlutterBinding
/// ._handleDrawFrame calls platformDispatcher.scheduleFrame() unconditionally in fullyLive), so FrameTiming counts
/// the binding's own frames too: an untouched screen shows 60+ frames a second (Windows 52867003819: «idle
/// notifications» 128 frames in 2 s, raster 2 ms = the same scene drawn again). What the app itself asks for goes
/// through SchedulerBinding.scheduleFrame / scheduleForcedFrame (tickers, setState, markNeedsPaint): those are
/// counted here, at most once per frame, as `app_frames`.
///
/// A frame nobody asked for is not drawn at all (skipped begin/draw pair, so the binding does not ask again): the
/// tour then renders like the real app, and the emulator's software GPU (SwiftShader, 3 cores) is no longer kept
/// busy redrawing still screens at 60 fps — the guest stalled ("device is not responding", adb offline) at a
/// different screen in every run since 12-28 (52867003819: dialogues at 154 s; 52871364591: stroke_hiragana at
/// 103 s) while the app itself kept drawing and was never killed.
class _PerfBinding extends IntegrationTestWidgetsFlutterBinding {
  int appFrames = 0;
  bool _asked = false;
  bool _skip = false;

  void _count() {
    if (_asked) return;
    _asked = true;
    appFrames++;
  }

  @override
  void scheduleFrame() {
    _count();
    super.scheduleFrame();
  }

  @override
  void scheduleForcedFrame() {
    _count();
    super.scheduleForcedFrame();
  }

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    _skip = framePolicy == LiveTestWidgetsFlutterBindingFramePolicy.fullyLive && !_asked;
    _asked = false;
    if (_skip) return;
    super.handleBeginFrame(rawTimeStamp);
  }

  @override
  void handleDrawFrame() {
    if (_skip) {
      _skip = false;
      return;
    }
    super.handleDrawFrame();
  }
}

int get _appFrames => WidgetsBinding.instance is _PerfBinding ? (WidgetsBinding.instance as _PerfBinding).appFrames : -1;

final _rec = _Recorder();
GoRouter get _router => GoRouter.of(rootNavigatorKey.currentContext!);

/// Lets [ms] of real time pass. The binding is fullyLive, so the engine draws exactly the frames the app asks for;
/// until 2026-12-31 this pumped a frame every ~32 ms, so every "idle" screen showed 25–40 frames a second that the
/// app never asked for (Windows report: my-sentence, packs, notifications, conversation "drawing constantly").
/// An idle screen now asks for ~0 frames (`app_frames`; FrameTiming still counts the binding's own redraws, see
/// [_PerfBinding]), and a screen that really loops asks for its own frames.
Future<void> _wait(WidgetTester t, int ms) async {
  if (t.binding is LiveTestWidgetsFlutterBinding &&
      (t.binding as LiveTestWidgetsFlutterBinding).framePolicy == LiveTestWidgetsFlutterBindingFramePolicy.fullyLive) {
    await Future<void>.delayed(Duration(milliseconds: ms));
    return;
  }
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 16));
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
}

Future<bool> _waitFor(WidgetTester t, Finder f, {int seconds = 30}) async {
  final sw = Stopwatch()..start();
  while (f.evaluate().isEmpty && sw.elapsed.inSeconds < seconds) {
    await _wait(t, 100);
  }
  return f.evaluate().isNotEmpty;
}

/// Wall-clock budget for the measured part of the tour. On software renderers (Linux llvmpipe, the emulator's
/// swiftshader) one frame takes ~0.5 s, so a tour over every screen outgrew the test timeout and the report was
/// lost entirely. Past the budget the remaining segments are skipped (listed in meta.skipped) and the report is kept.
final _tourSw = Stopwatch();
const _budgetMin = int.fromEnvironment('CN_PERF_BUDGET_MIN', defaultValue: 20);
final _skipped = <String>[];

/// One measured scenario. Errors are recorded in the segment's note; the tour goes on.
Future<void> _seg(WidgetTester t, String name, Future<void> Function() body) async {
  if (_tourSw.elapsed.inMinutes >= _budgetMin) {
    _skipped.add(name);
    return;
  }
  // a step line in the device log: when a run dies (the Android emulator froze mid-tour since 12-28) the last
  // line names the scenario it died in
  debugPrint('CN-PERF-STEP $name at ${_tourSw.elapsed.inSeconds}s');
  _rec.begin(name);
  try {
    await body();
  } catch (e) {
    _rec.cur?.note = 'error: ${e.toString().split('\n').first}';
  }
  _rec.end();
  // let the screen settle outside any segment before the next one starts
  await _wait(t, 250);
}

/// Scrolls the biggest vertical scrollable on screen down and back up, as a person would (drags + flings).
Future<void> _scroll(WidgetTester t, {int flings = 3}) async {
  final scrollables = find.byWidgetPredicate((w) => w is Scrollable && (w.axisDirection == AxisDirection.down || w.axisDirection == AxisDirection.up));
  if (scrollables.evaluate().isEmpty) return;
  // the largest one (the screen's main list), not a chip row or a small inner list
  Finder target = scrollables.first;
  double best = -1;
  for (var i = 0; i < scrollables.evaluate().length; i++) {
    final f = scrollables.at(i);
    try {
      final box = t.renderObject(f) as RenderBox;
      if (!box.hasSize || !box.attached) continue;
      final a = box.size.width * box.size.height;
      if (a > best) {
        best = a;
        target = f;
      }
    } catch (_) {}
  }
  for (var i = 0; i < flings; i++) {
    await t.timedDrag(target, const Offset(0, -420), const Duration(milliseconds: 350));
    await _wait(t, 250);
    await t.fling(target, const Offset(0, -700), 2600);
    await _wait(t, 900);
  }
  await t.fling(target, const Offset(0, 1600), 4000);
  await _wait(t, 1000);
}

/// Types [text] one character at a time (≈ 7 characters a second).
Future<void> _type(WidgetTester t, Finder field, String text) async {
  await t.tap(field);
  await _wait(t, 200);
  for (var i = 1; i <= text.length; i++) {
    await t.enterText(field, text.substring(0, i));
    await _wait(t, 140);
  }
}

Future<void> _go(WidgetTester t, String loc, {int settleMs = 1200}) async {
  _router.go(loc);
  await _wait(t, settleMs);
}

/// Every parameter-free path the router serves (shell branches and nested routes included).
List<String> _allPaths() {
  final out = <String>[];
  void walk(List<RouteBase> routes, String parent) {
    for (final r in routes) {
      var base = parent;
      if (r is GoRoute) {
        base = r.path.startsWith('/') ? r.path : (parent.endsWith('/') ? '$parent${r.path}' : '$parent/${r.path}');
        if (!base.contains(':')) out.add(base);
      }
      walk(r.routes, base);
    }
  }

  walk(_router.configuration.routes, '');
  return out;
}

void main() {
  _PerfBinding();
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('perf tour', (t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hasSelectedTheme', true);
    await prefs.setBool('tour.done.v1', true); // the first-run tour has its own test (tour_test.dart)
    await prefs.setString('intro_mode', 'full'); // the full intro is measured as its own segment
    await prefs.setString('base_url', Platform.environment['CN_BASE_URL'] ?? _serverUrl);
    const token = String.fromEnvironment('CN_ACCESS_TOKEN');
    if (token.isNotEmpty) await const SecureSecretStore().write('access_token', token);
    final meta = <String, Object?>{
      'os': Platform.operatingSystem,
      'os_version': Platform.operatingSystemVersion,
      'cpus': Platform.numberOfProcessors,
      'mode': const bool.fromEnvironment('dart.vm.product') ? 'release' : (const bool.fromEnvironment('dart.vm.profile') ? 'profile' : 'debug'),
      'label': const String.fromEnvironment('CN_PERF_LABEL'),
    };
    _log('CN-PERF-META ${jsonEncode(meta)}');

    _rec.attach();
    _tourSw.start();

    // ---------------------------------------------------------------- start-up + intro
    final startSw = Stopwatch()..start();
    _rec.begin('startup_intro');
    app.main();
    // first frame that shows the intro (the test binding drew frames before main(), so waitUntilFirstFrameRasterized
    // would already be done)
    var firstFrameMs = -1;
    while (firstFrameMs < 0 && startSw.elapsed.inSeconds < 60) {
      await t.pump();
      if (find.byType(SplashScreen).evaluate().isNotEmpty) firstFrameMs = startSw.elapsedMilliseconds;
    }
    await _wait(t, 500);
    while (find.byType(SplashScreen).evaluate().isNotEmpty && startSw.elapsed.inSeconds < 90) {
      await _wait(t, 100);
    }
    final introMs = startSw.elapsedMilliseconds;
    _rec.cur?.note = 'first frame ${firstFrameMs}ms, splash left ${introMs}ms';
    meta['first_frame_ms'] = firstFrameMs;
    meta['intro_done_ms'] = introMs;
    _rec.end();
    await _wait(t, 1500);

    // ---------------------------------------------------------------- home
    await _seg(t, 'home_idle', () => _wait(t, 2000));
    await _seg(t, 'home_scroll', () => _scroll(t, flings: 2));

    // ---------------------------------------------------------------- tabs + page transitions
    await _seg(t, 'tab_switches', () async {
      for (var i = 0; i < 2; i++) {
        for (final loc in ['/translator', '/academy', '/dictionary', '/history', '/']) {
          await _go(t, loc, settleMs: 700);
        }
      }
    });
    await _seg(t, 'page_transitions', () async {
      for (final loc in ['/settings', '/voice', '/packs', '/settings']) {
        unawaited(_router.push(loc));
        await _wait(t, 900);
        _router.pop();
        await _wait(t, 700);
      }
    });

    // ---------------------------------------------------------------- translator
    await _go(t, '/translator');
    final input = find.byKey(const Key('translator-input'));
    await _seg(t, 'translator_typing', () async {
      if (!await _waitFor(t, input, seconds: 20)) throw StateError('translator input not found');
      await _type(t, input, 'سلام! امروز هوا خیلی خوبه، بریم بیرون قدم بزنیم؟');
    });
    await _seg(t, 'translator_result', () async {
      final btn = find.byKey(const Key('translate-button'));
      if (btn.evaluate().isEmpty) throw StateError('translate button not found');
      await t.tap(btn);
      for (var i = 0; i < 40; i++) {
        await _wait(t, 500);
        if (find.text('ترجمه‌ی فارسی').evaluate().isNotEmpty || find.text('متن اصلی').evaluate().isNotEmpty) break;
      }
      await _scroll(t, flings: 1);
    });
    await _seg(t, 'translator_typing_ja', () async {
      if (input.evaluate().isEmpty) throw StateError('translator input not found');
      await t.enterText(input, '');
      await _type(t, input, '今日はとてもいい天気ですね。散歩に行きませんか？');
    });

    // ---------------------------------------------------------------- conversation
    await _go(t, '/conversation', settleMs: 1500);
    await _seg(t, 'conversation', () async {
      final field = find.byType(TextField);
      if (field.evaluate().isNotEmpty) await _type(t, field.last, 'こんにちは、元気ですか？');
      await _scroll(t, flings: 1);
    });

    // ---------------------------------------------------------------- dictionary
    await _go(t, '/dictionary', settleMs: 1500);
    final search = find.byKey(const Key('dict-search'));
    await _seg(t, 'dictionary_open', () async {
      if (!await _waitFor(t, search, seconds: 90)) throw StateError('dictionary search box not shown');
    });
    await _seg(t, 'dictionary_search', () async {
      if (search.evaluate().isEmpty) throw StateError('no search box');
      await _type(t, search, 'taberu');
      await _wait(t, 1200);
      await _scroll(t, flings: 2);
      await t.enterText(search, '');
      await _wait(t, 300);
      await _type(t, search, 'خوردن');
      await _wait(t, 1200);
      await t.enterText(search, '');
      await _wait(t, 300);
      await _type(t, search, '食べる');
      await _wait(t, 1500);
    });
    await _seg(t, 'dictionary_entry', () async {
      final tile = find.byWidgetPredicate((w) => w.runtimeType.toString() == 'EntryTile');
      if (tile.evaluate().isEmpty) throw StateError('no result tile');
      await t.tap(tile.first);
      await _wait(t, 1500);
      await _scroll(t, flings: 2);
      await Navigator.of(t.element(find.byType(Scaffold).last)).maybePop();
      await _wait(t, 800);
    });

    // ---------------------------------------------------------------- academy
    await _go(t, '/academy');
    await _seg(t, 'academy_hub', () => _scroll(t, flings: 2));
    for (final script in ['hiragana', 'katakana', 'kanji']) {
      await _seg(t, 'academy_$script', () async {
        await _go(t, '/academy/$script', settleMs: 1500);
        await _scroll(t, flings: script == 'kanji' ? 4 : 2);
      });
    }
    for (final ch in ['あ', 'ア', '語']) {
      await _seg(t, 'stroke_${ch == '語' ? 'kanji' : (ch == 'あ' ? 'hiragana' : 'katakana')}', () async {
        await _go(t, '/academy/practice?char=${Uri.encodeComponent(ch)}', settleMs: 1500);
        final canvas = find.byKey(const Key('practice-paint'));
        if (!await _waitFor(t, canvas, seconds: 15)) throw StateError('no practice canvas');
        final box = t.getRect(canvas.first);
        for (var s = 0; s < 4; s++) {
          final y = box.top + box.height * (0.25 + 0.15 * s);
          await t.timedDragFrom(Offset(box.left + box.width * 0.2, y), Offset(box.width * 0.6, box.height * 0.1), const Duration(milliseconds: 600));
          await _wait(t, 300);
        }
        final check = find.byKey(const Key('practice-check'));
        if (check.evaluate().isNotEmpty) {
          await t.tap(check.first);
          await _wait(t, 1500);
        }
      });
    }

    // ---------------------------------------------------------------- long content lists
    for (final loc in ['/grammar', '/phrasebook', '/dialogues']) {
      await _seg(t, loc.substring(1), () async {
        await _go(t, loc, settleMs: 2000);
        await _scroll(t, flings: 4);
      });
    }

    // ---------------------------------------------------------------- settings + theme switch
    await _go(t, '/');
    unawaited(_router.push('/settings'));
    await _wait(t, 1200);
    await _seg(t, 'settings_scroll', () => _scroll(t, flings: 2));
    await _seg(t, 'theme_switch', () async {
      final ids = [cnThemes[1].id, cnThemes[6].id, cnThemes[13].id, cnThemes[0].id];
      for (final id in ids) {
        await ThemeController.I.select(id);
        await _wait(t, 900);
      }
      await ThemeController.I.setDark(!ThemeController.I.dark);
      await _wait(t, 900);
      await ThemeController.I.setDark(!ThemeController.I.dark);
      await _wait(t, 900);
    });
    _router.pop();
    await _wait(t, 600);

    // ---------------------------------------------------------------- idle: nobody touches the screen
    // 2026-12-31: an idle screen must draw (almost) nothing — decorative loops rest after a few cycles, Home's ink
    // drift after InkBackground.activeFor (12 s). Each screen is opened and left alone; the last 2 s are measured.
    for (final loc in const ['/', '/my-sentence', '/packs', '/notifications', '/conversation', '/translator']) {
      if (_tourSw.elapsed.inMinutes >= _budgetMin) break;
      await _go(t, loc, settleMs: loc == '/' ? 13500 : 6000);
      await _seg(t, 'idle ${loc == '/' ? 'home' : loc.substring(1)}', () => _wait(t, 2000));
    }


    // ---------------------------------------------------------------- every other screen (incl. ones added later)
    const done = {
      '/splash', '/', '/translator', '/academy', '/academy/hiragana', '/academy/katakana', '/academy/kanji',
      '/academy/practice', '/dictionary', '/conversation', '/grammar', '/phrasebook', '/dialogues', '/settings',
    };
    // Each route is measured on the side it belongs to: a Japanese-side route opened on the Persian side is sent
    // back to Home by the router, so until 2026-12-31 every /ja/... row measured Home's ink background instead.
    final rest = [for (final p in _allPaths()) if (!done.contains(p)) p];
    final fa = [for (final p in rest) if (SideFeatures.allowed(p, AppSide.fa)) p];
    final ja = [for (final p in rest) if (!SideFeatures.allowed(p, AppSide.fa) && SideFeatures.allowed(p, AppSide.ja)) p];
    meta['generic_routes'] = rest;
    meta['generic_routes_ja_side'] = ja;
    Future<void> visit(String loc, String label) => _seg(t, label, () async {
          await _go(t, '/', settleMs: 400);
          await _go(t, loc, settleMs: 1800);
          await _scroll(t, flings: 2);
        });
    for (final loc in fa) {
      await visit(loc, 'screen ${loc.substring(1)}');
    }
    final before = AppSideController.I.value;
    await AppSideController.I.set(AppSide.ja, chosen: false);
    await _go(t, '/', settleMs: 1200);
    await visit('/translator', 'screen ja-side translator');
    for (final loc in ja) {
      await visit(loc, 'screen ${loc.substring(1)}');
    }
    await AppSideController.I.set(before, chosen: false);
    await _go(t, '/');
    await _wait(t, 1500); // last timing batch

    _rec.detach();
    final byTimestamp = _rec.assign();
    meta['attribution'] = byTimestamp ? 'timestamp' : 'arrival';
    meta['max_rss_mb'] = (_rec.maxRss / 1048576).round();
    meta['frames_total'] = _rec.all.length;
    meta['budget_min'] = _budgetMin;
    meta['tour_s'] = _tourSw.elapsed.inSeconds;
    meta['skipped'] = _skipped;
    final segs = [for (final s in _rec.segs) _stats(s)];
    for (final s in segs) {
      _log('CN-PERF ${jsonEncode(s)}');
    }
    _log('CN-PERF-META ${jsonEncode(meta)}');
    binding.reportData = {'meta': meta, 'segments': segs};
  }, timeout: const Timeout(Duration(minutes: 40)));
}
