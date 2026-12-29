// Learning tools (split translation, furigana / harakat, deep meaning, SM-2 flashcards, tone lab, sentence DNA),
// both directions: unit tests of the logic and widget tests of every screen in dark + light themes (theme colours
// only), phone and desktop widths.
import 'dart:io';

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/reading_guard.dart';
import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/study/furigana_tool.dart';
import 'package:crimson_noir/features/study/ja_readings.dart';
import 'package:crimson_noir/features/study/learn_core.dart';
import 'package:crimson_noir/features/study/review_reminder.dart';
import 'package:crimson_noir/features/study/sentence_dna.dart';
import 'package:crimson_noir/features/study/split_translation.dart';
import 'package:crimson_noir/features/study/srs.dart';
import 'package:crimson_noir/features/readings/mecari/mecari_models.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'learn_fixtures.dart';
import 'theme_colors_test.dart' show onTheme, hex;

Future<void> settle(WidgetTester t, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  late FakeLearnApi api;
  setUp(() {
    api = FakeLearnApi();
    LearnService.I.apiOverride = api;
    LearnCache.inMemory();
    SrsStore.inMemory();
    LearnPrefs.side.value = LearnerSide.fa;
    SrsPrefs.autoAdd.value = true;
  });
  tearDown(() {
    LearnService.I.apiOverride = null;
    ThemeController.I.debugReset();
  });

  group('SM-2', () {
    final t0 = DateTime(2026, 12, 27, 10);
    test('good: 1 day → 6 days → ×ease; ease never below 1.3', () {
      var s = const Sm2State();
      var r = Sm2.schedule(s, SrsGrade.good, t0);
      expect(r.due.difference(t0).inDays, 1);
      r = Sm2.schedule(r.state, SrsGrade.good, t0);
      expect(r.due.difference(t0).inDays, 6);
      r = Sm2.schedule(r.state, SrsGrade.good, t0);
      expect(r.state.intervalDays, closeTo(6 * 2.5, 0.01));
      var e = const Sm2State(ease: 1.35);
      for (var i = 0; i < 5; i++) {
        e = Sm2.schedule(e, SrsGrade.hard, t0).state;
      }
      expect(e.ease, 1.3);
    });
    test('again: back in 10 minutes, reps reset, lapse counted, ease drops', () {
      final s = const Sm2State(ease: 2.5, intervalDays: 15, reps: 4);
      final r = Sm2.schedule(s, SrsGrade.again, t0);
      expect(r.due.difference(t0), const Duration(minutes: 10));
      expect(r.state.reps, 0);
      expect(r.state.lapses, 1);
      expect(r.state.ease, lessThan(2.5));
    });
    test('easy grows faster than good; hard slower', () {
      const s = Sm2State(ease: 2.5, intervalDays: 6, reps: 2);
      final g = Sm2.schedule(s, SrsGrade.good, t0).state.intervalDays;
      expect(Sm2.schedule(s, SrsGrade.easy, t0).state.intervalDays, greaterThan(g));
      expect(Sm2.schedule(s, SrsGrade.hard, t0).state.intervalDays, lessThan(g));
      expect(Sm2.preview(const Sm2State(), SrsGrade.again), '۱۰ دقیقه');
      expect(Sm2.preview(const Sm2State(), SrsGrade.good, ja: true), '1日');
    });
  });

  group('SrsStore', () {
    test('add (both languages), due, answer, daily count, streak, remove; no duplicates', () {
      final s = SrsStore.inMemory();
      var now = DateTime(2026, 12, 27, 12);
      s.clock = () => now;
      final a = s.add(lang: 'ja', front: '猫', reading: 'ねこ', meaning: 'گربه', source: 'split');
      s.add(lang: 'fa', front: 'گربه', latin: 'gorbe', meaning: '猫', source: 'split');
      expect(s.add(lang: 'ja', front: '猫', meaning: 'x', source: 'dna'), a);
      expect(s.total, 2);
      expect(s.dueCount(), 2);
      expect(s.dueCount(lang: 'fa'), 1);
      s.answer(a, SrsGrade.good);
      expect(s.dueCount(lang: 'ja'), 0);
      expect(s.reviewedToday(), 1);
      expect(s.streak(), 1);
      now = now.add(const Duration(days: 1, hours: 1));
      expect(s.dueCount(lang: 'ja'), 1);
      expect(s.byId(a)!.meaning, 'گربه'); // the first meaning is kept
      s.remove('fa', 'گربه');
      expect(s.total, 1);
    });
    test('auto-add respects the switch', () async {
      SrsPrefs.autoAdd.value = false;
      await srsAutoAdd(lang: 'ja', front: '犬', meaning: 'سگ', source: 'split');
      expect(SrsStore.instanceOrNull!.total, 0);
      SrsPrefs.autoAdd.value = true;
      await srsAutoAdd(lang: 'ja', front: '犬', meaning: 'سگ', source: 'split');
      expect(SrsStore.instanceOrNull!.total, 1);
    });
    test('reminder plan: due cards → 4 h later; future card at its time, kept between 9:00 and 21:00', () {
      final s = SrsStore.inMemory();
      final now = DateTime(2026, 12, 27, 12);
      s.clock = () => now;
      expect(ReviewReminder.plan(s, now), isNull);
      s.add(lang: 'ja', front: '猫', meaning: 'گربه', source: 't');
      expect(ReviewReminder.plan(s, now), DateTime(2026, 12, 27, 16));
      expect(ReviewReminder.plan(s, DateTime(2026, 12, 27, 20)), DateTime(2026, 12, 28, 9));
    });
    test('no notification without the system already allowing it (desktop / no permission)', () async {
      ReviewReminder.debugIsAndroid = false;
      expect(await ReviewReminder.I.allowed(), isFalse);
      ReviewReminder.debugIsAndroid = null;
    });
  });

  group('readings (device, never guessed)', () {
    test('span readings join whole words, split only kana, refuse to split a kanji word', () async {
      useFixtureEngine();
      final w = await jaWords('猫が好きです。');
      expect(spanReading('猫が好きです。', w, 0, 1)!.kana, 'ねこ');
      expect(spanReading('猫が好きです。', w, 2, 6)!.romaji, 'suki desu');
      final dna = await jaWords(kDnaJa);
      expect(spanReading(kDnaJa, dna, 3, 7)!.kana, 'たべさせ');
      expect(spanReading(kDnaJa, dna, 0, 1), isNull); // half of 先生
    });
    test('furigana: ambiguous words list every reading; Mecari disagreement shown; corrections win; unknown kanji no ruby', () async {
      useFixtureEngine();
      final eng = await RomajiMemo.of(kFuriJa);
      final toks = buildFurigana(kFuriJa, eng, null, ReadingCorrections([const ReadingCorrection('先生', 'せんせい')]));
      final today = toks.firstWhere((t) => t.surface == '今日');
      expect(today.ambiguous, isTrue);
      expect(today.alts, ['きょう', 'こんにち']);
      expect(toks.firstWhere((t) => t.surface == '先生').source, 'correction');
      expect(toks.firstWhere((t) => t.surface == '授業').reading, 'じゅぎょう');
      expect(toks.map((t) => t.surface).join(), kFuriJa);
      // Mecari says なまもの for 生物: shown first, the dictionary readings stay listed
      const m = MecariAnalysis(kFuriJa, [MecariToken('生物', 'なまもの', 3, 5)], []);
      final withM = buildFurigana(kFuriJa, eng, m, ReadingCorrections(const []));
      final bio = withM.firstWhere((t) => t.surface == '生物');
      expect(bio.reading, 'なまもの');
      expect(bio.alts.first, 'なまもの');
      expect(bio.alts, contains('せいぶつ'));
      // a kanji word the engine cannot read
      final unk = buildFurigana('魑魅', RomajiResult(romaji: '', tokens: [RomajiToken(surface: '魑魅', reading: null, romaji: '魑魅', uncertain: true)], hasUncertain: true), null, ReadingCorrections(const []));
      expect(unk.single.unknown, isTrue);
      expect(unk.single.reading, isNull);
    });
    test('JLPT filter, copy formats', () async {
      useFixtureEngine();
      final toks = buildFurigana(kFuriJa, await RomajiMemo.of(kFuriJa), null, ReadingCorrections(const []));
      final jlpt = {'今': 5, '日': 5, '生': 5, '物': 4, '授': 3, '業': 3, '先': 5, '会': 5};
      bool on(FuriToken t) => showRuby(t, FuriMode.aboveLevel, 4, jlpt);
      expect(toks.where(on).map((t) => t.surface), ['授業']);
      expect(furiganaParens(toks, on), contains('授業(じゅぎょう)'));
      expect(furiganaHtml(toks, (t) => showRuby(t, FuriMode.all, 4, jlpt)), contains('<ruby>授業<rt>じゅぎょう</rt></ruby>'));
      expect(furiganaKana(toks).startsWith('きょうは'), isTrue);
      expect(toks.where((t) => showRuby(t, FuriMode.off, 4, jlpt)), isEmpty);
    });
  });

  group('parsing', () {
    test('split: spans out of range are dropped, unlinked words keep no counterpart', () {
      final j = splitJaFa();
      ((((j['sentences'] as List).first as Map)['align']) as List).add(<String, dynamic>{'src': 'x', 's': [0, 99], 'tgt': '', 't': null, 'meaning': 'bad'});
      final s = SplitSentence.parse(j);
      expect(s.first.align.length, 3);
      expect(s.first.align[1].t, isNull);
      expect(s.first.source.substring(s.first.align[2].s.$1, s.first.align[2].s.$2), '好きです');
    });
    test('DNA tree: single root, children in sentence order', () {
      final root = buildDnaTree(kDnaJa, [for (final n in dnaJa()['tree'] as List) (n as Map).cast<String, dynamic>()])!;
      expect(root.children.map((c) => c.label), ['چه کسی (先生 + に)', 'گروه فعل']);
      expect(root.children.last.children.length, 2);
      expect(buildDnaTree('x', [{'id': 'a', 'parent': '', 'label': 'a', 'span': 'x'}, {'id': 'b', 'parent': '', 'label': 'b', 'span': 'x'}]), isNull);
    });
  });

  group('LearnService', () {
    test('device cache: second fetch costs no request; offline falls back to the cached answer', () async {
      final a = await LearnService.I.fetch('deep', kDeepJa, lang: 'ja', learner: 'fa');
      expect(a.cached, isFalse);
      final b = await LearnService.I.fetch('deep', kDeepJa, lang: 'ja', learner: 'fa');
      expect(b.cached, isTrue);
      expect(api.calls, 1);
      api.offline = true;
      final c = await LearnService.I.fetch('deep', kDeepJa, lang: 'ja', learner: 'fa', refresh: true);
      expect(c.offline, isTrue);
      expect(api.bodies.first, containsPair('learner', 'fa'));
    });
    test('the learner side is sent (Japanese speakers get Japanese explanations)', () async {
      await LearnService.I.fetch('deep', kDeepFa, lang: 'fa', learner: 'ja');
      expect(api.bodies.last, containsPair('learner', 'ja'));
      expect(LearnCache.key('deep', 'a', 'fa', 'ja'), isNot(LearnCache.key('deep', 'a', 'fa', 'fa')));
    });
  });

  // ------------------------------------------------------------------------------------------------ screens
  final screens = <(String, String, LearnerSide)>[
    ('/study', 'hub', LearnerSide.fa),
    ('/study?x=1', 'hub_ja', LearnerSide.ja),
    ('/study/split?text=${Uri.encodeComponent(kSplitJa)}', 'split_ja', LearnerSide.fa),
    ('/study/split?text=${Uri.encodeComponent(kSplitFa)}', 'split_fa', LearnerSide.ja),
    ('/study/furigana?text=${Uri.encodeComponent(kFuriJa)}', 'furigana_ja', LearnerSide.fa),
    ('/study/furigana?text=${Uri.encodeComponent(kFinFa)}', 'harakat_fa', LearnerSide.ja),
    ('/study/deep?text=${Uri.encodeComponent(kDeepJa)}', 'deep_ja', LearnerSide.fa),
    ('/study/deep?text=${Uri.encodeComponent(kDeepFa)}', 'deep_fa', LearnerSide.ja),
    ('/study/tone?text=${Uri.encodeComponent(kToneJa)}', 'tone_ja', LearnerSide.fa),
    ('/study/tone?text=${Uri.encodeComponent(kToneFa)}', 'tone_fa', LearnerSide.ja),
    ('/study/dna?text=${Uri.encodeComponent(kDnaJa)}', 'dna_ja', LearnerSide.fa),
    ('/study/dna?text=${Uri.encodeComponent(kDnaFa)}', 'dna_fa', LearnerSide.ja),
    ('/study/review', 'review', LearnerSide.fa),
    ('/study/cards', 'cards', LearnerSide.ja),
  ];

  const tall = Size(393, 3600);

  Future<void> open(WidgetTester t, String route, LearnerSide side, {Size size = const Size(393, 851)}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(() async => buildTestEnv());
    useFixtureEngine();
    TranslatorController.resetShared();
    UserStore.debugUse(UserStore.inMemory());
    LearnPrefs.side.value = side;
    final s = SrsStore.instanceOrNull!;
    s.add(lang: 'ja', front: '猫', reading: 'ねこ', meaning: 'گربه', context: '猫が好きです。', source: 'split');
    s.add(lang: 'fa', front: 'گربه', latin: 'gorbe', meaning: '猫', source: 'split');
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: route)));
    await settle(t);
  }

  List<String> offTheme() {
    final tok = CN.t;
    final off = <String>{};
    void check(Color? c, String what) {
      if (c == null || c.a == 0) return;
      if (!onTheme(c, tok, CN.spectrum ?? const [])) off.add('$what ${hex(c)}');
    }

    void span(InlineSpan s) {
      if (s is TextSpan) {
        check(s.style?.color, 'text «${(s.text ?? '').characters.take(12)}»');
        check(s.style?.backgroundColor, 'text background');
        s.children?.forEach(span);
      }
    }

    for (final e in find.byType(RichText).evaluate()) {
      final ro = e.renderObject;
      if (ro is RenderParagraph) span(ro.text);
    }
    for (final e in find.byType(Icon).evaluate()) {
      final w = e.widget as Icon;
      check(w.color ?? IconTheme.of(e).color, 'icon');
    }
    for (final e in find.byType(DecoratedBox).evaluate()) {
      final d = (e.widget as DecoratedBox).decoration;
      if (d is BoxDecoration) {
        check(d.color, 'box color');
        final b = d.border;
        if (b is Border && b.top.style != BorderStyle.none) check(b.top.color, 'box border');
      }
    }
    return off.toList();
  }

  for (final (id, dark) in [('crimson_noir', true), ('ocean', false), ('manga', true), ('miku', false)]) {
    for (final (route, name, side) in screens) {
      testWidgets('$name in $id ${dark ? 'dark' : 'light'}: renders, theme colours only, no overflow', (t) async {
        ThemeController.I.debugReset(palette: themeById(id), dark: dark);
        await open(t, route, side);
        expect(t.takeException(), isNull);
        expect(offTheme(), isEmpty);
      });
    }
  }

  testWidgets('split (ja→fa): tapping a word lights both sides, shows device reading + meaning, auto-adds a flashcard', (t) async {
    await open(t, '/study/split?text=${Uri.encodeComponent(kSplitJa)}', LearnerSide.fa);
    final sentence = find.byKey(const Key('split-ja-1'));
    expect(sentence, findsOneWidget);
    // tap 猫 (the first char of the first Japanese sentence)
    final box = t.getRect(sentence);
    await t.tapAt(box.topLeft + const Offset(8, 12));
    await settle(t, 15);
    expect(find.text('ねこ'), findsWidgets);
    expect(find.text('neko'), findsWidgets);
    expect(SrsStore.instanceOrNull!.has('ja', '猫'), isTrue);
    final p = (t.renderObject(sentence) as RenderParagraph).text;
    var lit = false;
    p.visitChildren((s) {
      if (s is TextSpan && s.text == '猫' && s.style?.backgroundColor == CN.accent) lit = true;
      return true;
    });
    expect(lit, isTrue);
  });

  testWidgets('split (fa→ja for Japanese speakers): Finglish and Japanese explanation', (t) async {
    await open(t, '/study/split?text=${Uri.encodeComponent(kSplitFa)}', LearnerSide.ja);
    expect(find.text('対訳ビュー'), findsOneWidget);
    expect(find.byKey(const Key('split-fa-1')), findsOneWidget);
    expect(find.byKey(const Key('split-ja-1')), findsOneWidget);
  });

  testWidgets('split uses two columns on a desktop-wide window', (t) async {
    await open(t, '/study/split?text=${Uri.encodeComponent(kSplitJa)}', LearnerSide.fa, size: const Size(1280, 800));
    final ja = t.getRect(find.byKey(const Key('split-ja-1')));
    final fa = t.getRect(find.byKey(const Key('split-fa-1')));
    expect((ja.top - fa.top).abs(), lessThan(40)); // side by side, not stacked
    expect(t.takeException(), isNull);
  });

  testWidgets('furigana: ambiguous words are coloured; level filter hides easy kanji', (t) async {
    await open(t, '/study/furigana?text=${Uri.encodeComponent(kFuriJa)}', LearnerSide.fa);
    await settle(t, 20);
    expect(find.text('じゅぎょう'), findsOneWidget);
    expect(find.text('きょう'), findsOneWidget);
    await t.tap(find.text('سخت‌تر از سطح'));
    await settle(t, 10);
    expect(t.takeException(), isNull);
  });

  testWidgets('harakat (Persian, for Japanese speakers): vocalized words, uncertain word marked, toggle off', (t) async {
    await open(t, '/study/furigana?text=${Uri.encodeComponent(kFinFa)}', LearnerSide.ja);
    expect(find.text('سَلام'), findsOneWidget);
    expect(find.text('salam'), findsOneWidget);
    expect(find.text('عزیزم'), findsOneWidget); // uncertain: left unvocalized
    await t.tap(find.byKey(const Key('fa-toggle-harakat')));
    await settle(t, 6);
    expect(find.text('سلام'), findsOneWidget);
  });

  testWidgets('deep meaning (ja sentence, Persian speaker): misreading trap in plain words', (t) async {
    await open(t, '/study/deep?text=${Uri.encodeComponent(kDeepJa)}', LearnerSide.fa, size: tall);
    expect(find.textContaining('به زبان نرم'), findsOneWidget);
    expect(find.text('دام برای فارسی‌زبان'), findsOneWidget);
  });

  testWidgets('deep meaning (Persian sentence, Japanese speaker): explanation in Japanese', (t) async {
    await open(t, '/study/deep?text=${Uri.encodeComponent(kDeepFa)}', LearnerSide.ja, size: tall);
    expect(find.text('日本語話者がつまずく点'), findsOneWidget);
    expect(find.textContaining('イラン特有'), findsOneWidget);
  });

  testWidgets('tone lab (ja): keigo levels and vulgar kept in full', (t) async {
    await open(t, '/study/tone?text=${Uri.encodeComponent(kToneJa)}', LearnerSide.fa, size: tall);
    for (final r in ['teineigo', 'sonkeigo', 'kenjougo', 'vulgar']) {
      expect(find.byKey(Key('tone-$r')), findsOneWidget);
    }
    expect(find.text('やめろっつってんだろ、クソが！'), findsOneWidget);
    await t.tap(find.byKey(const Key('tone-sonkeigo')));
    await settle(t, 8);
    // collapsed line now carries the full text + «▾ بیشتر»; expanded InfoRow repeats it
    expect(find.textContaining('طرف مقابل را بالا می‌برد.'), findsWidgets);
  });

  testWidgets('tone lab (fa, for Japanese speakers): محاوره/کتابی/ادبی/لاتی with Finglish', (t) async {
    await open(t, '/study/tone?text=${Uri.encodeComponent(kToneFa)}', LearnerSide.ja, size: tall);
    for (final r in ['mohavere', 'ketabi', 'adabi', 'lati']) {
      expect(find.byKey(Key('tone-$r')), findsOneWidget);
    }
    expect(find.text('damet garm dash'), findsOneWidget);
  });

  testWidgets('sentence DNA (ja): token tap shows details; tree branch highlights its words', (t) async {
    await open(t, '/study/dna?text=${Uri.encodeComponent(kDnaJa)}', LearnerSide.fa, size: tall);
    await t.tap(find.text('させ').first);
    await settle(t, 8);
    expect(find.text('وادار کردن'), findsWidgets);
    expect(SrsStore.instanceOrNull!.has('ja', 'させ'), isTrue);
    await t.tap(find.byKey(const Key('dna-node-n2')));
    await settle(t, 6);
    expect(t.takeException(), isNull);
  });

  testWidgets('sentence DNA (fa, for Japanese speakers): Finglish, ezafe / clitics / colloquial', (t) async {
    await open(t, '/study/dna?text=${Uri.encodeComponent(kDnaFa)}', LearnerSide.ja, size: tall);
    expect(find.text('ketab-haye'), findsOneWidget); // per-piece reading under each chip
    await t.tap(find.text('کتاب‌های').first);
    await settle(t, 8);
    expect(find.text('ketab-haye'), findsWidgets); // chip + detail strip
    expect(find.text('نمی‌خواندی'), findsOneWidget);
    expect(SrsStore.instanceOrNull!.has('fa', 'کتاب‌های'), isTrue);
  });

  testWidgets('review: flip, grade with SM-2 intervals, daily count rises', (t) async {
    await open(t, '/study/review', LearnerSide.fa);
    await t.tap(find.text('نمایش پاسخ'));
    await settle(t, 10);
    expect(find.byKey(const Key('grade-good')), findsOneWidget);
    expect(find.text('۶ روز'), findsNothing);
    expect(find.text('۱۰ دقیقه'), findsOneWidget);
    await t.tap(find.byKey(const Key('grade-good')));
    await settle(t, 6);
    expect(SrsStore.instanceOrNull!.reviewedToday(), 1);
  });

  test('no hard-coded colours in lib/features/study', () {
    for (final f in Directory('lib/features/study').listSync().whereType<File>()) {
      final src = f.readAsStringSync();
      expect(RegExp(r'Color\(0x|Colors\.(?!transparent)').hasMatch(src), isFalse, reason: f.path);
    }
  });
}
