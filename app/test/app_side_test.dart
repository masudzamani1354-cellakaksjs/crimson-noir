// «کشوهای جدا»: the Persian-speaker side and the Japanese-speaker side are separate. Each side shows only its
// own features (Home, Academy, router), no screen has a direction switch, Settings «زبان من» is the only way to
// switch, the first-run picker asks once — in every theme, light and dark, phone and desktop widths.
import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

Future<void> frames(WidgetTester t, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> boot(WidgetTester t, String location, {AppSide side = AppSide.fa, bool chosen = true, Size size = const Size(1080, 2400)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 2.5;
  addTearDown(t.view.reset);
  AppSideController.I.debugSet(side, chosen: chosen);
  addTearDown(() => AppSideController.I.debugSet(AppSide.fa, chosen: true));
  await t.runAsync(() async => buildTestEnv());
  await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
  await frames(t);
}

/// Replace the app with an empty box, then let pending entrance-animation delays run out.
Future<void> unmountAndDrain(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 3));
}

bool _hasFa(String s) => RegExp(r'[\u0600-\u06ff]').hasMatch(s);

void main() {
  group('registry', () {
    test('each side has its own features; shared ones on both', () {
      final fa = SideFeatures.forSide(AppSide.fa).map((f) => f.id).toSet();
      final ja = SideFeatures.forSide(AppSide.ja).map((f) => f.id).toSet();
      expect(fa, containsAll(['hiragana', 'katakana', 'kanji', 'grammar', 'slang', 'conversation', 'dictionary']));
      expect(ja, containsAll(['slang', 'conversation', 'dictionary', 'study', 'settings']));
      expect(ja.intersection({'hiragana', 'katakana', 'kanji', 'writing', 'grammar', 'phrasebook', 'dialogues', 'manga', 'my-sentence'}), isEmpty);
      // every Japanese-side title is Japanese (no Persian letters)
      for (final f in SideFeatures.forSide(AppSide.ja)) {
        expect(_hasFa(f.titleJa), isFalse, reason: f.id);
        expect(_hasFa(f.subtitleJa), isFalse, reason: f.id);
      }
    });

    test('routes of the other side are refused; shared and unclaimed routes allowed', () {
      expect(SideFeatures.allowed('/academy/hiragana', AppSide.ja), isFalse);
      expect(SideFeatures.allowed('/grammar', AppSide.ja), isFalse);
      expect(SideFeatures.allowed('/academy/hiragana', AppSide.fa), isTrue);
      expect(SideFeatures.allowed('/slang', AppSide.ja), isTrue);
      expect(SideFeatures.allowed('/settings', AppSide.ja), isTrue);
      expect(SideFeatures.allowed('/translator', AppSide.ja), isTrue);
      expect(SideFeatures.allowed('/academy', AppSide.ja), isTrue);
    });

    test('ruby markup helpers', () {
      expect(plainRuby('辞書《じしょ》を引《ひ》く'), '辞書（じしょ）を引（ひ）く');
      expect(rubyBase('辞書《じしょ》を引《ひ》く'), '辞書を引く');
      expect(rb('会話', 'かいわ'), '会話《かいわ》');
    });

    test('side is saved and older learn.side is taken over', () async {
      SharedPreferences.setMockInitialValues({'learn.side': 'ja'});
      await AppSideController.I.load();
      expect(AppSideController.I.value, AppSide.ja);
      expect(AppSideController.I.chosen, isFalse);
      await AppSideController.I.set(AppSide.fa);
      final p = await SharedPreferences.getInstance();
      expect(p.getString(AppSideController.kSide), 'fa');
      expect(p.getBool(AppSideController.kChosen), isTrue);
      AppSideController.I.debugSet(AppSide.fa, chosen: true);
    });
  });

  testWidgets('Persian side home: Japanese-learning features, Persian UI, RTL', (t) async {
    await boot(t, '/');
    expect(find.text('ترجمه کن'), findsOneWidget);
    expect(Directionality.of(t.element(find.text('ترجمه کن'))), TextDirection.rtl);
    // the course card sits in the middle of Home (2026-12-29), so the learning features may be below the first screen
    await t.scrollUntilVisible(find.byKey(const Key('home-feature-hiragana')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('home-feature-hiragana')), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('home-feature-grammar')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('home-feature-grammar')), findsOneWidget);
    await unmountAndDrain(t); // tiles scrolled in start flutter_animate delays (Future.delayed, not cancelled on dispose)
  });

  testWidgets('Japanese side home: only its own features, Japanese UI, LTR', (t) async {
    await boot(t, '/', side: AppSide.ja);
    expect(find.byKey(const Key('home-feature-hiragana')), findsNothing);
    expect(find.byKey(const Key('home-feature-grammar')), findsNothing);
    expect(find.byKey(const Key('home-feature-manga')), findsNothing);
    expect(find.byKey(const Key('home-feature-slang')), findsOneWidget);
    expect(findLabel('翻訳（ほんやく）する'), findsOneWidget);
    expect(find.text('ترجمه کن'), findsNothing);
    expect(Directionality.of(t.element(findLabel('翻訳（ほんやく）する'))), TextDirection.ltr);
    // nav labels are Japanese
    expect(find.text('まなぶ'), findsWidgets);
    expect(find.text('آکادمی'), findsNothing);
  });

  testWidgets('Japanese side academy shows only Persian-learning cards', (t) async {
    await boot(t, '/academy', side: AppSide.ja);
    expect(find.byKey(const Key('academy-ja')), findsOneWidget);
    expect(find.byKey(const Key('academy-section-writing')), findsNothing);
    await t.scrollUntilVisible(find.byKey(const Key('academy-ja-slang')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('academy-ja-slang')), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('academy-ja-study')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('academy-ja-study')), findsOneWidget);
    await unmountAndDrain(t);
  });

  testWidgets('a route of the other side falls back to Home', (t) async {
    await boot(t, '/academy/hiragana', side: AppSide.ja);
    expect(findLabel('翻訳（ほんやく）する'), findsOneWidget);
  });

  testWidgets('first run: picker, then the chosen side', (t) async {
    await boot(t, '/side-setup', chosen: false);
    expect(find.byKey(const Key('side-setup')), findsOneWidget);
    await t.tap(find.byKey(const Key('side-pick-ja')));
    await frames(t, 3);
    await t.tap(find.byKey(const Key('side-setup-go')));
    await frames(t);
    expect(AppSideController.I.value, AppSide.ja);
    expect(AppSideController.I.chosen, isTrue);
  });

  testWidgets('settings «زبان من» switches the whole app', (t) async {
    await boot(t, '/settings');
    expect(find.byKey(const Key('settings-side')), findsOneWidget);
    await t.tap(find.byKey(const Key('settings-side')));
    await frames(t, 6);
    await t.tap(find.byKey(const Key('side-pick-ja')));
    await frames(t, 12);
    expect(AppSideController.I.value, AppSide.ja);
    expect(findLabel('翻訳（ほんやく）する'), findsOneWidget, reason: 'lands on the Japanese-side Home');
    expect(find.text('ترجمه کن'), findsNothing);
  });

  testWidgets('no direction switch on slang or the learning tools, either side', (t) async {
    for (final side in AppSide.values) {
      await boot(t, '/slang', side: side);
      expect(find.byKey(const Key('slang-direction')), findsNothing);
      await boot(t, '/study', side: side);
      expect(find.byKey(const Key('learner-side')), findsNothing);
    }
  });

  testWidgets('every theme, light and dark, phone and desktop: both homes render without errors', (t) async {
    for (final pal in cnThemes) {
      for (final dark in [true, false]) {
        ThemeController.I.debugReset(palette: pal, dark: dark);
        for (final side in AppSide.values) {
          for (final size in const [Size(1080, 2400), Size(3600, 2250)]) {
            await boot(t, '/', side: side, size: size);
            expect(t.takeException(), isNull, reason: '${pal.id} ${dark ? 'dark' : 'light'} $side $size');
          }
        }
      }
    }
    ThemeController.I.debugReset();
  });
}
