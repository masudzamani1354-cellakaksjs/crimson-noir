// Edge-to-edge: with a 48 dp system navigation bar (gesture / 3-button), the last item of every
// tab must end above the system bar AND the floating nav bar, and be hittable (not covered).
import 'dart:io';

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/core/widgets/cn_widgets.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

const double sysBar = 48; // dp
const Size screen = Size(432, 960); // dp (1080x2400 @2.5)

Future<void> frames(WidgetTester t, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> boot(WidgetTester t, String location, {int seed = 0}) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.5;
  t.view.viewPadding = const FakeViewPadding(bottom: sysBar * 2.5);
  t.view.padding = const FakeViewPadding(bottom: sysBar * 2.5);
  addTearDown(t.view.reset);
  await t.runAsync(() async {
    final env = await buildTestEnv();
    for (var i = 0; i < seed; i++) {
      await env.services.db.addHistory(TranslationResult.fromJson(sampleResultJson('テスト$i 終わりの行')), mode: 'standard');
    }
  });
  await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
  await frames(t);
}

/// Visible pieces of a list item: text, icons, cards, buttons, chips.
bool _isItem(Widget w) =>
    w is Text || w is Icon || w is PressableCard || w is DecoratedBox || w is ButtonStyleButton || w is RawChip;

/// Scrolls the page's main list to its end and checks its bottom-most text.
Future<void> expectLastItemClear(WidgetTester t, {required bool shell}) async {
  final scrollable = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
  for (var i = 0; i < 30; i++) {
    final pos = t.state<ScrollableState>(scrollable).position;
    if (pos.extentAfter <= 0) break;
    await t.drag(scrollable, const Offset(0, -600));
    await frames(t, 3);
  }
  await frames(t, 10);
  final limit = screen.height - sysBar - (shell ? kFloatingNavHeight : 0);
  Element? last;
  var lastBottom = -1.0;
  for (final e in find.descendant(of: scrollable, matching: find.byWidgetPredicate(_isItem)).evaluate()) {
    final box = e.renderObject as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) continue;
    final r = box.localToGlobal(Offset.zero) & box.size;
    if (r.top >= screen.height || r.height == 0) continue;
    if (r.bottom > lastBottom) {
      lastBottom = r.bottom;
      last = e;
    }
  }
  expect(last, isNotNull);
  final w = last!.widget;
  final text = w is Text ? (w.data ?? '(rich text)') : w.runtimeType.toString();
  expect(lastBottom, lessThanOrEqualTo(limit), reason: '"$text" ends at $lastBottom, below the bars (limit $limit)');
  expect(find.byWidget(last.widget).hitTestable(), findsWidgets, reason: '"$text" is covered by a bar');
}

void main() {
  setUp(TranslatorController.resetShared);
  setUpAll(() {
    RomajiEngine.instance.useWorker = false;
    final asset = File('assets/db/dict.sqlite.gz');
    if (asset.existsSync()) {
      final dir = Directory.systemTemp.createTempSync('cn_insets');
      final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
      DictDb.debugUse(DictDb.openFile(f.path));
    }
    UserStore.debugUse(UserStore.inMemory());
  });

  test('cnBottomInset adds the system bar and the floating nav bar', () {
    expect(kFloatingNavHeight, greaterThanOrEqualTo(66));
  });

  for (final (route, shell, seed) in [
    ('/', true, 3),
    ('/translator', true, 0),
    ('/academy', true, 0),
    ('/academy/hiragana', true, 0),
    ('/history', true, 12),
    ('/settings', false, 0),
    ('/reports', false, 0),
  ]) {
    testWidgets('$route: last item is above the system bar${shell ? ' and the floating nav bar' : ''}', (t) async {
      await boot(t, route, seed: seed);
      await expectLastItemClear(t, shell: shell);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });
  }

  testWidgets('/academy/kanji and /academy/practice: last item is above both bars', (t) async {
    if (!File('assets/db/dict.sqlite.gz').existsSync()) return;
    for (final r in ['/academy/kanji', '/academy/practice']) {
      await boot(t, r);
      await expectLastItemClear(t, shell: true);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    }
  });

  testWidgets('/dictionary: last item is above both bars', (t) async {
    if (!File('assets/db/dict.sqlite.gz').existsSync()) return;
    await boot(t, '/dictionary');
    await expectLastItemClear(t, shell: true);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('without the floating nav scope only the system bar is added', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.5;
    t.view.viewPadding = const FakeViewPadding(bottom: 120);
    addTearDown(t.view.reset);
    late double plain, inShell;
    await t.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Builder(builder: (c) {
              plain = cnBottomInset(c);
              return const SizedBox();
            }),
            FloatingNavScope(
              child: Builder(builder: (c) {
                inShell = cnBottomInset(c);
                return const SizedBox();
              }),
            ),
          ],
        ),
      ),
    );
    expect(plain, 48 + 16);
    expect(inShell, 48 + kFloatingNavHeight + 16);
  });
}
