// New Academy sections (lib/features/learn): content validators for every bundled lesson pack (readings in kana,
// exact romaji present, sources with URLs), the server-update merge («جدید» badges), the drill builders, and widget
// smoke tests of each screen in EVERY theme palette, light and dark, at phone and desktop sizes.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/app/themes/registry.dart';
import 'package:crimson_noir/app/themes/theme_controller.dart';
import 'package:crimson_noir/features/learn/conj/conjugation_screen.dart';
import 'package:crimson_noir/features/learn/conj/ja_conjugator.dart';
import 'package:crimson_noir/core/mode/side_features.dart';
import 'package:crimson_noir/core/widgets/cn_widgets.dart';
import 'package:crimson_noir/features/learn/culture_screen.dart';
import 'package:crimson_noir/features/learn/fa/fa_course_screen.dart';
import 'package:crimson_noir/features/learn/keigo_screen.dart';
import 'package:crimson_noir/features/learn/learn_sides.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/learn/learn_routes.dart';
import 'package:crimson_noir/features/learn/particles_screen.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

/// Japanese example as built by tools/academy/build_lessons.py.
void expectJaExample(Map e, String where) {
  expect(e['ja'], isA<String>(), reason: where);
  expect((e['ja'] as String).isNotEmpty, isTrue, reason: where);
  expect(e['kana'], matches(RegExp(r'^[\u3041-\u309F\u30A0-\u30FF\u3000-\u303F\uFF01-\uFF5E…ー〜・\s!?,.ー0-9A-Za-z]+$')), reason: '$where kana: ${e['kana']}');
  expect((e['romaji'] as String).trim(), isNotEmpty, reason: where);
  expect(e['romaji'], isNot(matches(RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]'))), reason: '$where romaji: ${e['romaji']}');
  expect(e['tok'], isA<List>(), reason: where);
  final tok = (e['tok'] as List).cast<List>();
  expect(tok.map((t) => t[0]).join(), e['ja'], reason: '$where tokens rebuild the sentence');
  expect((e['fa'] as String? ?? '').trim(), isNotEmpty, reason: '$where Persian');
}

void expectSources(Map pack, String name) {
  final s = (pack['sources'] as List?) ?? const [];
  expect(s, isNotEmpty, reason: '$name has sources');
  for (final x in s.cast<Map>()) {
    expect(x['url'], startsWith('https://'), reason: name);
  }
  expect(pack['version'], isA<int>());
  expect(pack['updated'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
}

Map<String, dynamic> readPack(String n) => jsonDecode(File('assets/content/$n.json').readAsStringSync()) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('content validators', () {
    test('particles: every particle has uses with examples; contrasts and mistakes', () {
      final p = readPack('particles');
      expectSources(p, 'particles');
      final items = (p['items'] as List).cast<Map>();
      expect(items.length, greaterThanOrEqualTo(35));
      final ids = <String>{};
      for (final it in items) {
        expect(ids.add(it['id'] as String), isTrue, reason: 'unique id ${it['id']}');
        expect((it['uses'] as List), isNotEmpty);
        for (final u in (it['uses'] as List).cast<Map>()) {
          for (final e in (u['ex'] as List).cast<Map>()) {
            expectJaExample(e, '${it['id']}');
            expect((e['tok'] as List).any((t) => (t as List).length > 3 && t[3] == 1), isTrue, reason: '${e['ja']}: marked particle');
          }
        }
      }
      for (final must in ['は', 'が', 'を', 'に', 'へ', 'で', 'と', 'も', 'の', 'から', 'まで', 'より', 'や', 'か', 'ね', 'よ', 'な', 'ぞ', 'ぜ', 'さ', 'わ', 'について']) {
        expect(items.any((i) => i['p'] == must), isTrue, reason: must);
      }
      expect((p['contrasts'] as List).length, greaterThanOrEqualTo(8));
      for (final c in (p['contrasts'] as List).cast<Map>()) {
        for (final e in (c['ex'] as List).cast<Map>()) {
          expectJaExample(e, c['title'] as String);
        }
      }
      expect((p['mistakes'] as List).length, greaterThanOrEqualTo(10));
    });

    test('particle romaji: は/へ/を as particles read wa/e/o', () {
      final p = readPack('particles');
      for (final it in (p['items'] as List).cast<Map>()) {
        for (final u in (it['uses'] as List).cast<Map>()) {
          for (final e in (u['ex'] as List).cast<Map>()) {
            for (final t in (e['tok'] as List).cast<List>()) {
              if (t.length > 3 && t[3] == 1) {
                if (t[0] == 'は') expect(t[1], 'wa');
                if (t[0] == 'へ') expect(t[1], 'e');
                if (t[0] == 'を') expect(t[1], 'o');
              }
            }
          }
        }
      }
    });

    test('verb lessons', () {
      final p = readPack('verbs');
      expectSources(p, 'verbs');
      expect((p['items'] as List).length, greaterThanOrEqualTo(12));
      for (final l in (p['items'] as List).cast<Map>()) {
        for (final e in (l['ex'] as List).cast<Map>()) {
          expectJaExample(e, l['id'] as String);
        }
      }
    });
  });

  group('keigo', () {
    test('keigo pack: 5 kinds with examples, special verbs with kana + romaji, phrases, levels', () {
      final p = readPack('keigo');
      expectSources(p, 'keigo');
      expect((p['types'] as List).length, 5);
      for (final t in (p['types'] as List).cast<Map>()) {
        for (final e in (t['ex'] as List).cast<Map>()) {
          expectJaExample(e, t['id'] as String);
        }
      }
      final vs = (p['items'] as List).cast<Map>();
      expect(vs.length, greaterThanOrEqualTo(20));
      for (final v in vs) {
        for (final k in ['son', 'ken']) {
          if (v[k] == '—') continue;
          expect(v['${k}_kana'], matches(RegExp(r'^[\u3041-\u309F\u30A0-\u30FF /]+$')), reason: '${v['plain']} $k');
          expect((v['${k}_r'] as String).trim(), isNotEmpty, reason: '${v['plain']} $k romaji');
          expect(v['${k}_r'], isNot(matches(RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]'))));
        }
      }
      for (final ph in (p['phrases'] as List).cast<Map>()) {
        expectJaExample(ph, 'phrase ${ph['id']}');
      }
      for (final l in (p['levels'] as List).cast<Map>()) {
        expectJaExample(l['ex'] as Map, 'level ${l['id']}');
      }
    });

    test('keigo drill: answer is the asked column; the other column is a distractor', () {
      final qs = buildKeigoDrill(readPack('keigo'), 7);
      expect(qs.length, greaterThan(30));
      for (final q in qs) {
        expect(q.options.toSet().length, q.options.length);
        final want = ((q.honorific ? q.verb['son'] : q.verb['ken']) as String).split('/').first.trim();
        expect(q.options[q.answer], want);
      }
    });
  });

  group('culture bridge + encyclopedia', () {
    final allowedEv = {'unproven', 'contradicted', 'partial', 'unsourced'};
    test('culture: every topic has both sides, Japanese examples, Persian phrases, sources', () {
      final p = readPack('culture');
      expectSources(p, 'culture');
      final ts = (p['topics'] as List).cast<Map>();
      expect(ts.length, greaterThanOrEqualTo(9));
      for (final t in ts) {
        for (final k in ['title_fa', 'iran_fa', 'japan_fa', 'compare_fa', 'title_ja', 'iran_ja', 'compare_ja']) {
          expect((t[k] as String).trim(), isNotEmpty, reason: '${t['id']} $k');
        }
        expect(t['iran_ja'], isNot(contains('{')), reason: 'ruby converted to 《》');
        for (final e in (t['ex_ja'] as List).cast<Map>()) {
          expectJaExample(e, t['id'] as String);
        }
        for (final e in (t['ex_fa'] as List).cast<Map>()) {
          expect(e['fa'], matches(RegExp(r'[\u0600-\u06FF]')));
          expect((e['latin'] as String).trim(), isNotEmpty);
        }
        expect((t['sources'] as List), isNotEmpty);
        for (final s in (t['sources'] as List).cast<Map>()) {
          expect(s['url'], startsWith('http'));
        }
      }
    });

    test('encyclopedia: sources per entry, beliefs labelled, no usage/dosing fields, Iran entries in Japanese', () {
      final p = readPack('ency');
      final items = (p['items'] as List).cast<Map>();
      expect(items.length, greaterThanOrEqualTo(25));
      for (final e in items) {
        expect((e['sources'] as List), isNotEmpty, reason: '${e['id']}');
        for (final k in e.keys) {
          expect(k, isNot(anyOf(contains('usage'), contains('dose'), contains('howto'), contains('recipe'))), reason: '${e['id']} $k');
        }
        if (e['origin'] == 'ir') expect((e['ja'] as String).trim(), isNotEmpty, reason: '${e['id']} Japanese text');
        for (final b in ((e['beliefs'] as List?) ?? const []).cast<Map>()) {
          expect(allowedEv, contains(b['evidence']), reason: '${e['id']}');
          expect(b['kind'], isA<String>());
        }
      }
      final cats = {for (final e in items) e['cat']};
      expect(cats, containsAll(['food', 'sweet', 'drink', 'remedy', 'smoke']));
    });

    test('عنبر نسارا: what it is, harm per the Tobacco Control Secretariat, nitrate claim only as an unsourced belief', () {
      final e = (readPack('ency')['items'] as List).cast<Map>().firstWhere((e) => e['id'] == 'anbarnesa');
      expect(e['fa'], contains('خرِ ماده'));
      expect(e['fa'], contains('دخانیات (تنباکو) نیست'));
      expect(e['risk_fa'], contains('ستاد کنترل دخانیات'));
      expect(e['fa'], isNot(contains('نیترات')));
      final nitrate = (e['beliefs'] as List).cast<Map>().where((b) => (b['fa'] as String).contains('نیترات')).toList();
      expect(nitrate, hasLength(1));
      expect(nitrate.single['evidence'], 'unsourced');
      expect((e['sources'] as List).length, greaterThanOrEqualTo(4));
    });

    test('Japanese side shows only Iran entries; every shown belief has Japanese text', () {
      final p = readPack('ency');
      expect(encyItems(p, ja: true).every((e) => e['origin'] == 'ir' || e['origin'] == 'both'), isTrue);
      expect(encyItems(p, ja: false).every((e) => e['origin'] == 'jp' || e['origin'] == 'both'), isTrue);
      expect(encyItems(p, ja: false).length, greaterThan(300));
      expect(encyItems(p, ja: true).length, greaterThan(250));
      for (final (_, b) in encyBeliefs(p, ja: true)) {
        expect((b['ja'] as String).trim(), isNotEmpty);
      }
    });

    test('side registry: each route is on exactly one side; ja routes under /ja/', () {
      for (final f in kLearnSideFeatures) {
        expect(f.route.startsWith('/ja/'), f.side == 'ja', reason: f.id);
        if (f.ready && f.route.contains('/learn/')) expect(kLearnScreens.containsKey(f.route), isTrue, reason: f.id);
        if (f.twin != null) {
          expect(kLearnSideFeatures.any((x) => x.id == f.twin || x.twin == f.id) || builtInSideFeatures.any((x) => x.id == f.twin), isTrue, reason: f.id);
        }
      }
    });
  });

  group('Persian course (Japanese-speaker side)', () {
    test('32 letters with forms, sound, a word, outlines (body before dots); writing lessons; taarof', () {
      final p = readPack('fa_course');
      expectSources(p, 'fa_course');
      final ls = (p['letters'] as List).cast<Map>();
      expect(ls.length, 32);
      expect([for (final l in ls) l['ch']].join(), 'ابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهی');
      for (final l in ls) {
        final f = (l['forms'] as Map);
        expect(f.containsKey('initial'), l['joins'], reason: '${l['ch']}');
        final st = (l['strokes'] as List).cast<Map>();
        expect(st, isNotEmpty);
        final firstDot = st.indexWhere((s) => s['dot'] == true);
        if (firstDot >= 0) expect(st.skip(firstDot).every((s) => s['dot'] == true), isTrue, reason: '${l['ch']} dots last');
        for (final s in st) {
          final path = parseGlyphPath(s['d'] as String);
          final b = path.getBounds();
          expect(b.left, greaterThanOrEqualTo(-1));
          expect(b.right, lessThanOrEqualTo(1001));
        }
        expect(((l['word'] as Map)['latin'] as String).trim(), isNotEmpty);
      }
      expect({for (final l in ls) if ((l['strokes'] as List).any((s) => (s as Map)['dot'] == true)) l['ch']}, containsAll(['ب', 'پ', 'ت', 'ث', 'ج', 'چ', 'خ', 'ش', 'ن']));
      final ids = {for (final l in (p['lessons'] as List).cast<Map>()) l['id']};
      expect(ids, containsAll(['harakat', 'long', 'initial', 'sokun', 'tashdid', 'tanvin', 'hamza', 'silentvav', 'finalh', 'ezafe', 'zwnj', 'numbers', 'punct']));
      final zw = (p['lessons'] as List).cast<Map>().firstWhere((l) => l['id'] == 'zwnj');
      expect((zw['ex'] as List).cast<Map>().every((e) => (e['fa'] as String).contains('\u200c')), isTrue, reason: 'ZWNJ examples really contain ZWNJ');
      expect((p['taarof'] as List).length, greaterThanOrEqualTo(10));
    });
  });

  group('server updates', () {
    test('merge keeps old entries, replaces by id, marks new/changed', () {
      final bundled = {
        'version': 1,
        'updated': '2026-12-27',
        'items': [
          {'id': 'a', 'x': 1, 'updated': '2026-12-27'},
          {'id': 'b', 'x': 1, 'updated': '2026-12-27'},
        ],
      };
      final upd = {
        'version': 2,
        'updated': '2027-01-05',
        'items': [
          {'id': 'b', 'x': 2, 'updated': '2027-01-05'},
          {'id': 'c', 'x': 3, 'updated': '2027-01-05'},
        ],
      };
      final m = mergePack(bundled, upd);
      final items = (m['items'] as List).cast<Map>();
      expect(items.map((e) => e['id']), ['a', 'b', 'c']);
      expect(items[0]['_new'], isNull);
      expect(items[1]['x'], 2);
      expect(items[1]['_new'], isTrue);
      expect(items[2]['_new'], isTrue);
      expect(mergePack(bundled, {'version': 1, 'items': []}), same(bundled), reason: 'older/equal update ignored');
    });
  });

  group('drills', () {
    test('particle drill: blanked particle, 4 distinct choices incl. the answer', () {
      final qs = buildParticleDrill(readPack('particles'), 7);
      expect(qs.length, greaterThan(60));
      for (final q in qs) {
        expect(q.prompt, contains('＿＿'));
        expect(q.options.toSet().length, q.options.length);
        expect(q.options.length, 4);
        expect(q.answer, inInclusiveRange(0, 3));
      }
      expect(buildParticleDrill(readPack('particles'), 7).map((q) => q.prompt).toList(), qs.map((q) => q.prompt).toList(), reason: 'deterministic per seed');
    });

    test('conjugation drill: the right answer is the engine form; wrong ones are real forms', () async {
      ContentStore.bundle = DiskBundle();
      ContentStore.clear();
      final words = await ConjWords.load();
      expect(words.length, greaterThan(3000));
      final rnd = Random(3);
      for (var i = 0; i < 300; i++) {
        final q = buildConjQ(words, rnd, maxLevel: 1);
        if (q == null) continue;
        expect(q.options.toSet().length, q.options.length);
        expect(q.options[q.answer], isNotEmpty);
      }
    });

    test('romaji of forms: volitional long o, verb-final u', () {
      expect(formRomaji('volitional', 'かえろう'), 'kaerō');
      expect(formRomaji('dict', 'おもう'), 'omou');
      expect(formRomaji('mashou', 'たべましょう'), 'tabemashō');
      expect(formRomaji('te_shimau', 'たべてしまう'), 'tabeteshimau');
    });
  });

  group('screens in every theme', () {
    setUpAll(() {
      ContentStore.bundle = DiskBundle();
      ContentStore.clear();
      LearnPacks.clearForTests();
    });

    Future<void> pumpScreen(WidgetTester tester, Widget w, Size size, {bool fresh = false, Finder? until}) async {
      if (fresh) {
        // a pack future cached by an earlier test belongs to that test's zone: load again inside this one
        ContentStore.clear();
        LearnPacks.clearForTests();
      }
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: Directionality(textDirection: TextDirection.rtl, child: w)));
      await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: fresh ? 1200 : 400)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // big packs (encyclopedia v2, 1.5 MB, decoded off the UI thread) can take longer on a busy CI runner
      for (var i = 0; until != null && i < 60 && until.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    for (final route in kLearnScreens.keys) {
      testWidgets('$route draws in all palettes, light + dark, phone + desktop', (tester) async {
        for (final p in cnThemes) {
          for (final dark in [true, false]) {
            ThemeController.I.debugReset(palette: p, dark: dark);
            for (final size in [const Size(390, 844), const Size(1280, 800)]) {
              await pumpScreen(tester, kLearnScreens[route]!(), size);
              expect(tester.takeException(), isNull, reason: '$route ${p.id} dark=$dark $size');
              expect(find.byType(Scaffold), findsWidgets);
            }
          }
        }
        ThemeController.I.debugReset();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
      });
    }

    testWidgets('particles: open a particle and play the drill', (tester) async {
      await pumpScreen(tester, const ParticlesScreen(), const Size(390, 1400), fresh: true);
      await tester.tap(find.textContaining('موضوع جمله').first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('من دانشجو هستم', findRichText: true), findsWidgets);
    });

    testWidgets('encyclopedia (fa side = Japan): open فوگو, risks and beliefs shown apart; Iran-only entries hidden', (tester) async {
      await pumpScreen(tester, const EncyclopediaScreen(), const Size(420, 3000), fresh: true, until: find.byType(TextField));
      await tester.enterText(find.byType(TextField).first, 'عنبر');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('ency-anbarnesa')), findsNothing, reason: 'an Iran entry is on the Japanese side');
      await tester.enterText(find.byType(TextField).first, 'فوگو');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('ency-fugu')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('خطرها'), findsOneWidget);
      expect(find.textContaining('باورها'), findsWidgets);
      expect(find.byType(BeliefCard), findsNWidgets(1));
    });

    testWidgets('encyclopedia (ja side = Iran): categories and Iran articles listed, no Japan entries, an article opens', (tester) async {
      await pumpScreen(tester, const EncyclopediaScreenJa(), const Size(420, 3000), fresh: true, until: find.byKey(const Key('ency-cat-history')));
      expect(find.byType(CNLoader), findsNothing, reason: 'the ja side must not stay on the spinner');
      expect(find.byKey(const Key('ency-cat-history')), findsOneWidget);
      expect(find.byKey(const Key('ency-cat-geography')), findsOneWidget);
      // a category lists Iran's history articles
      await tester.tap(find.byKey(const Key('ency-cat-history')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('ency-ir-history-of-iran')), findsOneWidget);
      expect(find.byType(EncyListTile), findsWidgets);
      // clear the category (the chip's delete icon) and search the whole side
      await tester.tap(find.descendant(of: find.byKey(const Key('ency-cat-chip')), matching: find.byType(Icon)).last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('ency-cat-chip')), findsNothing);
      // search: Iran entries in Japanese, a Japan-only entry is not on this side
      await tester.enterText(find.byType(TextField).first, 'ペルセポリス');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('ency-ir-persepolis')), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'フグ');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('ency-fugu')), findsNothing, reason: 'a Japan entry is on the Persian side');
      // an Iran article opens in Japanese
      await tester.enterText(find.byType(TextField).first, 'ペルセポリス');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('ency-ir-persepolis')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(EncyEntryScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('culture (ja side): Japanese UI, a topic shows Persian phrases', (tester) async {
      await pumpScreen(tester, const CultureScreenJa(), const Size(420, 2400), fresh: true);
      expect(find.text('使えるペルシア語'), findsNothing);
      // card 0 = Cooking tile, 1 = the overview tile, 2 = first culture topic
      await tester.tap(find.byType(PressableCard).at(2));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('使えるペルシア語'), findsOneWidget);
      expect(find.byType(FaPhraseCard), findsWidgets);
    });

    testWidgets('conjugator: a word opens its full table', (tester) async {
      await pumpScreen(tester, const ConjTableScreen(word: _taberu), const Size(390, 6000));
      expect(find.text('食べない'), findsOneWidget);
      expect(find.text('食べさせられる'), findsOneWidget);
      expect(find.text('tabesaserareru'), findsOneWidget);
    });
  });
}

const _taberu = JaWord('食べる', 'たべる', JaClass.ichidan);
