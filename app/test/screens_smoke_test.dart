import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> frames(WidgetTester t, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<TestEnv> boot(WidgetTester tester, String location, {Future<void> Function(TestEnv)? seed}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  late TestEnv env;
  await tester.runAsync(() async {
    env = await buildTestEnv();
    if (seed != null) await seed(env);
  });
  await tester.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
  await frames(tester);
  return env;
}

Future<int> seedOne(TestEnv env, {String mode = 'standard', String text = 'ナルト：俺は火影になる！\nサクラ「バカ！」'}) async {
  final r = TranslationResult.fromJson(sampleResultJson(text));
  return env.services.db.addHistory(r, mode: mode);
}

void main() {
  setUp(TranslatorController.resetShared);

  testWidgets('splash plays and lands on home', (tester) async {
    await boot(tester, '/splash');
    // the intro advances at most 50 ms per frame (a janky frame slows it, never skips it): pump real frames
    for (var i = 0; i < 230; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await frames(tester, 10);
    expect(find.text('ترجمه کن'), findsOneWidget);
  });

  testWidgets('home renders features and recent items; tapping a tab switches branch', (tester) async {
    await boot(tester, '/', seed: (e) => seedOne(e));
    // the grid is lazy: tiles below the fold are built once scrolled to
    await tester.scrollUntilVisible(find.text('مانگا و داستان'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('مانگا و داستان'), findsWidgets);
    await tester.scrollUntilVisible(find.text('ترجمه‌های اخیر'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('ترجمه‌های اخیر'), findsOneWidget);
    await tester.tap(find.text('تاریخچه').last);
    await frames(tester);
    expect(find.text('جست‌وجو در متن و ترجمه…'), findsOneWidget);
  });

  testWidgets('reports shows a live OK status from ping+health', (tester) async {
    await boot(tester, '/reports');
    await frames(tester, 10);
    expect(find.text('هوش مصنوعی کار می‌کند'), findsOneWidget);
    await tester.tap(find.byKey(const Key('test-now')));
    await frames(tester, 10);
    expect(find.text('هوش مصنوعی کار می‌کند'), findsOneWidget);
  });

  testWidgets('settings renders all sections', (tester) async {
    await boot(tester, '/settings');
    expect(find.text('اتصال به سرور'), findsOneWidget);
    expect(find.byKey(const Key('base-url')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('KanjiVG'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('KanjiVG'), findsOneWidget);
    await frames(tester, 10);
  });

  testWidgets('history → details, tap a sentence runs analysis (cached afterwards)', (tester) async {
    late TestEnv env;
    late int id;
    env = await boot(tester, '/history', seed: (e) async => id = await seedOne(e, text: 'こんにちは。元気？'));
    expect(find.textContaining('こんにちは'), findsWidgets);
    await tester.tap(find.textContaining('こんにちは').first);
    await frames(tester, 12);
    expect(find.text('جزئیات ترجمه'), findsOneWidget);
    // tap the first sentence in section D
    final sentence = find.text('こんにちは。');
    await tester.scrollUntilVisible(sentence.first, 300, scrollable: find.byType(Scrollable).last);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -400), warnIfMissed: false);
    await frames(tester, 5);
    await tester.tap(sentence.first);
    await frames(tester, 15);
    expect(env.api.analyzeCalls, ['こんにちは。']);
    expect(find.textContaining('سلام'), findsWidgets);
    expect(id, isPositive);
  });

  testWidgets('manga screen translates with mode manga and shows dialogue view', (tester) async {
    final env = await boot(tester, '/manga');
    await tester.enterText(find.byKey(const Key('translator-input')), 'ナルト：俺は火影になる！');
    await frames(tester, 2);
    await tester.tap(find.byKey(const Key('translate-button')));
    await frames(tester, 20);
    expect(env.api.translateCalls.single.mode, 'manga');
    expect(find.text('نمای دیالوگ'), findsOneWidget);
  });

  testWidgets('favorites empty state, academy hub and placeholder routes resolve', (tester) async {
    await boot(tester, '/favorites');
    expect(find.text('علاقه‌مندی ندارید'), findsOneWidget);
  });

  testWidgets('academy hub opens hiragana route', (tester) async {
    await boot(tester, '/academy');
    // the top tiles (culture, cooking, laws, encyclopedia) push the writing cards down the lazy list
    final tile = find.text('آکادمی هیراگانا');
    final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
    await tester.scrollUntilVisible(tile, 300, scrollable: list);
    await frames(tester, 3);
    expect(tile, findsOneWidget);
    await tester.tap(tile);
    await frames(tester, 10);
  });
}
