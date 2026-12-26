// «جمله‌ی خودم» drills: strict char-by-char grading of the learner's own writing (typed and hand-copied), exercises
// from /v1/analyze (particles, conjugation, translation, dictation) and the stricter "Say it" mora scoring.
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/features/academy/stroke_engine.dart';
import 'package:crimson_noir/features/academy/stroke_widgets.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/voice/my_sentence_drills.dart';
import 'package:crimson_noir/features/voice/sentence_grading.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stroke_samples.dart' show openDictAsset;

const _ja = '私は東京へ行きます。';
Map<String, dynamic> _w(String s, String lemma, String kana, String role, {String formation = ''}) =>
    {'surface': s, 'lemma': lemma, 'reading_kana': kana, 'grammar_role_fa': role, 'formation_fa': formation};
final _analysis = AnalysisResult.fromJson({
  'words': [
    _w('私', '私', 'わたし', 'ضمیر'),
    _w('は', 'は', 'は', 'نشانه‌ی موضوع'),
    _w('東京', '東京', 'とうきょう', 'اسم خاص'),
    _w('へ', 'へ', 'へ', 'جهت'),
    _w('行き', '行く', 'いき', 'فعل', formation: 'بن ます‌دار'),
    _w('ます', 'ます', 'ます', 'فعل کمکی'),
    _w('。', '。', '', ''),
  ],
});

Widget wrap(Widget w) => MaterialApp(theme: CNTheme.dark(), home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SingleChildScrollView(child: w))));

void main() {
  // hand copy needs the real KanjiVG strokes from the bundled dictionary (built by CI); skipped when it is not built
  final dictSkip = !File('assets/db/dict.sqlite.gz').existsSync();
  setUpAll(() async {
    RomajiEngine.instance.useWorker = false;
    await RomajiEngine.instance.warmUp();
    final db = openDictAsset();
    if (db != null) DictDb.debugUse(db);
  });

  group('gradeChars (strict, character by character)', () {
    test('exact → perfect', () {
      final g = gradeChars(_ja, '私は東京へ行きます。');
      expect(g.perfect, isTrue);
      expect(g.score, 1);
    });
    test('a wrong character, a missing one and an extra one are each marked, the rest stays right', () {
      final g = gradeChars(_ja, '私が東京行きますよ。');
      expect(g.cells.where((c) => c.op == CharOp.wrong).map((c) => '${c.expected}>${c.got}'), ['は>が']);
      expect(g.cells.where((c) => c.op == CharOp.missing).map((c) => c.expected), ['へ']);
      expect(g.cells.where((c) => c.op == CharOp.extra).map((c) => c.got), ['よ']);
      expect(g.wrongTargetChars, ['は', 'へ']);
      expect(g.perfect, isFalse);
      expect(g.score, closeTo(0.8, 1e-9));
    });
    test('strict: katakana for hiragana and missing punctuation count; spaces do not', () {
      expect(gradeChars('ひと', 'ヒト').perfect, isFalse);
      expect(gradeChars('行きます。', '行きます').perfect, isFalse);
      expect(gradeChars('行きます', ' 行き ます ').perfect, isTrue);
    });
  });

  group('scoreSpeech (weighted mora distance)', () {
    test('morae: yōon is one mora, っ ん ー are their own', () {
      expect(toMorae('きょうはがっこうへいった'), ['きょ', 'う', 'は', 'が', 'っ', 'こ', 'う', 'へ', 'い', 'っ', 'た']);
      expect(toMorae('コーヒー'), ['こ', 'ー', 'ひ', 'ー']);
    });
    test('the same reading passes with 100 %', () {
      final s = scoreSpeech('わたしはとうきょうへいきます', 'ワタシハトウキョウヘイキマス');
      expect(s.score, 1);
      expect(s.passed, isTrue);
      expect(s.wrong, isEmpty);
    });
    test('a voicing slip costs half a mora; the wrong mora is highlighted', () {
      final s = scoreSpeech('わたしはとうきょうへいきます', 'わたしはどうきょうへいきます');
      expect(s.score, greaterThan(0.95));
      expect(s.wrong, {4});
      expect(s.target[4], 'と');
    });
    test('pass only at 85 % or more', () {
      final s = scoreSpeech('わたしはとうきょうへいきます', 'わたしはきょうとへいきます');
      expect(s.passed, s.score >= 0.85);
      expect(s.passed, isFalse);
      expect(s.wrong, isNotEmpty);
    });
    test('unrelated speech scores below 10 % and is labelled unrelated', () {
      for (final heard in ['おなかがすいたからごはんをたべよう', 'あしたはあめがふるでしょう', 'さようなら', 'ねこがすきですか', 'でんしゃがおくれています']) {
        final s = scoreSpeech('わたしはとうきょうへいきます', heard);
        expect(s.score, lessThan(0.10), reason: '$heard: ${s.score} (raw ${s.raw})');
        expect(s.unrelated, isTrue, reason: heard);
      }
    });
    test('readings: from /v1/analyze, or the bundled analyzer; an uncertain word gives no reading', () async {
      expect(readingFromAnalysis(_analysis), 'わたしはとうきょうへいきます');
      // 私 has two dictionary readings (わたし / わたくし): both are offered for what was heard, the target is never guessed
      final r = await RomajiEngine.instance.convert('私は東京へ行きます。');
      expect(readingsFromRomaji(r), contains('わたしはとうきょうへいきます'));
      if (readingsFromRomaji(r).toSet().length > 1) expect(readingFromRomaji(r), isNull);
      expect(bestSpeechScore('わたしはとうきょうへいきます', readingsFromRomaji(r))!.score, 1);
    });
  });

  group('widgets', () {
    testWidgets('typed writing: wrong characters are shown with the expected ones', (t) async {
      await t.pumpWidget(wrap(const WriteItYourself(japanese: _ja)));
      await t.enterText(find.byKey(const ValueKey('write-typed')), '私が東京へ行きます。');
      await t.tap(find.byKey(const Key('write-typed-check')));
      await t.pump();
      expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('cd-wrong-')), findsOneWidget);
      expect(find.textContaining('نویسه‌ی نادرست: は'), findsOneWidget);
    });

    testWidgets('hand copy: a wrong shape fails strictly, the right strokes pass, a character without KanjiVG data is not scored', (t) async {
      t.view.physicalSize = const Size(1080, 4000);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      // KanjiVG has 。、！ but not the full-width ？: that one must say so and not be scored
      expect(StrokeTemplate.of('？'), isNull);
      await t.pumpWidget(wrap(const SizedBox(width: 400, child: HandCopy(japanese: '一？'))));
      await t.pump();
      final canvas = find.byKey(const Key('hc-canvas-0'));
      final r = t.getRect(canvas);
      // a vertical line for 一 (a horizontal stroke)
      final g = await t.startGesture(r.topCenter + const Offset(0, 20));
      for (var i = 1; i <= 10; i++) {
        await g.moveBy(Offset(0, r.height / 12));
      }
      await g.up();
      await t.pump();
      await t.tap(find.byKey(const Key('hc-check')));
      await t.pump();
      expect(find.textContaining('نادرست'), findsWidgets);
      // the real stroke of 一, drawn where KanjiVG puts it
      await t.tap(find.text('پاک کردن'));
      await t.pump();
      final tpl = StrokeTemplate.of('一')!;
      final k = r.width / kvgSize;
      final pts = tpl.polylines.first;
      final g2 = await t.startGesture(r.topLeft + pts.first * k);
      for (final p in pts.skip(1)) {
        await g2.moveTo(r.topLeft + p * k);
      }
      await g2.up();
      await t.pump();
      await t.tap(find.byKey(const Key('hc-check')));
      await t.pump();
      expect(find.byKey(const Key('hc-result')), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('hc-result'))).data, startsWith('درست'));
      await t.tap(find.byKey(const Key('hc-1')));
      await t.pump();
      expect(find.byKey(const Key('hc-nodata')), findsOneWidget);
    }, skip: dictSkip);

    testWidgets('exercises from /v1/analyze: particle blanks, conjugation, translation, dictation', (t) async {
      t.view.physicalSize = const Size(1080, 8000);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      await t.pumpWidget(wrap(SentenceExercises(japanese: _ja, analysis: _analysis, persian: 'من به توکیو می‌روم.')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump();
      // は and へ are blanks; picking the wrong one shows the right answer
      expect(find.byKey(const ValueKey('pb-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('pb-3')), findsOneWidget);
      await t.tap(find.byKey(const Key('pc-1-が')));
      await t.pump();
      expect(find.textContaining('نادرست — جواب: は'), findsOneWidget);
      await t.tap(find.byKey(const Key('pc-3-へ')));
      await t.pump();
      expect(find.byKey(const Key('pb-result-3')), findsOneWidget);
      // conjugation: 行き from 行く
      await t.enterText(find.byKey(const ValueKey('conj-4')), '行く');
      await t.tap(find.byKey(const Key('conj-4-check')));
      await t.pump();
      expect(find.byKey(const Key('cd-summary')), findsOneWidget);
      // translation and dictation are graded strictly too
      expect(find.text('من به توکیو می‌روم.'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('dictation')), _ja);
      await t.tap(find.byKey(const Key('dictation-check')));
      await t.pump();
      expect(find.textContaining('کاملاً درست'), findsOneWidget);
      expect(find.byKey(const Key('dictation-play')), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is Text && w.data == _ja), findsNothing); // the dictation sentence is not shown
    });

    testWidgets('say it: unrelated speech shows «نامرتبط», wrong morae are highlighted', (t) async {
      await t.pumpWidget(wrap(SpeechScoreView(score: scoreSpeech('わたしはとうきょうへいきます', 'あしたはあめがふるでしょう'))));
      expect(t.widget<Text>(find.byKey(const Key('say-score'))).data, 'نامرتبط');
      await t.pumpWidget(wrap(SpeechScoreView(score: scoreSpeech('わたしはとうきょうへいきます', 'わたしはどうきょうへいきます'))));
      expect(find.byKey(const Key('mora-4-bad')), findsOneWidget);
      expect(find.byKey(const Key('mora-0-ok')), findsOneWidget);
    });
  });
}
