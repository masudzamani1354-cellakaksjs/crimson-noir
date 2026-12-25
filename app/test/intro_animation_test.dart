// Opening animation: it plays (no tap-to-skip) and always lands on Home.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(VoidCallback onDone, {Key? boundary, Future<void>? ready}) => MaterialApp(home: RepaintBoundary(key: boundary, child: SplashScreen(onDone: onDone, ready: ready)));

/// ~60 fps frames for [ms] milliseconds.
Future<void> frames(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('logo parts load from the chosen CN1 logo', (tester) async {
    final p = await tester.runAsync(LogoParts.load);
    expect(p, isNotNull);
    expect(p!.c.getBounds().width, greaterThan(0.2));
    expect(p.swoosh.getBounds().width, greaterThan(0.4));
  });

  testWidgets('plays through (~2.8 s) and finishes exactly once', (tester) async {
    var done = 0;
    await tester.pumpWidget(host(() => done++));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await frames(tester, 3400);
    expect(done, 1);
  });

  testWidgets('a tap does not skip; it lands on Home only when the animation completes', (tester) async {
    var done = 0;
    await tester.pumpWidget(host(() => done++));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(const Offset(200, 300));
    await tester.pump();
    expect(done, 0);
    await frames(tester, 3400);
    expect(done, 1);
  });

  testWidgets('never leaves mid-animation: slow start-up waits, the animation is not cut', (tester) async {
    var done = 0;
    final startup = Completer<void>();
    await tester.pumpWidget(host(() => done++, ready: startup.future));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await frames(tester, 3400);
    final st = tester.state(find.byType(SplashScreen)) as dynamic;
    expect(st.progress, 1.0, reason: 'the animation reached its last frame');
    expect(st.waitingForStartup, isTrue);
    expect(done, 0, reason: 'start-up not finished yet: stay on the last frame');
    startup.complete();
    await tester.pump();
    await tester.pump();
    expect(done, 1);
  });

  testWidgets('fast start-up does not shorten the animation', (tester) async {
    var done = 0;
    await tester.pumpWidget(host(() => done++, ready: Future<void>.value()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await frames(tester, 1500);
    final st = tester.state(find.byType(SplashScreen)) as dynamic;
    expect(done, 0);
    expect(st.progress, inExclusiveRange(0.3, 0.8));
    await frames(tester, 2000);
    expect(done, 1);
  });

  testWidgets('a janky frame slows the intro down instead of skipping to the end', (tester) async {
    var done = 0;
    await tester.pumpWidget(host(() => done++));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 16));
    // one 2-second stall (the phone busy loading): at most one capped step passes
    await tester.pump(const Duration(seconds: 2));
    final st = tester.state(find.byType(SplashScreen)) as dynamic;
    expect(st.progress, lessThan(0.1));
    expect(done, 0);
    await frames(tester, 3400);
    expect(done, 1);
  });

  testWidgets('the intro dissolves into the app: snapshot cross-fade, then gone', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ThemeSwapFade(child: Container(color: const Color(0xFF223344)))));
    await tester.pump();
    final ok = ThemeSwapFade.crossFadeHook!(SplashGate.crossFade, zoom: 0.12);
    expect(ok, isTrue);
    await tester.pump();
    expect(find.byType(RawImage), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    final op = tester.widget<Opacity>(find.ancestor(of: find.byType(RawImage), matching: find.byType(Opacity)).first).opacity;
    expect(op, inExclusiveRange(0.0, 1.0), reason: 'half-way through the cross-fade');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(RawImage), findsNothing);
  });

  // Data tool: CN_INTRO_FRAMES=/tmp/frames dumps storyboard frames as PNG for review.
  final dir = Platform.environment['CN_INTRO_FRAMES'];
  testWidgets('dump frames', (tester) async {
    tester.view.physicalSize = const Size(540, 1200);
    tester.view.devicePixelRatio = 1;
    final key = GlobalKey();
    await tester.pumpWidget(host(() {}, boundary: key));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    var elapsed = 0;
    for (final ms in [150, 500, 800, 1100, 1400, 1700, 1850, 2100, 2350, 2600]) {
      await tester.pump(Duration(milliseconds: ms - elapsed));
      elapsed = ms;
      await tester.runAsync(() async {
        final ro = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await ro.toImage();
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$dir/f_$ms.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
    tester.view.reset();
  }, skip: dir == null);
}
