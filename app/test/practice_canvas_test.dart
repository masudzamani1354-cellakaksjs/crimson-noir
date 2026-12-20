// Stroke practice canvas: several strokes in a row (also vertical ones inside a scroll view),
// live ink while the finger moves, undo and clear, and controls reachable above the bars.
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/features/academy/stroke_practice_screen.dart';
import 'package:crimson_noir/features/academy/stroke_widgets.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> frames(WidgetTester t, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Draws a stroke from [a] to [b] (fractions of the canvas) in small moves, like a finger.
Future<void> drawStroke(WidgetTester t, Rect box, Offset a, Offset b, {void Function()? midway}) async {
  Offset at(Offset f) => box.topLeft + Offset(box.width * f.dx, box.height * f.dy);
  final g = await t.startGesture(at(a));
  for (var k = 1; k <= 16; k++) {
    await g.moveTo(at(Offset.lerp(a, b, k / 16)!));
    await t.pump(const Duration(milliseconds: 16));
    if (k == 8) midway?.call();
  }
  await g.up();
  await t.pump(const Duration(milliseconds: 50));
}

// 十-like synthetic template: no dictionary needed for the canvas itself.
final ten = StrokeTemplate(StrokeSet('十', ['M18,52L92,52', 'M55,14L55,98', 'M30,30L80,80'], const []));

void main() {
  testWidgets('canvas inside a scroll view records 3 strokes (vertical ones too) and paints live ink', (t) async {
    t.view.physicalSize = const Size(720, 1280);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    var strokes = <List<Offset>>[];
    final scroll = ScrollController();
    await t.pumpWidget(
      MaterialApp(
        theme: CNTheme.dark(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(
              controller: scroll,
              children: [
                const SizedBox(height: 40),
                SizedBox.square(
                  dimension: 300,
                  child: PracticeCanvas(template: ten, strokes: strokes, onChanged: (s) => setState(() => strokes = s)),
                ),
                const SizedBox(height: 1500), // scrollable page: a vertical drag could scroll it
              ],
            ),
          ),
        ),
      ),
    );
    await frames(t, 3);
    final box = t.getRect(find.byType(PracticeCanvas));

    List<Offset>? live;
    await drawStroke(t, box, const Offset(0.15, 0.5), const Offset(0.85, 0.5), midway: () {
      final p = t.widget<CustomPaint>(find.byKey(const Key('practice-paint'))).painter as dynamic;
      live = p.active as List<Offset>?;
    });
    expect(live, isNotNull, reason: 'the stroke must be painted while the finger moves');
    expect(live!.length, greaterThan(3));
    expect(strokes.length, 1);

    await drawStroke(t, box, const Offset(0.5, 0.1), const Offset(0.5, 0.9)); // vertical
    expect(strokes.length, 2, reason: 'a vertical stroke must not be stolen by the scroll view');
    expect(scroll.offset, 0);

    await drawStroke(t, box, const Offset(0.25, 0.25), const Offset(0.75, 0.75));
    expect(strokes.length, 3);
    for (final s in strokes) {
      expect(s.length, greaterThan(5));
    }

    // a tap is a dot stroke (dakuten)
    await t.tapAt(box.center + const Offset(40, -60));
    await t.pump(const Duration(milliseconds: 50));
    expect(strokes.length, 4);
  });

  final asset = File('assets/db/dict.sqlite.gz');
  final skip = asset.existsSync() ? false : 'dict.sqlite.gz not built';
  group('practice screen', () {
    late UserStore user;
    setUpAll(() {
      if (skip != false) return;
      final dir = Directory.systemTemp.createTempSync('cn_practice');
      final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
      DictDb.debugUse(DictDb.openFile(f.path));
      user = UserStore.inMemory();
      UserStore.debugUse(user);
    });

    testWidgets('small phone with a 48px system bar: multi-stroke, undo, clear and a reachable check button', (t) async {
      // 360x640 dp phone, 3-button bar of 48 dp
      t.view.physicalSize = const Size(1080, 1920);
      t.view.devicePixelRatio = 3;
      t.view.viewPadding = const FakeViewPadding(bottom: 144);
      t.view.padding = const FakeViewPadding(bottom: 144);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: CNTheme.dark(),
          home: const Directionality(textDirection: TextDirection.rtl, child: StrokePracticeScreen(character: '十')),
        ),
      );
      await frames(t, 12);
      PracticeCanvas canvas() => t.widget<PracticeCanvas>(find.byType(PracticeCanvas));
      final box = t.getRect(find.byType(PracticeCanvas));
      await drawStroke(t, box, const Offset(0.12, 0.5), const Offset(0.88, 0.5));
      await drawStroke(t, box, const Offset(0.5, 0.08), const Offset(0.5, 0.92));
      await t.pump();
      expect(canvas().strokes.length, 2);

      // controls are on screen, above the 48 dp system bar, and at least 48 dp tall
      const screenH = 640.0, bar = 48.0;
      for (final k in ['practice-undo', 'practice-clear', 'practice-check']) {
        final r = t.getRect(find.byKey(Key(k)));
        expect(r.bottom, lessThanOrEqualTo(screenH - bar), reason: '$k is under the system bar');
        expect(r.height, greaterThanOrEqualTo(48), reason: '$k tap target');
      }

      await t.tap(find.byKey(const Key('practice-undo')));
      await t.pump();
      expect(canvas().strokes.length, 1);
      await drawStroke(t, box, const Offset(0.5, 0.08), const Offset(0.5, 0.92));
      expect(canvas().strokes.length, 2);

      await t.tap(find.byKey(const Key('practice-check')));
      await frames(t, 15);
      expect(find.text('عالی نوشتید!'), findsOneWidget);
      expect(user.bestScore('十'), greaterThanOrEqualTo(80));

      await t.tap(find.byKey(const Key('practice-clear')));
      await t.pump();
      expect(canvas().strokes, isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  }, skip: skip);
}
