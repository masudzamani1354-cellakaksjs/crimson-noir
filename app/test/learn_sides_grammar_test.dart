// Academy on the side API + the Japanese-speaker side's Persian grammar:
//   * learn_sides.dart is registered with SideFeatures: a Persian-side lesson route is refused on the Japanese
//     side (and the other way round); the Japanese Academy shows LearnHubSectionJa, the Persian one does not
//   * fa_course v2: prepositions / را / که and grammar points by level with valid quizzes, the taarof drill
//   * Persian tests now also ask letters, spelling and grammar
//   * screens: a quiz answer shows its explanation; the taarof drill counts right answers
//   * rendering fixes: ruby sits directly above its kanji; example cards show the pack's exact romaji (never the
//     engine's output over it); app-bar titles fall back to the Japanese font (no empty boxes for 敬語)
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/widgets/cn_widgets.dart';
import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/features/learn/exams/exam_builder.dart';
import 'package:crimson_noir/features/learn/fa/fa_conjugator.dart';
import 'package:crimson_noir/features/learn/fa/fa_course_screen.dart';
import 'package:crimson_noir/features/learn/fa/fa_grammar_screen.dart';
import 'package:crimson_noir/features/learn/learn_hub_section.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/learn/learn_sides.dart';
import 'package:crimson_noir/features/learn/learn_widgets.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

Map<String, dynamic> _pack(String n) => jsonDecode(File('assets/content/$n.json').readAsStringSync()) as Map<String, dynamic>;

Future<void> _frames(WidgetTester t, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('sides', () {
    test('every ready lesson route is owned by exactly its side', () {
      for (final f in kLearnSideFeatures.where((f) => f.ready && f.id != 'fa.kana')) {
        final own = f.side == 'ja' ? AppSide.ja : AppSide.fa;
        final other = own == AppSide.ja ? AppSide.fa : AppSide.ja;
        expect(SideFeatures.byId('learn.${f.id}'), isNotNull, reason: f.id);
        expect(SideFeatures.allowed(f.route, own), isTrue, reason: '${f.id} on its side');
        expect(SideFeatures.allowed(f.route, other), isFalse, reason: '${f.id} refused on the other side');
        // listed by LearnHubSection(Ja), never twice through SidePlace lists
        expect(SideFeatures.byId('learn.${f.id}')!.places, isEmpty);
      }
      expect(SideFeatures.allowed('/ja/learn/preps', AppSide.ja), isTrue);
      expect(SideFeatures.allowed('/ja/learn/grammar', AppSide.fa), isFalse);
      expect(SideFeatures.allowed('/learn/keigo', AppSide.ja), isFalse);
    });

    Future<void> boot(WidgetTester t, String location, AppSide side) async {
      t.view.physicalSize = const Size(1080, 6000);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      AppSideController.I.debugSet(side);
      addTearDown(() => AppSideController.I.debugSet(AppSide.fa));
      await t.runAsync(() async => buildTestEnv());
      await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
      await _frames(t);
    }

    testWidgets('Japanese Academy shows the Persian course; Persian Academy does not', (t) async {
      await boot(t, '/academy', AppSide.ja);
      expect(find.byType(LearnHubSectionJa), findsOneWidget);
      expect(find.byKey(const Key('learnja-preps')), findsOneWidget);
      expect(find.byKey(const Key('learnja-grammar')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await boot(t, '/academy', AppSide.fa);
      expect(find.byType(LearnHubSectionJa), findsNothing);
      expect(find.byKey(const Key('learnja-preps')), findsNothing);
    });

    testWidgets('a Japanese-side lesson opened on the Persian side falls back to Home', (t) async {
      await boot(t, '/ja/learn/preps', AppSide.fa);
      expect(find.byType(FaPrepsScreen), findsNothing);
    });
  });

  group('fa_course v2 content', () {
    final p = _pack('fa_course');
    void validPoint(Map x) {
      expect((x['title'] as String).trim(), isNotEmpty);
      expect(x['title'], isNot(contains('{')), reason: 'readings converted to ruby markup');
      expect((x['ex'] as List), isNotEmpty, reason: '${x['id']} has examples');
      for (final e in (x['ex'] as List).cast<Map>()) {
        expect(e['fa'], matches(RegExp(r'[\u0600-\u06ff]')), reason: '${x['id']}');
        expect((e['latin'] as String).trim(), isNotEmpty);
      }
      for (final q in (x['quiz'] as List).cast<Map>()) {
        final o = (q['options'] as List).cast<String>();
        expect(o.length, greaterThanOrEqualTo(3));
        expect(o.toSet().length, o.length, reason: 'distinct: $o');
        expect(q['answer'], inInclusiveRange(0, o.length - 1));
        expect((q['explain'] as String).trim(), isNotEmpty);
      }
    }

    test('prepositions, را and که lessons with quizzes', () {
      final ps = (p['preps'] as List).cast<Map>();
      expect({for (final x in ps) x['id']}, containsAll(['be', 'az', 'ba', 'dar', 'baraye', 'ta', 'bi', 'place', 'ra', 'ke_rel', 'ke_conj']));
      ps.forEach(validPoint);
      expect(ps.every((x) => (x['quiz'] as List).isNotEmpty), isTrue);
      final ra = ps.firstWhere((x) => x['id'] == 'ra');
      expect((ra['ex'] as List).cast<Map>().map((e) => e['fa']), contains('کتاب خواندم.'), reason: 'را vs no را contrast');
    });

    test('grammar points on all three levels with quizzes', () {
      final gs = (p['grammar'] as List).cast<Map>();
      for (var lv = 0; lv < 3; lv++) {
        expect(gs.where((g) => g['level'] == lv).length, greaterThanOrEqualTo(4), reason: 'level $lv');
      }
      gs.forEach(validPoint);
      expect(gs.where((g) => (g['quiz'] as List).isNotEmpty).length, gs.length);
    });

    test('taarof drill: situations with Persian answers', () {
      final d = (p['taarof_drill'] as List).cast<Map>();
      expect(d.length, greaterThanOrEqualTo(10));
      for (final x in d) {
        final o = (x['options'] as List).cast<Map>();
        expect(o.length, 3);
        expect(o.every((y) => RegExp(r'[\u0600-\u06ff]').hasMatch(y['fa'] as String)), isTrue);
        expect(x['answer'], inInclusiveRange(0, 2));
      }
    });

    test('shuffled options keep the right answer and a stable order', () {
      final (a, i) = shuffledOptions(['A', 'B', 'C', 'D'], 0, 'k1');
      final (b, j) = shuffledOptions(['A', 'B', 'C', 'D'], 0, 'k1');
      expect(a, b);
      expect(a[i], 'A');
      expect(i, j);
    });
  });

  test('Persian tests ask letters, spelling and grammar too', () {
    final verbs = [for (final v in (_pack('fa_verbs')['verbs'] as List).cast<Map>()) FaVerb.fromJson(v)];
    final course = _pack('fa_course');
    final kinds = <ExamKind>{};
    for (var l = 0; l < kFaLevels.length; l++) {
      for (var s = 0; s < kStagesPerLevel; s++) {
        final qs = buildFaStage(verbs: verbs, culture: _pack('culture'), ency: _pack('ency'), course: course, level: l, stage: s);
        expect(qs.length, 10, reason: 'level $l stage $s');
        for (final q in qs) {
          expect(q.options.toSet().length, q.options.length, reason: '${q.kind} ${q.options}');
          expect(q.answer, inInclusiveRange(0, q.options.length - 1));
          kinds.add(q.kind);
        }
      }
    }
    expect(kinds, containsAll([ExamKind.faLetter, ExamKind.faWriting, ExamKind.faGrammar, ExamKind.faConj]));
    // a spelling question's answer is the example's own spelling
    final ws = faWritingQs(course, Random(3), 20);
    final spellings = {for (final l in (course['lessons'] as List).cast<Map>()) for (final e in (l['ex'] as List).cast<Map>()) e['latin']: e['fa']};
    for (final q in ws) {
      expect(q.options[q.answer], spellings[q.stem]);
    }
  });

  group('screens', () {
    setUpAll(() {
      ContentStore.bundle = _DiskBundle();
    });
    Future<void> pump(WidgetTester t, Widget w) async {
      ContentStore.clear();
      LearnPacks.clearForTests();
      t.view.physicalSize = const Size(420, 5000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: w));
      // the pack is decoded off the UI thread: wait (real time) until the loader is gone
      for (var k = 0; k < 20; k++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
        await _frames(t, 3);
        if (find.byType(CNLoader).evaluate().isEmpty) break;
      }
      await _frames(t, 10);
    }

    testWidgets('prepositions: answering a quiz shows the explanation', (t) async {
      await pump(t, const FaPrepsScreen());
      expect(find.byKey(const Key('fapoint-be')), findsOneWidget);
      final card = find.byKey(const Key('faquiz-be-0'));
      expect(card, findsOneWidget);
      await t.tap(find.descendant(of: card, matching: find.byKey(const ValueKey('mcq-0'))));
      await _frames(t, 5);
      expect(find.descendant(of: card, matching: find.byType(GoldNote)), findsOneWidget);
    });

    testWidgets('taarof: drill tab counts right answers', (t) async {
      await pump(t, const FaTaarofScreen());
      await t.tap(find.byKey(const Key('taarof-tab-drill')));
      await _frames(t, 10);
      final first = find.byKey(const Key('taarofdrill-d0'));
      expect(first, findsOneWidget);
      // the right answer is the option that starts with خواهش می‌کنم، چقدر
      await t.tap(find.descendant(of: first, matching: find.textContaining('چقدر')));
      await _frames(t, 5);
      expect(find.text('1 / ${(_pack('fa_course')['taarof_drill'] as List).length}'), findsOneWidget);
      // the explanation box draws readings above the kanji (RubyLabel), never inline 漢字（かな）
      final note = find.descendant(of: first, matching: find.byType(GoldNote));
      expect(note, findsOneWidget);
      final explain = (_pack('fa_course')['taarof_drill'] as List).cast<Map>().first['explain'] as String;
      if (RubyLabel.hasRuby(explain)) {
        expect(find.descendant(of: note, matching: find.byKey(const Key('ruby'))), findsWidgets);
      }
      for (final w in t.widgetList<Text>(find.descendant(of: note, matching: find.byType(Text)))) {
        expect(RegExp(r'[\u3400-\u9fff]（[\u3040-\u309f]+）').hasMatch(w.data ?? ''), isFalse, reason: w.data);
      }
    });

    testWidgets('grammar: three level tabs', (t) async {
      await pump(t, const FaGrammarScreen());
      expect(find.byKey(const Key('fagrammar-tab-2')), findsOneWidget);
      expect(find.byKey(const Key('fapoint-sov')), findsOneWidget);
    });
  });

  group('rendering fixes', () {
    testWidgets('ruby sits directly above its kanji, on the same line', (t) async {
      await t.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: Scaffold(body: Center(child: SizedBox(width: 600, child: RubyLabel('ペルシア語は右《みぎ》から左《ひだり》へ書《か》きます。', style: JaText.style(size: 20).copyWith(height: 1.5)))))));
      final kanji = t.getRect(find.text('右'));
      final ruby = t.getRect(find.text('みぎ'));
      expect(ruby.bottom, lessThanOrEqualTo(kanji.top + 2), reason: 'reading above the kanji');
      expect((ruby.center.dx - kanji.center.dx).abs(), lessThan(2), reason: 'centred over it');
      final kana = t.getRect(find.text('か').first); // first plain-kana cell after 右
      expect((kana.bottom - kanji.bottom).abs(), lessThan(2), reason: 'base line shared with the plain text');
    });

    testWidgets('Finglish under a Persian option stays LTR («bāshe, mersi!», not «!bāshe, mersi»)', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: CNTheme.dark(),
        home: Scaffold(body: McqCard(question: '', options: const ['باشه، مرسی!\nbāshe, mersi!', 'نه.\nna.'], answer: 0, rtlOptions: true, jaOptions: false)),
      ));
      final roman = t.widget<Text>(find.descendant(of: find.byKey(const Key('mcq-roman')).first, matching: find.byType(Text)).first);
      expect(roman.data, 'bāshe, mersi!');
      expect(roman.textDirection, TextDirection.ltr);
      final fa = t.widget<Text>(find.text('باشه، مرسی!'));
      expect(fa.textDirection, TextDirection.rtl);
    });

    testWidgets('Persian inside a Japanese sentence stays one right-to-left piece (with and without ruby)', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: CNTheme.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 700,
            child: Column(children: [
              RubyLabel('運転手《うんてんしゅ》が「قابل نداره（お金はいりませんよ）」と言いました。', style: JaText.style(size: 16)),
              RubyLabel('「قابل نداره」と言います。', key: const Key('plain'), style: JaText.style(size: 16)),
              RubyLabel('ペルシア語《ご》のことわざ「آب که از سر گذشت، چه یک ذرع چه صد ذرع」をやさしく説明《せつめい》して', key: const Key('proverb'), style: JaText.style(size: 16)),
            ]),
          ),
        ),
      ));
      // with ruby: 「 + the isolated phrase is one left-to-right cell (RLI…PDI keeps the words right to left)
      final cell = t.widget<Text>(find.text(persianQuote('「', 'قابل نداره', '')));
      expect(cell.textDirection, TextDirection.ltr, reason: 'one cell: letters join, word order kept, bracket outside');
      // the AI example: the closing 」 is in the same cell, so it never starts a line alone
      final proverb = t.widget<Text>(find.text('「\u2067آب که از سر گذشت، چه یک ذرع چه صد ذرع\u2069」'));
      expect(proverb.textDirection, TextDirection.ltr);
      final plain = t.widget<Text>(find.descendant(of: find.byKey(const Key('plain')), matching: find.byType(Text)));
      expect(plain.data, '「\u2067قابل نداره\u2069」と言います。', reason: 'Persian run isolated, brackets stay put');
      expect(plain.textDirection, TextDirection.ltr);
      expect(t.takeException(), isNull);
    });

    testWidgets('example card shows the pack romaji even without the voice service', (t) async {
      RomajiMemo.converter = (ja) async => RomajiResult(romaji: 'WRONG', tokens: [RomajiToken(surface: ja, reading: null, romaji: 'WRONG')], hasUncertain: false);
      await t.pumpWidget(MaterialApp(
        theme: CNTheme.dark(),
        home: Scaffold(
          body: LearnExample({
            'ja': '明日行きます。',
            'fa': 'فردا می‌روم.',
            'tok': [
              ['明日', 'ashita', 'あした'],
              ['行きます', 'ikimasu', 'いきます'],
              ['。', '.', '。'],
            ],
          }),
        ),
      ));
      await _frames(t, 3);
      expect(find.textContaining('WRONG', findRichText: true), findsNothing);
      expect(find.textContaining('ashita', findRichText: true), findsOneWidget);
    });

    test('app-bar titles fall back to the Japanese font', () {
      expect(CNTheme.dark().appBarTheme.titleTextStyle!.fontFamilyFallback, contains(CN.jaFont));
    });
  });
}
