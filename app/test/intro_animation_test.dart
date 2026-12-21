// Opening animation: it plays (no tap-to-skip) and always lands on Home.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(VoidCallback onDone, {Key? boundary}) => MaterialApp(home: RepaintBoundary(key: boundary, child: SplashScreen(onDone: onDone)));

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
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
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
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done, 1);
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
