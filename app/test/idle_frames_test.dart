// Idle screens draw nothing (perf 2026-12-31: on Windows my-sentence, packs, notifications, conversation and
// others kept drawing 25–40 frames a second while nobody touched them — pulsing «جدید» badges, breathing icons,
// the translate button's glow and Home's ink drift looped forever). Decorative loops now run a few cycles
// (loopFew) and Home's drift rests after InkBackground.activeFor; only work in progress (loaders, the AI's
// typing dots, a playing word) keeps animating. Each screen is opened, left alone, and must end with no frame
// scheduled.
import 'dart:io';

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/core/widgets/cn_widgets.dart';
import 'package:crimson_noir/core/widgets/ink_background.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

const idleRoutes = [
  '/',
  '/translator',
  '/my-sentence',
  '/packs',
  '/notifications',
  '/conversation',
  '/ai',
  '/slang',
  '/proverbs',
  '/literature',
  '/vocabulary',
  '/settings',
  '/appearance',
  '/voice',
  '/credits',
  '/manga',
  '/history',
];

/// Leaves the screen alone for [seconds] and returns how many of the last 2 s (100 ms steps) wanted a frame. Time
/// is advanced without drawing first, so a frame asked for by a ticker *or* by a timer (Home's ink drift repaints
/// from a timer) is seen; then the frame is drawn.
Future<int> idle(WidgetTester t, {int seconds = 18}) async {
  var busyAtEnd = 0;
  final steps = seconds * 10;
  for (var i = 0; i < steps; i++) {
    await t.binding.delayed(const Duration(milliseconds: 100));
    if (i >= steps - 20 && t.binding.hasScheduledFrame) busyAtEnd++;
    await t.pump();
  }
  return busyAtEnd;
}

void main() {
  final asset = File('assets/db/dict.sqlite.gz');
  setUpAll(() {
    if (!asset.existsSync()) return;
    final dir = Directory.systemTemp.createTempSync('cn_idle');
    final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
    DictDb.debugUse(DictDb.openFile(f.path));
    UserStore.debugUse(UserStore.inMemory());
  });
  setUp(TranslatorController.resetShared);

  testWidgets('loopFew: a decorative loop runs a few cycles, then no frame is scheduled', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Column(children: [
            const Icon(Icons.star).animate(onPlay: (c) => loopFew(c, reverse: true)).scaleXY(begin: 1, end: 1.1, duration: 400.ms),
            const Text('جدید').animate(onPlay: (c) => loopFew(c, reverse: true, restAtEnd: true)).fade(begin: 0.6, end: 1, duration: 400.ms),
            const Icon(Icons.sync).loop((w) => w.animate(onPlay: (c) => loopFew(c)).rotate(duration: 300.ms)),
            PulseButton(label: 'ترجمه کن', onPressed: () {}),
          ]),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.binding.hasScheduledFrame, isTrue, reason: 'the loops play at first');
    expect(await idle(t, seconds: 8), 0, reason: 'after ${CNMotion.loopTimes} cycles everything rests');
    // the «جدید» badge rests fully visible, not dimmed
    final fades = t.widgetList<FadeTransition>(find.ancestor(of: find.text('جدید'), matching: find.byType(FadeTransition)));
    expect(fades.map((f) => f.opacity.value).reduce((a, b) => a < b ? a : b), closeTo(1, 0.01));
  });

  testWidgets('PulseButton: loading keeps the shimmer running, done → rests again', (t) async {
    Widget b(bool loading) => MaterialApp(home: Scaffold(body: PulseButton(label: 'ترجمه کن', loading: loading, onPressed: () {})));
    await t.pumpWidget(b(true));
    expect(await idle(t, seconds: 8), greaterThan(0), reason: 'work in progress keeps animating');
    await t.pumpWidget(b(false));
    expect(await idle(t, seconds: 8), 0);
  });

  testWidgets('InkBackground: drifts after it appears and after a touch, then rests', (t) async {
    await t.pumpWidget(MaterialApp(home: InkBackground(child: const SizedBox.expand())));
    await t.pump(const Duration(milliseconds: 500));
    expect(await idle(t, seconds: InkBackground.activeFor.inSeconds + 3), 0, reason: 'rests after activeFor');
    double drift() => ((t.widget<CustomPaint>(find.descendant(of: find.byType(InkBackground), matching: find.byType(CustomPaint)).first).painter as dynamic).t as double);
    final rested = drift();
    await t.tapAt(const Offset(100, 100));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final moved = drift() != rested;
    expect(moved, isTrue, reason: 'a touch wakes the drift');
    expect(await idle(t, seconds: InkBackground.activeFor.inSeconds + 3), 0);
    await t.pumpWidget(const SizedBox());
  });

  for (final route in idleRoutes) {
    testWidgets('$route: left alone, the screen stops drawing frames', (t) async {
      t.view.physicalSize = const Size(393, 851) * 2.75;
      t.view.devicePixelRatio = 2.75;
      addTearDown(t.view.reset);
      await t.runAsync(() => buildTestEnv(prefs: {'tour.done.v1': true}));
      await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: route)));
      // real time for the screen's own loading (asset packs, the database) to finish
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await t.pump(const Duration(milliseconds: 100));
      }
      final busy = await idle(t, seconds: InkBackground.activeFor.inSeconds + 6);
      final looping = <String>[];
      if (busy > 0) {
        if (find.byType(CNLoader).evaluate().isNotEmpty || find.byType(Skeleton).evaluate().isNotEmpty) looping.add('(still loading: CNLoader/Skeleton on screen)');
        // name what still animates (an Animate whose controller is still running)
        for (final s in t.stateList<State>(find.byWidgetPredicate((w) => w is Animate, skipOffstage: false))) {
          final c = (s as dynamic).controller as AnimationController?;
          if (c != null && c.isAnimating) looping.add('${s.context.widget.toStringShort()} under ${s.context.findAncestorStateOfType<State<StatefulWidget>>()?.widget.runtimeType}');
        }
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
      expect(busy, 0, reason: '$route still draws frames when idle ${looping.join(', ')}');
    });
  }
}
