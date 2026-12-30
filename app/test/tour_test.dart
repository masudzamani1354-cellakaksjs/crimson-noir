// First-run tour «راهنمای شروع» / 「はじめてガイド」: shown once after the pickers, every page in the side's own
// language, skippable, finished from the last page, opened again from Settings; cooking routes stay on their side.
import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart';
import 'package:crimson_noir/features/tour/first_run_tour.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

bool _hasFa(String s) => RegExp(r'[\u0600-\u06ff]').hasMatch(s);
bool _hasJa(String s) => RegExp(r'[\u3040-\u30ff\u4e00-\u9fff]').hasMatch(s);

Future<void> _frames(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _boot(WidgetTester t, String location, AppSide side) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
  AppSideController.I.debugSet(side, chosen: true);
  addTearDown(() => AppSideController.I.debugSet(AppSide.fa, chosen: true));
  await t.runAsync(() async => buildTestEnv());
  await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
  await _frames(t);
}

void main() {
  test('pages: Persian side in Persian, Japanese side in Japanese, same parts on both', () {
    expect(kTourFa.map((s) => s.id).toList(), kTourJa.map((s) => s.id).toList());
    for (final s in kTourFa) {
      expect(s.titleFa, isNotEmpty);
      expect(_hasFa(s.bodyFa), isTrue, reason: s.id);
      expect(_hasJa(s.titleFa + s.bodyFa + (s.whereFa ?? '')), isFalse, reason: s.id);
    }
    for (final s in kTourJa) {
      expect(s.titleJa, isNotEmpty);
      expect(_hasFa(s.titleJa + s.bodyJa + (s.whereJa ?? '')), isFalse, reason: s.id);
    }
  });

  test('pending only until marked done; never for a tool that did not restore it', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    FirstRunTour.restore(p);
    expect(FirstRunTour.pending, isTrue);
    expect(FirstRunTour.home(), '/tour');
    await FirstRunTour.markDone();
    expect(FirstRunTour.home(), '/');
    FirstRunTour.restore(await SharedPreferences.getInstance());
    expect(FirstRunTour.pending, isFalse);
    SharedPreferences.setMockInitialValues({});
    FirstRunTour.restore(await SharedPreferences.getInstance(), skip: true);
    expect(FirstRunTour.pending, isFalse);
  });

  for (final side in AppSide.values) {
    testWidgets('${side.name} side: walk every page, finish lands on Home and marks it seen', (t) async {
      await _boot(t, '/tour', side);
      final steps = side == AppSide.ja ? kTourJa : kTourFa;
      expect(find.byKey(const Key('tour')), findsOneWidget);
      expect(find.byKey(const Key('tour-back')), findsNothing);
      for (var i = 0; i < steps.length; i++) {
        expect(find.byKey(Key('tour-step-${steps[i].id}')), findsOneWidget);
        // nothing of the other language on screen
        for (final w in t.widgetList<Text>(find.descendant(of: find.byKey(const Key('tour')), matching: find.byType(Text)))) {
          final s = w.data ?? w.textSpan?.toPlainText() ?? '';
          expect(side == AppSide.ja ? _hasFa(s) : _hasJa(s), isFalse, reason: s);
        }
        await t.tap(find.byKey(const Key('tour-next')));
        await _frames(t, 6);
      }
      expect(find.byKey(const Key('tour')), findsNothing);
      final p = await t.runAsync(SharedPreferences.getInstance);
      expect(p!.getBool(FirstRunTour.kDone), isTrue);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });
  }

  testWidgets('skip on the first page ends it', (t) async {
    await _boot(t, '/tour', AppSide.fa);
    await t.tap(find.byKey(const Key('tour-skip')));
    await _frames(t, 6);
    expect(find.byKey(const Key('tour')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('Settings opens it again (Japanese side label in Japanese)', (t) async {
    await _boot(t, '/settings', AppSide.ja);
    final tile = find.byKey(const Key('settings-tour'));
    await t.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
    expect(find.descendant(of: tile, matching: find.byType(RubyLabel)), findsWidgets);
    await t.tap(tile);
    await _frames(t, 8);
    expect(find.byKey(const Key('tour-step-welcome')), findsOneWidget);
    await t.tap(find.byKey(const Key('tour-skip')));
    await _frames(t, 8);
    expect(find.byKey(const Key('settings-tour')), findsOneWidget, reason: 'back on Settings (popped, not sent Home)');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('Reports links to the side picker (item 69)', (t) async {
    await _boot(t, '/reports', AppSide.ja);
    final tile = find.byKey(const Key('settings-side'));
    await t.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('reports-side')), findsOneWidget);
    await t.tap(tile);
    await _frames(t, 8);
    expect(find.byType(BottomSheet), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  test('cooking routes belong to their side', () {
    expect(SideFeatures.allowed('/learn/cooking', AppSide.ja), isFalse);
    expect(SideFeatures.allowed('/ja/learn/cooking', AppSide.fa), isFalse);
    expect(SideFeatures.allowed('/learn/cooking', AppSide.fa), isTrue);
    expect(SideFeatures.allowed('/ja/learn/cooking', AppSide.ja), isTrue);
    // a side-only tree stays on its side even for a route nobody registered yet
    expect(SideFeatures.allowed('/ja/learn/new-thing', AppSide.fa), isFalse);
    expect(SideFeatures.allowed('/learn/new-thing', AppSide.ja), isFalse);
    expect(SideFeatures.allowed('/tour', AppSide.ja), isTrue);
  });
}
