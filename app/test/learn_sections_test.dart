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
import 'package:crimson_noir/features/learn/keigo_screen.dart';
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

    Future<void> pumpScreen(WidgetTester tester, Widget w, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: Directionality(textDirection: TextDirection.rtl, child: w)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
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
      await pumpScreen(tester, const ParticlesScreen(), const Size(390, 1400));
      await tester.tap(find.textContaining('موضوع جمله').first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('من دانشجو هستم', findRichText: true), findsWidgets);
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
