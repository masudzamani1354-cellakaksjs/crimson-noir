// slang-5 (2026-12-29): much bigger slang / kinaye / proverb packs, age tags and the «جدید / 新» badge.
//  • every pack grew by at least half over the previous release (slang-ja 932, slang-fa 428, kinaye-ja 979,
//    kinaye-fa 1106, proverb-ja 907, proverb-fa 2000 entries) and still validates;
//  • every entry carries an age tag 0 / 14 / 18; explicit sexual entries are always 18; every slang entry is 14+;
//  • new entries carry `added` and the pack `new_since`, so exactly those get the badge;
//  • Persian rows without a Japanese meaning quote their Persian source (fa.wiktionary / Dehkhoda / fa.wikipedia) or
//    are AI-only; Japanese rows always have a Persian meaning;
//  • the list hides entries above the user's age group: 18+ hidden until an age group is chosen (with a «choose»
//    button), shown for 18+, and under-14 sees no slang at all; the quiz never asks an entry above the age group.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/course/course_store.dart';
import 'package:crimson_noir/features/slang/slang_model.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'slang_pack_test.dart' show DiskBundle;

const before = {'slang_ja': 932, 'slang_fa': 428, 'kinaye_ja': 979, 'kinaye_fa': 1106, 'proverb_ja': 907, 'proverb_fa': 2000};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('packs', () {
    final packs = <String, SlangPack>{};
    final raw = <String, Map<String, dynamic>>{};
    setUpAll(() {
      for (final n in before.keys) {
        final s = File('assets/content/$n.json').readAsStringSync();
        raw[n] = jsonDecode(s) as Map<String, dynamic>;
        packs[n] = SlangPack.parse(s);
      }
    });

    test('each pack grew by at least 50 % and validates', () {
      for (final n in before.keys) {
        expect(validatePack(raw[n]!), isEmpty, reason: n);
        expect(packs[n]!.entries.length, greaterThanOrEqualTo((before[n]! * 1.5).floor()), reason: n);
      }
    });

    test('age tags: 0 / 14 / 18, sexual entries 18, slang 14+', () {
      for (final n in before.keys) {
        for (final e in packs[n]!.entries) {
          expect({0, 14, 18}, contains(e.age), reason: '$n ${e.word}');
          if (e.isAdult) expect(e.age, 18, reason: '$n ${e.word}');
          if (n.startsWith('slang')) expect(e.age, greaterThanOrEqualTo(14), reason: '$n ${e.word}');
          // youth / school entries are never 18+
          if (e.cat == 'youth' || e.cat == 'school') expect(e.age, lessThan(18), reason: '$n ${e.word}');
        }
      }
      // the validator rejects a sexual entry tagged below 18
      final j = jsonDecode(jsonEncode(raw['slang_ja'])) as Map<String, dynamic>;
      final sex = (j['entries'] as List).cast<Map<String, dynamic>>().firstWhere((e) => e['cat'] == 'sexual');
      sex['age'] = 14;
      expect(validatePack(j).join(), contains('18+'));
    });

    test('new entries are badged (added ≥ new_since), old ones are not', () {
      for (final n in before.keys) {
        final p = packs[n]!;
        expect(p.newSince, '2026-12-29', reason: n);
        final fresh = p.entries.where((e) => e.isNewIn(p)).length;
        expect(fresh, p.entries.length - before[n]!, reason: n);
        expect(p.entries.first.isNewIn(p), isFalse, reason: n);
      }
    });

    test('meanings: Japanese rows always have Persian; new Persian rows quote a source or are AI-only', () {
      for (final n in before.keys) {
        for (final e in packs[n]!.entries) {
          if (e.lang == 'ja') {
            expect(e.meaning.trim(), isNotEmpty, reason: e.word);
          } else if (e.meaningSrc == 'none') {
            expect(e.meaning, isEmpty, reason: e.word);
            if (e.faMeaning.isNotEmpty) expect(e.faMeaningSrc, isNotNull, reason: e.word);
          }
        }
      }
      // «پَ نَ پَ» (the user's example) is sourced from fa.wikipedia
      final pnp = packs['slang_fa']!.entries.firstWhere((e) => e.word == 'پَ نَ پَ');
      expect(pnp.sources.single.name, contains('fa.wikipedia'));
      expect(pnp.faMeaning, contains('پس نه پس'));
    });
  });

  group('screen', () {
    late SlangStore store;
    late Directory tmp;
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      tmp = Directory.systemTemp.createTempSync('cn-slang5-');
      store = SlangStore(bundle: DiskBundle(), supportDir: () async => tmp, baseUrl: () => '', fetch: (u) async => throw StateError('offline'));
      await store.load('slang-ja');
      await store.favorites();
    });
    tearDownAll(() {
      tmp.deleteSync(recursive: true);
      CourseAge.debugSet(AppSide.fa, null);
    });

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: SlangScreen(store: store, initialPack: 'slang-ja')));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('18+ hidden until an age group is chosen; adult sees all; under 14 sees none; badge shown', (tester) async {
      final p = store.pack('slang-ja')!;
      final adult = p.entries.firstWhere((e) => e.age == 18);
      CourseAge.debugSet(AppSide.fa, null);
      await pump(tester);
      expect(find.byKey(const Key('slang-age-hidden')), findsOneWidget);
      expect(find.byKey(const Key('slang-choose-age')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('slang-search')), adult.word);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(Key('slang-star-${adult.id}')), findsNothing);

      CourseAge.debugSet(AppSide.fa, AgeGroup.adult);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(Key('slang-star-${adult.id}')), findsOneWidget);
      expect(find.byKey(const Key('slang-age-hidden')), findsNothing);

      CourseAge.debugSet(AppSide.fa, AgeGroup.under14);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(const Key('slang-search')), '');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('slang-word')), findsNothing);

      // a new entry shows the «جدید» badge
      CourseAge.debugSet(AppSide.fa, AgeGroup.teen);
      final fresh = p.entries.firstWhere((e) => e.isNewIn(p) && e.age <= 14);
      await tester.enterText(find.byKey(const Key('slang-search')), fresh.word);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.descendant(of: find.byKey(ValueKey(fresh.id)), matching: find.byKey(const Key('slang-new'))), findsOneWidget);
      expect(find.text('جدید'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    test('quiz never uses entries above the age group', () {
      final p = store.pack('slang-ja')!;
      final qs = buildSlangQuiz(p.visibleFor(14), p.visibleFor(14), n: 50, seed: 3);
      expect(qs, isNotEmpty);
      for (final q in qs) {
        for (final c in q.choices) {
          expect(c.age, lessThanOrEqualTo(14));
        }
      }
    });
  });
}
