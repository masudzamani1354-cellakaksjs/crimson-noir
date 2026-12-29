// «اصطلاحات» screen:
//  • renders in EVERY registered theme, light and dark, with no exception, and the texts it paints are readable:
//    headwords / meanings / chip labels reach WCAG AA (4.5:1) on the colour they sit on, all from theme tokens;
//  • the full Japanese pack (all entries) scrolls end to end through a lazy list (only a screenful of tiles is built);
//  • categories, search, favourites, direction switch (Persian pack), detail sheet with reading/romaji/Finglish and
//    sources, quiz flow;
//  • desktop width: the detail opens as a dialog and the page is centred.
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'slang_pack_test.dart' show DiskBundle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SlangStore store;
  late Directory tmp;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = Directory.systemTemp.createTempSync('cn-slang-ui-');
    store = SlangStore(bundle: DiskBundle(), supportDir: () async => tmp, baseUrl: () => '', fetch: (u) async => throw StateError('offline'));
    // packs parsed once with real async (outside the fake clock), as the app does off the UI thread
    await store.load('slang-ja');
    await store.load('slang-fa');
    await store.favorites();
  });

  tearDownAll(() {
    tmp.deleteSync(recursive: true);
    ThemeController.I.debugReset();
  });

  Widget app() => MaterialApp(theme: CNTheme.dark(), home: SlangScreen(store: store));

  Future<void> pump(WidgetTester tester, {Size size = const Size(1080, 2200)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Color? textColor(WidgetTester tester, Finder f) {
    final rt = tester.widget<RichText>(find.descendant(of: f, matching: find.byType(RichText)).first);
    return rt.text.style?.color;
  }

  testWidgets('every theme × light/dark: renders, texts readable (AA) and taken from the theme', (tester) async {
    var variants = 0;
    for (final pal in cnThemes) {
      for (final dark in [true, false]) {
        ThemeController.I.debugReset(palette: pal, dark: dark);
        await pump(tester);
        expect(tester.takeException(), isNull, reason: '${pal.id} dark=$dark');
        final t = ThemeController.I.tokens;
        // headword and meaning on the card surface
        final word = textColor(tester, find.byKey(const Key('slang-word')).first)!;
        expect(word, CN.text, reason: '${pal.id} $dark headword colour from tokens');
        expect(ThemeTokens.contrast(word, t.surface), greaterThanOrEqualTo(4.5), reason: '${pal.id} $dark headword');
        // selected category chip: button text on primary; unselected: text on raised surface
        final sel = textColor(tester, find.descendant(of: find.byKey(const Key('slang-cat-all')), matching: find.byKey(const Key('slang-cat-label'))))!;
        expect(sel, CN.onPrimary);
        expect(ThemeTokens.contrast(sel, t.primary), greaterThanOrEqualTo(4.5), reason: '${pal.id} $dark selected chip');
        final un = textColor(tester, find.descendant(of: find.byKey(const Key('slang-cat-youth')), matching: find.byKey(const Key('slang-cat-label'))))!;
        expect(un, CN.text);
        expect(ThemeTokens.contrast(un, t.surfaceHigh), greaterThanOrEqualTo(4.5), reason: '${pal.id} $dark chip');
        // secondary text tier (reading / romaji, notice) stays readable
        expect(ThemeTokens.contrast(t.textSecondary, t.surface), greaterThanOrEqualTo(4.5), reason: '${pal.id} $dark dim text');
        variants++;
      }
    }
    expect(variants, cnThemes.length * 2);
    ThemeController.I.debugReset();
  });

  testWidgets('full pack scrolls end to end through a lazy list', (tester) async {
    await pump(tester);
    final n = store.pack('slang-ja')!.entries.length;
    expect(n, greaterThanOrEqualTo(400));
    // lazily built: only about a screenful of tiles exist
    final built = find.byKey(const Key('slang-word')).evaluate().length;
    expect(built, lessThan(40));
    final list = find.byKey(const Key('slang-list'));
    var guard = 0;
    // no age group chosen in this test: explicit (18+) entries are hidden, so the last visible one is the target
    final last = store.pack('slang-ja')!.visibleFor(14).last.word;
    while (find.text(last).evaluate().isEmpty && guard++ < 400) {
      await tester.drag(list, const Offset(0, -1600));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text(last), findsWidgets);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('slang-word')).evaluate().length, lessThan(40));
  });

  testWidgets('category, search, favourite, detail and Persian direction', (tester) async {
    await pump(tester);
    // category: regional
    final catScroll = find.descendant(of: find.byKey(const Key('slang-categories')), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(find.byKey(const Key('slang-cat-regional')), 150, scrollable: catScroll);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('slang-cat-regional')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ちゃう'), findsOneWidget);
    expect(find.text('ヤバい'), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('slang-cat-all')), -150, scrollable: catScroll);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('slang-cat-all')));
    await tester.pump(const Duration(milliseconds: 300));
    // search by romaji without macron
    await tester.enterText(find.byKey(const Key('slang-search')), 'chuniby');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('中二病'), findsOneWidget);
    // favourite it, then filter favourites
    await tester.tap(find.byKey(const Key('slang-star-ja-2425740-1')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.isFavorite('ja-2425740-1'), isTrue);
    await tester.enterText(find.byKey(const Key('slang-search')), '');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('slang-fav-filter')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('中二病'), findsOneWidget);
    expect(find.text('ヤバい'), findsNothing);
    // detail sheet: reading, romaji, sources
    await tester.tap(find.text('中二病'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('slang-detail')), findsOneWidget);
    expect(find.text('ちゅうにびょう'), findsWidgets);
    expect(find.text('chūnibyō'), findsWidgets);
    expect(find.textContaining('JMdict'), findsWidgets);
    Navigator.of(tester.element(find.byKey(const Key('slang-detail')))).pop();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('slang-fav-filter')));
    await tester.pump(const Duration(milliseconds: 300));
    // «کشوهای جدا»: no direction switch on the screen; the Japanese-speaker side shows only the Persian pack
    expect(find.byKey(const Key('slang-direction')), findsNothing);
    expect(find.text('خفن'), findsNothing);
    AppSideController.I.debugSet(AppSide.ja);
    addTearDown(() => AppSideController.I.debugSet(AppSide.fa));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: SlangScreen(store: store)));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('خفن'), findsWidgets);
    expect(find.text('khafan'), findsWidgets);
    expect(find.text('ヤバい'), findsNothing, reason: 'Japanese pack never shows on the Japanese-speaker side');
    await tester.enterText(find.byKey(const Key('slang-search')), 'ナンパ');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('مخ زدن'), findsOneWidget);
    // detail: Japanese explanation and example with furigana on the harder kanji (口説《くど》く)
    await tester.tap(find.text('مخ زدن'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('slang-detail')), findsOneWidget);
    expect(find.text('くど'), findsWidgets);
    expect(find.byKey(const Key('ruby')), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quiz: answer, feedback, next, score', (tester) async {
    final pack = store.pack('slang-ja')!;
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: SlangQuizScreen(pack: pack, category: 'youth', seed: 11)));
    await tester.pump(const Duration(milliseconds: 400));
    for (var q = 0; q < 10; q++) {
      await tester.tap(find.byKey(const Key('slang-choice-0')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('slang-quiz-next')));
      // AnimatedSwitcher drops the old question one frame after its fade ends
      for (var k = 0; k < 4; k++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }
    expect(find.byKey(const Key('slang-quiz-score')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop width: centred page, detail as a dialog', (tester) async {
    await pump(tester, size: const Size(2800, 1800)); // 1400 × 900 logical
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('ヤバい'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byKey(const Key('slang-detail')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
