// «کنایه» and «ضرب‌المثل» packs (assets/content/{kinaye,proverb}_{ja,fa}.json, tools/slang/build_sections.py) and
// the section screens (/kinaye, /proverbs — the slang screen with another pack), both sides:
//  • every bundled pack is valid: literal + real meaning + example + source on every entry; Japanese headwords have a
//    kana reading and Hepburn romaji; a Japanese equivalent always carries its JMdict reading; «none» is explicit;
//  • the manifest lists all six packs with the bundled SHA-256 / size (what upload_packs.sh publishes);
//  • age rule: adult (sexual) idioms only with the neutral adult voice;
//  • screens: every theme × light/dark renders with readable headwords; each section's full list scrolls end to end
//    through a lazy list; the detail shows the literal meaning, the real meaning and the equivalent (or «none»);
//    the Japanese side shows the Persian packs with a Japanese UI and no direction switch.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/slang/slang_model.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart' show findLabel;
import 'slang_pack_test.dart' show DiskBundle;

const _newPacks = ['kinaye-ja', 'kinaye-fa', 'proverb-ja', 'proverb-fa'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final raw = {for (final n in SlangStore.packs) n: File(SlangStore.assetOf(n)).readAsStringSync()};
  late Map<String, SlangPack> packs;

  setUpAll(() {
    packs = {for (final n in SlangStore.packs) n: SlangPack.parse(raw[n]!)};
  });

  group('section packs', () {
    test('all four are valid, sizeable and carry their section', () {
      for (final n in _newPacks) {
        expect(validatePack(jsonDecode(raw[n]!) as Map<String, dynamic>), isEmpty, reason: n);
        final p = packs[n]!;
        expect(p.section, n.split('-').first);
        expect(p.entries.length, greaterThanOrEqualTo(100), reason: n);
        for (final e in p.entries) {
          expect(e.section, p.section);
          // proverbs-5: Persian rows may have no Japanese meaning (meaning_src none: AI explanation offered)
          if (e.meaningSrc != 'none') expect(e.meaning.trim(), isNotEmpty, reason: '${e.word}: meaning');
          if (e.meaningSrc == 'none') {
            expect(p.lang, 'fa', reason: e.word);
            expect(e.meaning, isEmpty, reason: e.word);
            expect(e.hasExample, isFalse, reason: e.word);
            expect(e.literal, isEmpty, reason: e.word);
          } else if (e.meaningSrc == 'editor') {
            expect(e.literal.trim(), isNotEmpty, reason: '${e.word}: literal');
            expect(e.exWord.trim(), isNotEmpty, reason: '${e.word}: example');
            expect(e.exGloss.trim(), isNotEmpty, reason: '${e.word}: example translation');
          } else {
            // slang-3: meaning written by hand from the source definition; no invented example / literal
            expect(e.meaningSrc, p.lang == 'ja' ? 'jmdict-gloss' : 'source-def', reason: e.word);
            if (e.hasExample) expect(e.exSrc, startsWith('tatoeba:'), reason: e.word);
          }
          expect(e.sources, isNotEmpty, reason: e.word);
        }
      }
    });

    test('Japanese idioms/proverbs: JMdict source, kana reading, Hepburn romaji, Persian explanation', () {
      final kana = RegExp(r'^[\u3040-\u30ff\u30fc・ー、]+$');
      for (final n in ['kinaye-ja', 'proverb-ja']) {
        for (final e in packs[n]!.entries) {
          expect(kana.hasMatch(e.reading), isTrue, reason: '${e.word}: ${e.reading}');
          expect(e.romaji, matches(RegExp(r"^[a-zāīūēō' ]+$")), reason: e.word);
          expect(e.sources.first.name, contains('JMdict'));
          expect(RegExp(r'[\u0600-\u06ff]').hasMatch(e.meaning), isTrue, reason: e.word);
          if (e.literal.isNotEmpty) expect(RegExp(r'[\u0600-\u06ff]').hasMatch(e.literal), isTrue, reason: e.word);
          expect(e.readingCheck, isNotEmpty);
        }
      }
      final fukusui = packs['proverb-ja']!.entries.firstWhere((e) => e.word == '覆水盆に返らず');
      expect(fukusui.reading, 'ふくすいぼんにかえらず');
      expect(fukusui.equiv?.text, 'آب ریخته رو نمیشه جمع کرد');
      expect(packs['kinaye-ja']!.entries.any((e) => e.word == '猫の手も借りたい'), isTrue);
      expect(packs['kinaye-ja']!.entries.any((e) => e.word == '顔が広い'), isTrue);
      expect(packs['kinaye-ja']!.entries.any((e) => e.word == '腹が立つ'), isTrue);
    });

    test('Persian idioms/proverbs: Finglish, Japanese explanation, wikiquote/wiktionary source, verified Japanese equivalent', () {
      for (final n in ['kinaye-fa', 'proverb-fa']) {
        for (final e in packs[n]!.entries) {
          if (e.meaningSrc == 'editor' || e.finglish.isNotEmpty) expect(e.finglish, matches(RegExp(r"^[a-z' \-]+$")), reason: e.word);
          if (e.meaningSrc != 'none') expect(RegExp(r'[\u3040-\u30ff\u4e00-\u9fff]').hasMatch(e.meaning), isTrue, reason: e.word);
          expect(e.sources.first.url, anyOf(startsWith('https://fa.wikiquote.org/'), startsWith('https://en.wiktionary.org/'), startsWith('https://fa.wiktionary.org/'),
              startsWith('https://fa.wikisource.org/'), startsWith('https://ablibrary.net/')));
          if (e.faMeaning.isNotEmpty) expect(e.faMeaningSrc?.ref, isNotEmpty, reason: '${e.word}: Persian meaning needs its citation');
          final q = e.equiv;
          if (q != null && !q.none) {
            expect(q.reading, isNotEmpty, reason: '${e.word}: equivalent ${q.text} needs its JMdict reading');
            expect(q.src, startsWith('JMdict'));
          }
          for (final (_, r) in [...rubyPieces(e.literalRuby), ...rubyPieces(e.meaningRuby)]) {
            if (r != null) expect(RegExp(r'^[\u3040-\u309f]+$').hasMatch(r), isTrue, reason: e.word);
          }
        }
      }
      final ab = packs['kinaye-fa']!.entries.firstWhere((e) => e.word == 'آب از سرش گذشته');
      expect(ab.literal, isNotEmpty);
      final dast = packs['kinaye-fa']!.entries.firstWhere((e) => e.word == 'دستش کجه');
      expect(dast.meaning, contains('手くせ'));
      final ab2 = packs['proverb-fa']!.entries.firstWhere((e) => e.word.startsWith('آب ریخته'));
      expect(ab2.equiv?.text, '覆水盆に返らず');
      expect(ab2.equiv?.reading, 'ふくすいぼんにかえらず');
    });

    test('悪銭身に付かず ⇄ «باد آورده را باد می‌برد» (both directions)', () {
      final ja = packs['proverb-ja']!.entries.firstWhere((e) => e.word == '悪銭身に付かず');
      expect(ja.equiv?.none ?? true, isFalse);
      expect(ja.equiv?.text, 'باد آورده را باد می‌برد');
      final fa = packs['proverb-fa']!.entries.firstWhere((e) => e.word == 'باد آورده را باد می‌برد');
      expect(fa.equiv?.text, '悪銭身に付かず');
    });

    test('proverbs say «none» explicitly when there is no real equivalent', () {
      for (final n in ['proverb-ja']) {
        final p = packs[n]!;
        expect(p.entries.where((e) => e.equiv?.none ?? false).length, greaterThan(20));
        expect(p.entries.where((e) => e.equiv != null && !e.equiv!.none).length, greaterThan(20));
      }
      expect(packs['proverb-fa']!.entries.where((e) => e.equiv != null && !e.equiv!.none).length, greaterThan(30));
    });

    test('age rule for adult idioms and validator rejects a missing literal / unread Japanese equivalent', () {
      for (final n in _newPacks) {
        for (final e in packs[n]!.entries) {
          final v = slangVoice(e);
          expect(v.emotion, isNot('sultry'));
          if (e.isAdult) expect((v.slot, v.emotion), ('m_adult', 'neutral'), reason: e.word);
        }
      }
      final bad = jsonDecode(raw['kinaye-fa']!) as Map<String, dynamic>;
      final first = (bad['entries'] as List)[0] as Map;
      first['literal'] = '';
      first['equiv'] = {'text': '猫'};
      final problems = validatePack(bad);
      expect(problems.any((p) => p.contains('literal')), isTrue);
      expect(problems.any((p) => p.contains('without a reading')), isTrue);
    });

    test('manifest lists all six packs with the bundled SHA-256 and size', () {
      final man = jsonDecode(File('../data/slang/packs_manifest.json').readAsStringSync()) as Map<String, dynamic>;
      for (final n in SlangStore.packs) {
        final bytes = File(SlangStore.assetOf(n)).readAsBytesSync();
        final m = man[n] as Map<String, dynamic>;
        expect(m['sha256'], sha256.convert(bytes).toString(), reason: n);
        expect(m['bytes'], bytes.length, reason: n);
        expect(m['entries'], packs[n]!.entries.length, reason: n);
        expect(m['version'], packs[n]!.version, reason: n);
      }
    });

    test('search finds an idiom by its literal meaning and a proverb by its equivalent', () {
      final k = packs['kinaye-ja']!;
      expect(SlangSearch.filter(k.entries, query: 'nekonote').first.word, '猫の手も借りたい');
      expect(SlangSearch.filter(k.entries, query: 'پیشانی گربه').map((e) => e.word), contains('猫の額'));
      final p = packs['proverb-fa']!;
      expect(SlangSearch.filter(p.entries, query: '覆水盆').map((e) => e.word), contains(startsWith('آب ریخته')));
    });
  });

  group('screens', () {
    late SlangStore store;
    late Directory tmp;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      tmp = Directory.systemTemp.createTempSync('cn-slang2-ui-');
      store = SlangStore(bundle: DiskBundle(), supportDir: () async => tmp, baseUrl: () => '', fetch: (u) async => throw StateError('offline'));
      for (final n in SlangStore.packs) {
        await store.load(n);
      }
      await store.favorites();
    });

    tearDownAll(() {
      tmp.deleteSync(recursive: true);
      ThemeController.I.debugReset();
      AppSideController.I.debugSet(AppSide.fa);
    });

    Future<void> pump(WidgetTester tester, String section, AppSide side, {Size size = const Size(1080, 2200)}) async {
      AppSideController.I.debugSet(side);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: CNTheme.dark(),
        home: Directionality(textDirection: side.textDirection, child: SlangScreen(store: store, section: section)),
      ));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Color? textColor(WidgetTester tester, Finder f) =>
        tester.widget<RichText>(find.descendant(of: f, matching: find.byType(RichText)).first).text.style?.color;

    testWidgets('every theme × light/dark × both sides × both sections: renders, headwords readable (AA)', (tester) async {
      var variants = 0;
      for (final pal in cnThemes) {
        for (final dark in [true, false]) {
          ThemeController.I.debugReset(palette: pal, dark: dark);
          for (final section in ['kinaye', 'proverb']) {
            for (final side in AppSide.values) {
              await pump(tester, section, side);
              expect(tester.takeException(), isNull, reason: '${pal.id} $dark $section $side');
              final t = ThemeController.I.tokens;
              final word = textColor(tester, find.byKey(const Key('slang-word')).first)!;
              expect(word, CN.text);
              expect(ThemeTokens.contrast(word, t.surface), greaterThanOrEqualTo(4.5), reason: '${pal.id} $dark $section');
              expect(find.byKey(const Key('slang-direction')), findsNothing, reason: 'no in-screen direction switch');
            }
          }
          variants++;
        }
      }
      expect(variants, cnThemes.length * 2);
      ThemeController.I.debugReset();
    });

    for (final (section, side) in [('kinaye', AppSide.fa), ('proverb', AppSide.fa), ('kinaye', AppSide.ja), ('proverb', AppSide.ja)]) {
      testWidgets('$section ($side): full list scrolls end to end, lazily, without exceptions', (tester) async {
        await pump(tester, section, side);
        final pack = store.pack(SlangScreen.packFor(side, section))!;
        expect(find.byKey(const Key('slang-word')).evaluate().length, lessThan(40));
        final list = find.byKey(const Key('slang-list'));
        final last = pack.entries.last.word;
        var guard = 0;
        final sw = Stopwatch()..start();
        while (find.text(last).evaluate().isEmpty && guard++ < 400) {
          await tester.drag(list, const Offset(0, -1600));
          await tester.pump(const Duration(milliseconds: 16));
        }
        sw.stop();
        expect(find.text(last), findsWidgets);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('slang-word')).evaluate().length, lessThan(40), reason: 'still lazy at the end');
      });
    }

    testWidgets('Persian side: proverb detail shows literal, real meaning and the Persian equivalent', (tester) async {
      await pump(tester, 'proverb', AppSide.fa);
      await tester.enterText(find.byKey(const Key('slang-search')), 'fukusui');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('覆水盆に返らず').first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('slang-detail')), findsOneWidget);
      expect(find.byKey(const Key('slang-literal')), findsOneWidget);
      expect(find.text('معنی واقعی'), findsOneWidget);
      expect(find.byKey(const Key('slang-equiv')), findsOneWidget);
      expect(find.text('آب ریخته رو نمیشه جمع کرد'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Japanese side: category chips (list and detail) are Japanese only', (tester) async {
      final persian = RegExp(r'[\u0600-\u06FF]');
      for (final section in ['slang', 'kinaye', 'proverb']) {
        await pump(tester, section, AppSide.ja);
        final pack = store.pack(SlangScreen.packFor(AppSide.ja, section))!;
        for (final c in pack.categories) {
          final chip = find.byKey(Key('slang-cat-${c.id}'));
          if (chip.evaluate().isEmpty) continue;
          final texts = find.descendant(of: chip, matching: find.byType(Text)).evaluate().map((e) => (e.widget as Text).data ?? '').join(' ');
          expect(persian.hasMatch(texts), isFalse, reason: '$section ${c.id}: $texts');
        }
        final e = pack.entries.first;
        await tester.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: Scaffold(body: SlangDetail(entry: e, pack: pack))));
        await tester.pump(const Duration(milliseconds: 600));
        final tag = find.descendant(of: find.byKey(const Key('slang-detail-cat')), matching: find.byType(Text));
        final t = (tester.widget<Text>(tag.first)).data ?? '';
        expect(t, pack.category(e.cat)!.ja);
        expect(persian.hasMatch(t), isFalse, reason: '$section detail chip: $t');
      }
    });

    testWidgets('Japanese side: Persian idioms with a Japanese UI; «none» shown plainly', (tester) async {
      await pump(tester, 'proverb', AppSide.ja);
      expect(findLabel('ペルシア語（ご）のことわざ'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('slang-search')), 'abe rikhte');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('slang-word')).first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('slang-equiv')), findsOneWidget);
      expect(find.text('覆水盆に返らず'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // a Japanese proverb whose pack says there is no Persian equivalent
      AppSideController.I.debugSet(AppSide.fa);
      final none = store.pack('proverb-ja')!.entries.firstWhere((e) => e.equiv?.none ?? false);
      await tester.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: Scaffold(body: SlangDetail(entry: none, pack: store.pack('proverb-ja')!))));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const Key('slang-equiv-none')), findsOneWidget);
    });
  });
}
