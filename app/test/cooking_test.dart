// Culture → Cooking (lib/features/cooking): «آشپزی ژاپنی» (Persian side, Japanese sweets and dishes) and 「イラン料理」
// (Japanese side, Iranian sweets and dishes with furigana). Pack validators (≥50 per category per side, sources on every
// recipe, author + licence + file page on every photo and the thumbnail bundled, kana-only readings, each side in its
// own language, the one-kanji furigana regression of 2026-12-29, Hepburn romaji), the logic (filters, search folding,
// servings scaler, amounts, durations) and widget tests of both screens: list, search, category and diet filters,
// recipe detail with the scaler, step mode with the timer, favourites; phone and desktop, light and dark.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart';
import 'package:crimson_noir/features/cooking/cooking_logic.dart';
import 'package:crimson_noir/features/cooking/cooking_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> readPack(String n) => jsonDecode(File('assets/content/$n.json').readAsStringSync()) as Map<String, dynamic>;

final _persian = RegExp(r'[\u0600-\u06FF]');
final _kanaOnly = RegExp(r'^[\u3041-\u309F\u30A0-\u30FFー・]+$');
final _rubyReading = RegExp(r'《([^》]*)》');

List<Map<String, dynamic>> entries(Map<String, dynamic> p) => (p['entries'] as List).cast<Map<String, dynamic>>();

/// All Japanese text of an entry that may carry furigana.
String jaText(Map<String, dynamic> e) => [
      e['name_ja'],
      e['about'],
      e['alcohol_note'],
      e['halal_note'],
      for (final i in (e['ingredients'] as List).cast<Map>()) '${i['n']} ${i['note'] ?? ''}',
      for (final s in (e['steps'] as List).cast<Map>()) s['t'],
      ...(e['tips'] as List),
      for (final s in (e['subs'] as List).cast<Map>()) '${s['item']} ${s['use']}',
    ].whereType<String>().join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fa = readPack('cooking_fa');
  final ja = readPack('cooking_ja');

  test('rubyJoin: kanji read one by one become one ruby group for drawing', () {
    expect(rubyJoin('イランの長《ちょう》粒《りゅう》米《まい》'), 'イランの長粒米《ちょうりゅうまい》');
    expect(rubyJoin('サフラン液《えき》少《しょう》々《しょう》と混《ま》ぜて'), 'サフラン液少々《えきしょうしょう》と混《ま》ぜて');
    expect(rubyJoin('米《こめ》を洗《あら》う'), '米《こめ》を洗《あら》う');
  });

  group('packs', () {
    test('Persian text writes decimals with «٫» (۱٫۵), never «۱.۵»', () {
      final raw = File('assets/content/cooking_fa.json').readAsStringSync();
      expect(RegExp(r'[۰-۹]\.[۰-۹]').allMatches(raw).map((m) => m[0]).toList(), isEmpty);
      expect(raw.contains('۱٫۵'), isTrue);
    });

    for (final (name, pack, prefix) in [('cooking_fa', fa, 'jp'), ('cooking_ja', ja, 'ir')]) {
      test('$name: at least 50 sweets and 50 dishes, unique ids, servings/minutes/difficulty, steps', () {
        final es = entries(pack);
        expect(es.where((e) => e['cat'] == 'sweet').length, greaterThanOrEqualTo(50));
        expect(es.where((e) => e['cat'] == 'dish').length, greaterThanOrEqualTo(50));
        final ids = <String>{};
        for (final e in es) {
          final id = e['id'] as String;
          expect(ids.add(id), isTrue, reason: 'duplicate $id');
          expect(id, startsWith('$prefix.'));
          expect(e['serves'], inInclusiveRange(1, 60), reason: id);
          expect(e['minutes'], greaterThan(0), reason: id);
          expect(e['difficulty'], inInclusiveRange(1, 3), reason: id);
          expect((e['about'] as String).trim(), isNotEmpty, reason: id);
          expect((e['ingredients'] as List), isNotEmpty, reason: id);
          expect((e['steps'] as List).length, greaterThanOrEqualTo(2), reason: id);
          if (e['pork'] == true) expect(e['halal_note'], isA<String>(), reason: '$id: pork needs the halal way');
          if (e['veg'] == true) expect((e['allergens'] as List).any((a) => a == 'fish' || a == 'shellfish'), isFalse, reason: id);
        }
      });

      test('$name: every recipe has sources (https, titled)', () {
        for (final e in entries(pack)) {
          final src = (e['sources'] as List).cast<Map>();
          expect(src, isNotEmpty, reason: e['id']);
          for (final s in src) {
            expect(s['url'], startsWith('https://'), reason: e['id']);
            expect((s['title'] as String).trim(), isNotEmpty, reason: e['id']);
          }
        }
      });

      test('$name: every photo names its author and licence, links the file page, and its thumbnail is bundled', () {
        for (final e in entries(pack).where((e) => e['photo'] != null)) {
          final ph = e['photo'] as Map;
          expect((ph['author'] as String).trim(), isNotEmpty, reason: e['id']);
          expect(ph['license'], matches(RegExp(r'^(CC0|CC BY(-SA)? [0-9.]+( [a-z]{2})?|Public domain)$')), reason: '${e['id']} ${ph['license']}');
          // a public-domain file has no licence deed to link; every other licence links its deed
          if (ph['license'] != 'Public domain') expect(ph['license_url'], startsWith('http'), reason: e['id']);
          expect(ph['page'], startsWith('https://commons.wikimedia.org/wiki/File:'), reason: e['id']);
          // a photo used only as a crop of the original (shami: the original also shows a person) has no full-size download
          if (ph['full'] != null) expect(ph['full'], startsWith('https://'), reason: e['id']);
          expect(File(ph['thumb'] as String).existsSync(), isTrue, reason: '${e['id']} ${ph['thumb']}');
        }
      });
    }

    test('photos: every Japanese dish on the Persian side has one; the Iranian side at least 88', () {
      expect(entries(fa).every((e) => e['photo'] != null), isTrue);
      expect(entries(ja).where((e) => e['photo'] != null).length, greaterThanOrEqualTo(88));
    });

    test('each side speaks its own language', () {
      for (final e in entries(fa)) {
        expect(_persian.hasMatch('${e['about']} ${e['name_fa']}'), isTrue, reason: e['id']);
        expect(e['reading'], matches(_kanaOnly), reason: e['id']);
      }
      for (final e in entries(ja)) {
        expect(_persian.hasMatch(jaText(e)), isFalse, reason: '${e['id']}: Persian script on the Japanese side');
        expect(_persian.hasMatch(e['name_fa'] as String), isTrue, reason: e['id']);
        expect(e['finglish'], matches(RegExp(r"^[a-z][a-z\- ']*$")), reason: e['id']);
      }
    });

    test('readings are kana only: furigana on both sides and the Persian side\'s name readings', () {
      for (final e in [...entries(fa), ...entries(ja)]) {
        for (final m in _rubyReading.allMatches((e['id'] as String).startsWith('ir.') ? jaText(e) : e['name_ja'] as String)) {
          expect(m[1], matches(_kanaOnly), reason: '${e['id']}: ${m[0]}');
        }
      }
    });

    test('furigana regression (one-kanji words read in context, 2026-12-29)', () {
      final text = entries(ja).map(jaText).join('\n');
      // as a word of its own; inside a compound (果実《じつ》, 縁《えん》起《ぎ》) these readings are right
      for (final bad in ['米《べい》', '柄《がら》', '鶏《にわとり》', '辛《つら》', '実《じつ》', '魚《ぎょ》', '梅《ばい》', '縁《えん》', '黄《こう》', '細《さい》', '形《けい》', '通《かよ》']) {
        final hits = RegExp('(?<![\u3400-\u9fff々》])${RegExp.escape(bad)}(?![\u3400-\u9fff々])').allMatches(text).map((m) => text.substring((m.start - 8).clamp(0, text.length), (m.end + 4).clamp(0, text.length))).toList();
        expect(hits, isEmpty, reason: bad);
      }
      expect(text, contains('米《こめ》を'));
      expect(text, contains('バスマティ米《まい》'));
      expect(text, contains('柄《え》で'));
      expect(text, contains('火を止《と》め'));
      // 分 after a number: ぷん after 1, 3, 4, 6, 8, 0; ふん after 2, 5, 7, 9
      for (final m in RegExp(r'([0-9])分《(ふん|ぷん)》').allMatches(text)) {
        expect(m[2], '134680'.contains(m[1]!) ? 'ぷん' : 'ふん', reason: m[0]);
      }
      // 店《てん》 only right after a noun (スパイス店, 食材店)
      for (final m in RegExp(r'(.)店《てん》').allMatches(text)) {
        expect(m[1], matches(RegExp(r'[\u30A0-\u30FF\u3400-\u9fff》]')), reason: m[0]);
      }
    });

    test('romaji: traditional Hepburn, ん before b/m/p is m', () {
      final byId = {for (final e in entries(fa)) e['id']: e['romaji']};
      expect(byId['jp.tempura'], 'tempura');
      for (final e in entries(fa)) {
        expect(e['romaji'], isNot(matches(RegExp(r'n[bmp]'))), reason: e['id']);
        expect(e['romaji'], matches(RegExp(r"^[a-zāīūēō' ]+$")), reason: e['id']);
      }
    });
  });

  group('logic', () {
    final fe = entries(fa);
    final je = entries(ja);

    test('filters: category, vegetarian, no pork, no alcohol, difficulty, time, favourites', () {
      expect(filterCooking(fe, const CookingFilter(cat: 'sweet')).every((e) => e['cat'] == 'sweet'), isTrue);
      expect(filterCooking(fe, const CookingFilter(veg: true)).every((e) => e['veg'] == true), isTrue);
      final noPork = filterCooking(fe, const CookingFilter(noPork: true));
      expect(noPork.length, lessThan(fe.length));
      expect(noPork.any((e) => e['pork'] == true), isFalse);
      expect(filterCooking(fe, const CookingFilter(noAlcohol: true)).any((e) => e['alcohol'] == true), isFalse);
      expect(filterCooking(je, const CookingFilter(difficulty: 1)).every((e) => e['difficulty'] == 1), isTrue);
      expect(filterCooking(je, const CookingFilter(maxMinutes: 30)).every((e) => (e['minutes'] as num) <= 30), isTrue);
      expect(filterCooking(je, const CookingFilter(favOnly: true, favs: {'ir.chelow'})).map((e) => e['id']), ['ir.chelow']);
      expect(const CookingFilter().any, isFalse);
      expect(const CookingFilter(veg: true).any, isTrue);
    });

    test('search: Persian names folded (ي/ی, ك/ک, ZWNJ), kana, kanji, romaji and Finglish', () {
      expect(foldSearch('كيك'), foldSearch('کیک'));
      expect(foldSearch('ته‌چین'), foldSearch('ته چین'));
      expect(filterCooking(fe, const CookingFilter(query: 'tempura')).map((e) => e['id']), contains('jp.tempura'));
      expect(filterCooking(fe, const CookingFilter(query: 'てんぷら')).map((e) => e['id']), contains('jp.tempura'));
      expect(filterCooking(je, const CookingFilter(query: 'chelow')).map((e) => e['id']), contains('ir.chelow'));
      expect(filterCooking(je, const CookingFilter(query: 'チェロウ')).map((e) => e['id']), contains('ir.chelow'));
      expect(filterCooking(je, const CookingFilter(query: 'サフラン')).length, greaterThan(10));
      expect(filterCooking(je, const CookingFilter(query: 'zzzz-nothing')), isEmpty);
    });

    test('servings scaler and amounts in each language', () {
      expect(scaleQty(400, 4, 2), 200);
      expect(scaleQty(null, 4, 8), isNull);
      expect(formatQty(1.5, 'tbsp'), '1½');
      expect(formatQty(0.25, 'tsp'), '¼');
      expect(formatQty(0.66, 'tsp'), '2/3'); // no ⅔ glyph: the Japanese font has none
      expect(formatQty(1.33, 'tbsp'), '1 1/3');
      expect(formatQty(213, 'g'), '215');
      expect(formatQty(12.4, 'g'), '12');
      expect(formatQty(1.5, 'tbsp', faNum: true), '۱½');
      expect(formatQty(2.5, 'g', faNum: true), '۲٫۵'); // Persian decimal separator, never «.»
      expect(formatQty(1.4, 'tbsp', faNum: true), '۱٫۴'); // no fraction glyph near .4
      expect(amountText({'q': 2, 'u': 'tbsp'}, 4, 6, true), '大さじ3');
      expect(amountText({'q': 200, 'u': 'g'}, 4, 2, true), '100g');
      expect(amountText({'q': null, 'u': null}, 4, 2, true), '適量');
      expect(amountText({'q': 200, 'u': 'g'}, 4, 2, false), '۱۰۰ گرم');
      expect(amountText({'q': null, 'u': null}, 4, 2, false), 'به اندازه‌ی لازم');
      expect(minutesText(90, true), '1時間30分');
      expect(minutesText(45, false), '۴۵ دقیقه');
      expect(minutesText(2880, true), '約2日');
    });

    test('«جدید / 新» for $kCookingNewDays days after it was added', () {
      final out = cookingEntries({
        'entries': [
          {'id': 'a', 'added': '2026-12-29'},
          {'id': 'b', 'added': '2026-01-01'},
        ],
      }, now: DateTime(2027, 1, 5));
      expect([for (final e in out) e['_new'] == true], [true, false]);
    });
  });

  group('screens', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      CookingFavs.resetForTests();
    });
    tearDown(() {
      ThemeController.I.debugReset();
      AppSideController.I.debugSet(AppSide.fa);
    });

    Finder list() => find.descendant(of: find.byKey(const Key('cooking-list')), matching: find.byType(Scrollable)).first;
    Finder detail() => find.descendant(of: find.byKey(const Key('recipe-detail')), matching: find.byType(Scrollable)).first;
    Future<void> settle(WidgetTester t, [int n = 8]) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    // OffMain.run filters on a real isolate / microtask: let it finish outside the fake clock
    Future<void> realWait(WidgetTester t) async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> tapChip(WidgetTester t, String key) async {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.pump();
      await t.tap(find.byKey(Key(key)));
      await realWait(t);
    }

    // find it with the search field (romaji / Finglish), then open it
    Future<void> openEntry(WidgetTester t, String id, String query) async {
      await t.enterText(find.byType(TextField), query);
      await t.pump(const Duration(milliseconds: 300));
      await realWait(t);
      await t.scrollUntilVisible(find.byKey(Key('recipe-$id')), 200, scrollable: list());
      await t.tap(find.byKey(Key('recipe-$id')));
      await settle(t, 10);
    }

    Future<void> pump(WidgetTester t, Widget child, {Size size = const Size(393, 851), bool rtl = true}) async {
      t.view.physicalSize = size * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        key: UniqueKey(), // a fresh navigator: no recipe page left on top from the previous pump
        theme: CNTheme.dark(),
        debugShowCheckedModeBanner: false,
        home: Directionality(textDirection: rtl ? TextDirection.rtl : TextDirection.ltr, child: Scaffold(body: child)),
      ));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
    }

    testWidgets('Persian side: list, search, category, diet filter, detail with photo credit, scaler and sources', (t) async {
      await pump(t, CookingList(pack: fa, ja: false, now: DateTime(2026, 12, 29)));
      expect(find.text('شیرینی‌ها و غذاهای ژاپنی'), findsOneWidget);
      expect(find.byKey(const Key('recipe-jp.nigiri_sushi')), findsOneWidget);
      // category
      await tapChip(t, 'cooking-cat-sweet');
      expect(find.byKey(const Key('recipe-jp.nigiri_sushi')), findsNothing);
      await tapChip(t, 'cooking-cat-all');
      // diet filter: no alcohol hides tempura (mirin in the sauce)
      await tapChip(t, 'cooking-noalc');
      await t.enterText(find.byType(TextField), 'tempura');
      await t.pump(const Duration(milliseconds: 300));
      await realWait(t);
      expect(find.byKey(const Key('recipe-jp.tempura')), findsNothing);
      expect(find.byKey(const Key('recipe-jp.nigiri_sushi')), findsNothing);
      await tapChip(t, 'cooking-noalc');
      expect(find.byKey(const Key('recipe-jp.tempura')), findsOneWidget);
      // detail
      await openEntry(t, 'jp.tempura', 'tempura');
      expect(find.byKey(const Key('recipe-detail')), findsOneWidget);
      expect(find.byKey(const Key('photo-attribution')), findsOneWidget);
      expect(find.textContaining('CC'), findsWidgets);
      // scaler: 4 → 5 people, 8 prawns → 10
      final prawns = find.byKey(Key('amount-${'میگوی درشت'.hashCode}'));
      await t.scrollUntilVisible(prawns, 100, scrollable: detail());
      expect(t.widget<Text>(prawns).data, '۸ عدد');
      await t.ensureVisible(find.byKey(const Key('serves-plus')));
      await t.pump();
      await t.tap(find.byKey(const Key('serves-plus')));
      await t.pump();
      expect(t.widget<Text>(prawns).data, '۱۰ عدد');
      await t.scrollUntilVisible(find.textContaining('Wikipedia (en): Tempura'), 400, scrollable: detail());
      expect(find.textContaining('Wikipedia (ja)'), findsOneWidget);
    });

    testWidgets('Japanese side: furigana, step mode with a running timer, favourites', (t) async {
      AppSideController.I.debugSet(AppSide.ja);
      await pump(t, CookingList(pack: ja, ja: true, now: DateTime(2026, 12, 29)), rtl: false);
      expect(find.byType(RubyLabel), findsWidgets);
      await openEntry(t, 'ir.chelow', 'chelow');
      expect(find.byKey(const Key('photo-attribution')), findsOneWidget);
      // favourite
      await t.tap(find.byKey(const Key('recipe-fav')));
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(CookingFavs.of(true).value, contains('ir.chelow'));
      expect((await SharedPreferences.getInstance()).getStringList('cooking_favs_ja'), ['ir.chelow']);
      // step mode: step 2 has a 120-minute soak
      await t.scrollUntilVisible(find.byKey(const Key('step-mode')), 300, scrollable: detail());
      await t.tap(find.byKey(const Key('step-mode')));
      await settle(t);
      expect(find.text('手順 1 / 8'), findsOneWidget);
      expect(find.byKey(const Key('step-timer')), findsNothing);
      await t.tap(find.byKey(const Key('step-next')));
      await t.pump();
      expect(find.text('手順 2 / 8'), findsOneWidget);
      expect(find.text('120:00'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('timer-toggle')));
      await t.pump(const Duration(seconds: 3));
      await t.pump(const Duration(milliseconds: 10));
      expect(find.text('119:57'), findsOneWidget);
      await t.tap(find.byKey(const Key('timer-toggle'))); // pause
      await t.pump(const Duration(seconds: 2));
      expect(find.text('119:57'), findsOneWidget);
      await t.tap(find.byKey(const Key('step-prev')));
      await t.pump();
      expect(find.text('手順 1 / 8'), findsOneWidget);
    });

    testWidgets('favourites filter shows only the marked recipes', (t) async {
      SharedPreferences.setMockInitialValues({'cooking_favs_fa': ['jp.dorayaki']});
      CookingFavs.resetForTests();
      await pump(t, CookingList(pack: fa, ja: false));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
      await tapChip(t, 'cooking-fav-only');
      expect(find.byKey(const Key('recipe-jp.dorayaki')), findsOneWidget);
      expect(find.byKey(const Key('recipe-jp.nigiri_sushi')), findsNothing);
    });

    final palettes = [cnThemes.first, cnThemes.last];
    for (final p in palettes) {
      for (final dark in [true, false]) {
        for (final (form, size) in [('phone', const Size(393, 851)), ('desktop', const Size(1440, 900))]) {
          testWidgets('renders ${p.id} ${dark ? 'dark' : 'light'} $form, both sides, list + detail + step mode, no overflow', (t) async {
            ThemeController.I.debugReset(palette: p, dark: dark);
            await pump(t, CookingList(pack: fa, ja: false), size: size);
            expect(t.takeException(), isNull);
            await openEntry(t, 'jp.dorayaki', 'dorayaki');
            expect(t.takeException(), isNull);
            AppSideController.I.debugSet(AppSide.ja);
            await pump(t, CookingList(pack: ja, ja: true), size: size, rtl: false);
            expect(t.takeException(), isNull);
            await openEntry(t, 'ir.ghormeh_sabzi', 'ghormeh');
            expect(t.takeException(), isNull);
            await t.scrollUntilVisible(find.byKey(const Key('step-mode')), 300, scrollable: detail());
            await t.tap(find.byKey(const Key('step-mode')));
            await settle(t);
            expect(t.takeException(), isNull);
          });
        }
      }
    }
  });
}
