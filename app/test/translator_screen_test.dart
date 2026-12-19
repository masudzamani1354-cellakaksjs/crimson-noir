import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/core/api/api_errors.dart' as errs;
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/features/manga/manga_screen.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

Future<void> settle(WidgetTester t, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> pumpTranslator(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: '/translator')));
  await settle(tester);
}

void main() {
  setUp(TranslatorController.resetShared);

  testWidgets('shows centered input, direction selector, toggles and translate button', (tester) async {
    late TestEnv env;
    await tester.runAsync(() async => env = await buildTestEnv());
    await pumpTranslator(tester);
    expect(find.byKey(const Key('translator-input')), findsOneWidget);
    expect(find.byKey(const Key('direction-selector')), findsOneWidget);
    expect(find.byKey(const Key('literal-switch')), findsOneWidget);
    expect(find.byKey(const Key('translate-button')), findsOneWidget);
    expect(find.text('خودکار'), findsOneWidget);
    // register toggle only for FA→JA
    expect(find.byKey(const Key('register-toggle')), findsNothing);
    await tester.tap(find.text('فارسی→ژاپنی'));
    await settle(tester, 4);
    expect(find.byKey(const Key('register-toggle')), findsOneWidget);
    expect(env.services.settings.direction, 'fa-ja');
  });

  testWidgets('input is persisted as a draft', (tester) async {
    await tester.runAsync(() async => buildTestEnv());
    await pumpTranslator(tester);
    await tester.enterText(find.byKey(const Key('translator-input')), 'こんにちは');
    await settle(tester, 6); // > 400ms debounce
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('draft:translator'), 'こんにちは');
  });

  testWidgets('translate shows sections A–F and stores history', (tester) async {
    late TestEnv env;
    await tester.runAsync(() async => env = await buildTestEnv());
    await pumpTranslator(tester);
    await tester.enterText(find.byKey(const Key('translator-input')), 'こんにちは、元気？');
    await settle(tester, 2);
    await tester.tap(find.byKey(const Key('translate-button')));
    await settle(tester, 20);
    expect(env.api.translateCalls.single.text, 'こんにちは、元気？');
    expect(find.text('متن اصلی'), findsOneWidget);
    expect(find.text('متن ژاپنی و روماجی'), findsOneWidget);
    expect(find.text('ترجمه‌ی فارسی'), findsOneWidget);
    expect(find.text('بند به بند'), findsOneWidget);
    expect(find.text('تحلیل واژه‌به‌واژه'), findsOneWidget);
    expect(find.text('جایگزین‌ها و سبک‌ها'), findsOneWidget);
    expect(find.byType(RomajiText), findsWidgets);
    late int n;
    await tester.runAsync(() async => n = await env.services.db.historyCount());
    expect(n, 1);
  });

  testWidgets('offline: request is queued, Persian message shown, input kept', (tester) async {
    late TestEnv env;
    await tester.runAsync(() async => env = await buildTestEnv(online: false));
    await pumpTranslator(tester);
    await tester.enterText(find.byKey(const Key('translator-input')), '猫が好き');
    await settle(tester, 2);
    await tester.tap(find.byKey(const Key('translate-button')));
    await settle(tester, 10);
    expect(env.api.translateCalls, isEmpty);
    expect(find.byKey(const Key('queued-message')), findsOneWidget);
    expect(find.textContaining('اینترنت قطع است'), findsWidgets);
    expect(env.services.queue.pendingCount, 1);
    expect(TranslatorController.standard.input.text, '猫が好き');
  });

  testWidgets('server unreachable during translate → queued (not lost)', (tester) async {
    late TestEnv env;
    await tester.runAsync(() async => env = await buildTestEnv());
    env.api.failQueue.add(errs.ApiErrorKind.serverUnreachable);
    await pumpTranslator(tester);
    await tester.enterText(find.byKey(const Key('translator-input')), '犬');
    await settle(tester, 2);
    await tester.tap(find.byKey(const Key('translate-button')));
    await settle(tester, 10);
    expect(find.textContaining('فیلترشکن'), findsWidgets);
    expect(env.services.queue.pendingCount, 1);
  });

  test('manga line parsing', () {
    final a = parseDialogueLine('ナルト：俺は火影になる！');
    expect(a.speaker, 'ナルト');
    expect(a.text, '俺は火影になる！');
    final b = parseDialogueLine('サクラ「バカじゃないの？」');
    expect(b.speaker, 'サクラ');
    expect(b.kind, LineKind.dialogue);
    expect(parseDialogueLine('ドキドキ').kind, LineKind.sfx);
    expect(parseDialogueLine('（どうしよう…）').kind, LineKind.monologue);
    expect(detectHonorifics('先輩、たくさんありがとう！').map((h) => h.term), ['先輩']);
  });

  test('sentence splitting keeps closing quotes', () {
    expect(splitJapaneseSentences('「行くよ。」彼は言った。本当？'), ['「行くよ。」', '彼は言った。', '本当？']);
  });

  test('TranslationResult sides for fa→ja', () {
    final r = TranslationResult.fromJson(sampleResultJson('سلام', direction: 'fa-ja'));
    expect(r.isFaToJa, isTrue);
    expect(r.japanese, 'こんにちは。');
    expect(r.persian, 'سلام');
  });
}
