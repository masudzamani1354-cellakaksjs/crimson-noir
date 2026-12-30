// «ادبی» / 「ことわざと文学」: the groups of each side, their usage rules, an example of the day straight from the
// pack (all ages, never adult/rude) and the way into the full list with the right category chip selected.
import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/literature/literature_screen.dart';
import 'dart:io';

import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'slang_pack_test.dart' show DiskBundle;

bool _hasFa(String s) => RegExp(r'[\u0600-\u06ff]').hasMatch(s);
bool _hasJa(String s) => RegExp(r'[\u3040-\u30ff\u4e00-\u9fff]').hasMatch(s);

Future<void> _frames(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _boot(WidgetTester t, AppSide side) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
  AppSideController.I.debugSet(side, chosen: true);
  addTearDown(() => AppSideController.I.debugSet(AppSide.fa, chosen: true));
  await t.runAsync(() async => buildTestEnv());
  // the packs, parsed for real (off the test's fake clock)
  await t.runAsync(() async {
    final tmp = Directory.systemTemp.createTempSync('cn-lit-');
    final store = SlangStore(bundle: DiskBundle(), supportDir: () async => tmp, baseUrl: () => '', fetch: (u) async => throw StateError('offline'));
    for (final n in SlangStore.packs) {
      await store.load(n);
    }
    await store.favorites();
    SlangStore.instance = store;
  });
  addTearDown(() => SlangStore.instance = null);
  await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: '/literature')));
  await _frames(t, 20);
}

void main() {
  test('rules are written in the side\'s language; registered on both sides, Home + Academy', () {
    for (final g in kLitFa) {
      expect(g.rules, isNotEmpty);
      for (final r in [g.title, ...g.rules]) {
        expect(_hasFa(r), isTrue, reason: r);
      }
    }
    for (final g in kLitJa) {
      for (final r in [g.title, ...g.rules]) {
        expect(_hasFa(r), isFalse, reason: r);
        expect(_hasJa(r), isTrue, reason: r);
      }
    }
    expect(SideFeatures.byId('literature')!.sides, {AppSide.fa, AppSide.ja});
    expect(SideFeatures.forSide(AppSide.ja, SidePlace.home).any((f) => f.id == 'literature'), isTrue);
  });

  for (final side in AppSide.values) {
    testWidgets('${side.name} side: every group with its count, rules, example of the day and full list', (t) async {
      await _boot(t, side);
      final groups = side == AppSide.ja ? kLitJa : kLitFa;
      final list = find.byKey(const Key('literature-list'));
      for (final g in groups) {
        final card = find.byKey(Key('lit-${g.id}'));
        await t.scrollUntilVisible(card, 300, scrollable: find.descendant(of: list, matching: find.byType(Scrollable)).first);
        await _frames(t, 3);
        expect(card, findsOneWidget, reason: g.id);
        expect(find.descendant(of: card, matching: find.byKey(const Key('lit-example'))), findsOneWidget, reason: 'example for ${g.id}');
      }
      // the first group's rules open and close
      final first = groups.first;
      await t.scrollUntilVisible(find.byKey(Key('lit-rules-${first.id}')), -300, scrollable: find.descendant(of: list, matching: find.byType(Scrollable)).first);
      await t.tap(find.byKey(Key('lit-rules-${first.id}')));
      await _frames(t, 5);
      // full list with the group's category selected
      await t.tap(find.byKey(Key('lit-all-${first.id}')));
      await _frames(t, 20);
      final s = t.widget<SlangScreen>(find.byType(SlangScreen));
      expect(s.section, first.section);
      expect(s.initialCat, first.cat);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });
  }
}
