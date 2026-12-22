// Writing (stroke practice) screen inside the REAL app shell (floating nav bar + edge-to-edge
// system bars), which is where the user met the bugs: buttons that did not respond / sat behind
// the nav bars, and the gesture-exclusion rect. Every button is tapped and must react.
import 'dart:io';

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/features/academy/stroke_widgets.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> frames(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> drawStroke(WidgetTester t, Rect box, Offset a, Offset b) async {
  Offset at(Offset f) => box.topLeft + Offset(box.width * f.dx, box.height * f.dy);
  final g = await t.startGesture(at(a));
  for (var k = 1; k <= 14; k++) {
    await g.moveTo(at(Offset.lerp(a, b, k / 14)!));
    await t.pump(const Duration(milliseconds: 16));
  }
  await g.up();
  await t.pump(const Duration(milliseconds: 40));
}

/// True when a tap at the centre of [finder] reaches that widget's own render object (nothing on top).
bool hitsItself(WidgetTester t, Finder finder) {
  final ro = t.renderObject(finder);
  final result = HitTestResult();
  t.binding.hitTestInView(result, t.getCenter(finder), t.view.viewId);
  return result.path.any((e) => e.target == ro || (e.target is RenderObject && _isDescendant(e.target as RenderObject, ro)));
}

bool _isDescendant(RenderObject child, RenderObject ancestor) {
  RenderObject? n = child;
  while (n != null) {
    if (n == ancestor) return true;
    n = n.parent;
  }
  return false;
}

/// Phone profiles: (name, logical size, dpr, bottom system inset, bottom gesture inset).
const phones = [
  ('small 3-button phone', Size(360, 640), 3.0, 48.0, 48.0),
  ('gesture-nav phone', Size(393, 851), 2.75, 24.0, 32.0),
  ('tall gesture phone, large text', Size(412, 915), 2.625, 24.0, 32.0),
];

void main() {
  final asset = File('assets/db/dict.sqlite.gz');
  final skip = asset.existsSync() ? false : 'dict.sqlite.gz not built';
  final exclusionCalls = <List<dynamic>>[];

  setUpAll(() {
    if (skip != false) return;
    final dir = Directory.systemTemp.createTempSync('cn_writing');
    final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
    DictDb.debugUse(DictDb.openFile(f.path));
    UserStore.debugUse(UserStore.inMemory());
  });
  setUp(() {
    TranslatorController.resetShared();
    exclusionCalls.clear();
  });

  Future<void> boot(WidgetTester t, String location, (String, Size, double, double, double) phone, {double textScale = 1}) async {
    final (_, size, dpr, sysBottom, gestBottom) = phone;
    t.view.physicalSize = size * dpr;
    t.view.devicePixelRatio = dpr;
    t.view.viewPadding = FakeViewPadding(top: 24 * dpr, bottom: sysBottom * dpr);
    t.view.padding = FakeViewPadding(top: 24 * dpr, bottom: sysBottom * dpr);
    t.view.systemGestureInsets = FakeViewPadding(left: 20 * dpr, right: 20 * dpr, bottom: gestBottom * dpr);
    t.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('crimson_noir/gestures'), (call) async {
      exclusionCalls.add(call.arguments as List<dynamic>);
      return null;
    });
    await t.runAsync(() => buildTestEnv());
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
    await frames(t, 20);
  }

  for (final phone in phones) {
    final big = phone.$1.contains('large text');
    testWidgets('${phone.$1}: every control is above the bars, hit-testable and responds', (t) async {
      await boot(t, '/academy/practice?char=${Uri.encodeQueryComponent('十')}', phone, textScale: big ? 1.3 : 1);
      final screenH = phone.$2.height;
      final navTop = screenH - phone.$4 - 76; // floating nav bar (66 + 10 margin) over the system inset
      final canvasF = find.byType(PracticeCanvas);
      expect(canvasF, findsOneWidget);
      final keys = ['practice-undo', 'practice-clear', 'practice-check'];
      for (final k in keys) {
        final f = find.byKey(Key(k));
        final r = t.getRect(f);
        expect(r.bottom, lessThanOrEqualTo(navTop + 0.5), reason: '$k (${r.bottom}) is under the floating nav bar ($navTop)');
        expect(r.bottom, lessThanOrEqualTo(screenH - phone.$5), reason: '$k is in the system gesture strip');
        expect(r.height, greaterThanOrEqualTo(48));
        expect(hitsItself(t, f), isTrue, reason: '$k is covered by another widget');
      }
      final canvas = t.getRect(canvasF);
      expect(canvas.height, greaterThanOrEqualTo(200), reason: 'canvas too small: $canvas');
      for (final k in keys) {
        expect(canvas.overlaps(t.getRect(find.byKey(Key(k)))), isFalse);
      }

      // pressed with nothing drawn: each button still answers (a notice), nothing breaks
      await t.tap(find.byKey(const Key('practice-check')));
      await t.pump();
      expect(find.textContaining('اول خط‌ها را'), findsOneWidget);
      await t.tap(find.byKey(const Key('practice-undo')));
      await t.pump();
      expect(find.textContaining('هنوز خطی نکشیده‌اید'), findsOneWidget);
      await t.tap(find.byKey(const Key('practice-clear')));
      await t.pump();
      expect(find.textContaining('صفحه خالی است'), findsOneWidget);
      await frames(t, 50); // notice times out
      expect(find.textContaining('صفحه خالی است'), findsNothing);

      // draw 十, undo, redraw, check, re-press check, undo after report, check again, clear
      await drawStroke(t, canvas, const Offset(0.15, 0.48), const Offset(0.85, 0.48));
      await drawStroke(t, canvas, const Offset(0.5, 0.1), const Offset(0.5, 0.9));
      PracticeCanvas pc() => t.widget<PracticeCanvas>(canvasF);
      expect(pc().strokes.length, 2);
      await t.tap(find.byKey(const Key('practice-undo')));
      await t.pump();
      expect(pc().strokes.length, 1);
      await drawStroke(t, canvas, const Offset(0.5, 0.1), const Offset(0.5, 0.9));
      await t.tap(find.byKey(const Key('practice-check')));
      await frames(t, 20);
      expect(pc().report, isNotNull);
      expect(find.textContaining('نتیجه پایین صفحه است'), findsNothing);
      await t.tap(find.byKey(const Key('practice-check')));
      await t.pump();
      expect(find.textContaining('نتیجه پایین صفحه است'), findsOneWidget);
      // controls stay pinned while the report is shown
      for (final k in keys) {
        expect(t.getRect(find.byKey(Key(k))).bottom, lessThanOrEqualTo(navTop + 0.5));
        expect(hitsItself(t, find.byKey(Key(k))), isTrue);
      }
      await t.tap(find.byKey(const Key('practice-undo')));
      await t.pump();
      expect(pc().report, isNull, reason: 'undo after a check re-opens the canvas');
      expect(pc().strokes.length, 1);
      await drawStroke(t, canvas, const Offset(0.5, 0.1), const Offset(0.5, 0.9));
      await t.tap(find.byKey(const Key('practice-check')));
      await frames(t, 20);
      expect(pc().report, isNotNull);
      await t.tap(find.byKey(const Key('practice-clear')));
      await t.pump();
      expect(pc().report, isNull);
      expect(pc().strokes, isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('option chips, stroke-order dialog and the swap button respond', (t) async {
    await boot(t, '/academy/practice?char=${Uri.encodeQueryComponent('木')}', phones[1]);
    PracticeCanvas pc() => t.widget<PracticeCanvas>(find.byType(PracticeCanvas));
    expect(pc().showGhost, isTrue);
    await t.tap(find.byKey(const Key('practice-ghost')));
    await t.pump();
    expect(pc().showGhost, isFalse);
    for (final l in ['hard', 'easy', 'normal']) {
      final f = find.byKey(Key('level-$l'));
      await t.ensureVisible(f);
      await t.pump();
      await t.tap(f);
      await t.pump();
      expect(t.widget<ChoiceChip>(f).selected, isTrue, reason: l);
    }
    final demo = find.byKey(const Key('practice-demo'));
    await t.ensureVisible(demo);
    await t.pump();
    await t.tap(demo);
    await frames(t, 10);
    expect(find.byType(StrokeOrderPlayer), findsOneWidget);
    await t.tap(find.byKey(const Key('practice-demo-close')));
    await frames(t, 10);
    expect(find.byType(StrokeOrderPlayer), findsNothing);
    await t.tap(find.byKey(const Key('practice-swap')));
    await frames(t, 10);
    expect(find.byType(PracticeCanvas), findsNothing);
    expect(find.text('هیراگانا'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a word: item chips and the «next character» button respond', (t) async {
    await boot(t, '/academy/practice?char=${Uri.encodeQueryComponent('きゃ')}', phones[0]);
    expect(find.byKey(const Key('practice-item-1')), findsOneWidget);
    await t.tap(find.byKey(const Key('practice-item-1')));
    await t.pump();
    expect(t.widget<ChoiceChip>(find.byKey(const Key('practice-item-1'))).selected, isTrue);
    await t.tap(find.byKey(const Key('practice-item-0')));
    await t.pump();
    final canvas = t.getRect(find.byType(PracticeCanvas));
    await drawStroke(t, canvas, const Offset(0.2, 0.3), const Offset(0.8, 0.3));
    await t.tap(find.byKey(const Key('practice-check')));
    await frames(t, 20);
    final next = find.byKey(const Key('practice-next'));
    expect(next, findsOneWidget);
    expect(hitsItself(t, next), isTrue);
    await t.tap(next);
    await t.pump();
    expect(t.widget<ChoiceChip>(find.byKey(const Key('practice-item-1'))).selected, isTrue);
    expect(t.widget<PracticeCanvas>(find.byType(PracticeCanvas)).strokes, isEmpty);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('gesture exclusion covers only the canvas and is cleared on another tab / after check', (t) async {
    await boot(t, '/academy/practice?char=${Uri.encodeQueryComponent('十')}', phones[1]);
    final dpr = phones[1].$3;
    expect(exclusionCalls, isNotEmpty);
    final rects = exclusionCalls.last;
    expect(rects, hasLength(1));
    final r = (rects.first as List).cast<int>();
    final excl = Rect.fromLTRB(r[0] / dpr, r[1] / dpr, r[2] / dpr, r[3] / dpr);
    final canvas = t.getRect(find.byType(PracticeCanvas));
    expect((excl.left - canvas.left).abs(), lessThan(1.5));
    expect((excl.bottom - canvas.bottom).abs(), lessThan(1.5));
    for (final k in ['practice-undo', 'practice-clear', 'practice-check']) {
      expect(excl.overlaps(t.getRect(find.byKey(Key(k)))), isFalse, reason: '$k inside the exclusion rect');
    }
    // after a check the canvas is read-only: no exclusion
    await drawStroke(t, canvas, const Offset(0.15, 0.48), const Offset(0.85, 0.48));
    await t.tap(find.byKey(const Key('practice-check')));
    await frames(t, 8);
    expect(exclusionCalls.last, isEmpty);
    await t.tap(find.byKey(const Key('practice-clear')));
    await frames(t, 4);
    expect(exclusionCalls.last, isNotEmpty);
    // switch to the dictionary tab: the practice page stays alive offstage, its exclusion must go
    await t.tap(find.text('واژه‌نامه').last);
    await frames(t, 10);
    expect(exclusionCalls.last, isEmpty, reason: 'back gesture blocked on other tabs');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

}
