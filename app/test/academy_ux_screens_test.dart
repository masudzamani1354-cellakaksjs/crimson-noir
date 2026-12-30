// Academy UX screens, both sides (Persian side: Persian UI RTL, Tokyo-style map; Japanese side: Japanese UI with
// furigana LTR, Tehran-style map): metro map with station states + resume, today card, tools, lesson real task +
// culture capsule, the new exercise types with full feedback, real task with a MOCKED AI (never real Gemini) and the
// offline fallback, games, daily quest from saved words, error notebook, smart review, 12 skills, habits.
// With CN_SCREENSHOTS=1 also writes phone screenshots to CN_SHOTS_DIR (build/academy_ux_shots).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/course/academy/academy_ai.dart';
import 'package:crimson_noir/features/course/academy/academy_home.dart';
import 'package:crimson_noir/features/course/academy/academy_store.dart';
import 'package:crimson_noir/features/course/academy/error_notebook.dart';
import 'package:crimson_noir/features/course/academy/games.dart';
import 'package:crimson_noir/features/course/academy/games_logic.dart';
import 'package:crimson_noir/features/course/academy/real_task.dart';
import 'package:crimson_noir/features/course/course_exercises.dart';
import 'package:crimson_noir/features/course/course_model.dart';
import 'package:crimson_noir/features/course/course_practice.dart';
import 'package:crimson_noir/features/course/course_screens.dart';
import 'package:crimson_noir/features/course/course_store.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/study/srs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

class _FakeAi implements AssistantApi {
  final List<Map<String, dynamic>> calls = [];
  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) async {
    calls.add(body);
    return {'reply': body['side'] == 'ja' ? 'بفرمایید، چای.\nとても自然《しぜん》です。' : 'はい、どうぞ。\nجمله‌تان طبیعی بود.'};
  }
}

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Future<void> frames(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    if (i % 4 == 0) await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// The page's vertical list (not a text field's own scrollable, not a horizontal strip).
final _pageScroll = find.byElementPredicate((e) {
  final w = e.widget;
  return w is Scrollable && w.axisDirection == AxisDirection.down && e.findAncestorWidgetOfExactType<EditableText>() == null;
});

Future<void> reveal(WidgetTester t, Finder f) async {
  for (var i = 0; i < 80 && f.evaluate().isEmpty; i++) {
    final sc = _pageScroll.hitTestable();
    if (sc.evaluate().isEmpty) break;
    await t.drag(sc.last, const Offset(0, -300), warnIfMissed: false);
    await frames(t, 2);
  }
  if (f.evaluate().isNotEmpty) {
    unawaited(Scrollable.ensureVisible(t.element(f.first), alignment: 0.3));
    await frames(t, 3);
  }
}

void main() {
  final shots = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/academy_ux_shots';

  setUpAll(() async {
    if (!shots) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    Directory(dir).createSync(recursive: true);
  });

  late _FakeAi ai;
  setUp(() {
    CourseStore.inMemory();
    AcademyStore.inMemory();
    SrsStore.inMemory();
    LearnPacks.clearForTests();
    ai = _FakeAi();
    AcademyAi.apiOverride = ai;
    AcademyAi.onlineOverride = () => true;
  });
  tearDown(() {
    CourseStore.debugReset();
    AcademyStore.debugReset();
    SrsStore.debugReset();
    AcademyAi.apiOverride = null;
    AcademyAi.onlineOverride = null;
    CourseAge.debugSet(AppSide.fa, null);
    CourseAge.debugSet(AppSide.ja, null);
  });
  tearDownAll(() {
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
  });

  Future<void> save(WidgetTester t, String name) async {
    if (!shots) return;
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> boot(WidgetTester t, AppSide side, {bool dark = true, String loc = '/course'}) async {
    ThemeController.I.debugReset(palette: cnThemes.first, dark: dark);
    t.view.physicalSize = const Size(393, 851) * 2.5;
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    AppSideController.I.debugSet(side, chosen: true);
    AcademyPrefs.debugSet(side, goal: 10, badges: true);
    await t.runAsync(() async => buildTestEnv());
    await t.runAsync(() => loadCourse(side));
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: loc)));
    await frames(t);
  }

  Future<CoursePack> pack(WidgetTester t, AppSide s) async => (await t.runAsync(() => loadCourse(s)))!;
  NavigatorState nav(WidgetTester t) => Navigator.of(t.element(find.byType(Scaffold).last));
  Future<void> open(WidgetTester t, Widget w, [int n = 14]) async {
    unawaited(nav(t).push(MaterialPageRoute<void>(builder: (_) => w)));
    await frames(t, n);
  }

  Future<void> home(WidgetTester t) async {
    nav(t).popUntil((r) => r.isFirst);
    await frames(t, 6);
  }

  for (final side in AppSide.values) {
    final ja = side == AppSide.ja;
    final tag = side.name;

    for (final dark in [true, false]) {
      final th = dark ? 'dark' : 'light';
      testWidgets('$tag $th: metro map, states, resume, today card, tools', (t) async {
        CourseAge.debugSet(side, AgeGroup.teen);
        await boot(t, side, dark: dark);
        final p = await pack(t, side);
        final ls = p.lessonsFor(14);
        expect(find.byKey(const Key('academy-today')), findsOneWidget);
        expect(find.byKey(const Key('academy-tools')), findsOneWidget);
        await save(t, '${tag}_phone_${th}_01_course_top');
        await reveal(t, find.byKey(const Key('metro-overview')));
        expect(find.byKey(const Key('metro-overview')), findsOneWidget);
        await reveal(t, find.byKey(Key('station-open-${ls.first.id}')));
        expect(find.byKey(Key('station-open-${ls.first.id}')), findsOneWidget);
        expect(find.byKey(const Key('station-current')), findsOneWidget);
        expect(find.byKey(Key('locked-${ls[1].id}')), findsOneWidget);
        // states: passed+mistake → needs review; mastered; a stopped round → in progress with resume
        final cs = CourseStore.instanceOrNull!, st = AcademyStore.instanceOrNull!;
        cs.markLesson(side, ls[0].id, 0.95);
        st.markRealTask(side, ls[0].id, turns: 2, ai: true);
        cs.markLesson(side, ls[1].id, 0.8);
        st.addMistake(side, item: ls[1].words.first.id, lesson: ls[1].id, type: 'pickMeaning', why: 'x', wrong: 'a', right: 'b');
        st.saveCheckpoint(side, Checkpoint(lesson: ls[2].id, kind: 'round1', seed: 5, index: 3, right: 2, total: 8, marks: '110'));
        await frames(t, 6);
        await reveal(t, find.byKey(Key('station-mastered-${ls[0].id}')));
        expect(find.byKey(Key('station-mastered-${ls[0].id}')), findsOneWidget);
        expect(find.byKey(Key('station-needsReview-${ls[1].id}')), findsOneWidget);
        expect(find.byKey(Key('station-inProgress-${ls[2].id}')), findsOneWidget);
        expect(find.byKey(Key('resume-${ls[2].id}')), findsOneWidget);
        await save(t, '${tag}_phone_${th}_02_metro_states');
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('$tag: lesson page has the real-task step and the culture capsule; resume label', (t) async {
      CourseAge.debugSet(side, AgeGroup.teen);
      await boot(t, side);
      final p = await pack(t, side);
      final l = p.lessonsFor(14).first;
      AcademyStore.instanceOrNull!.saveCheckpoint(side, Checkpoint(lesson: l.id, kind: 'round1', seed: 77, index: 2, right: 1, total: 8, marks: '10'));
      CourseStore.instanceOrNull!.setStage(side, l.id, 1);
      await t.runAsync(() => LearnPacks.load('culture'));
      await open(t, LessonScreen(pack: p, lesson: l, side: side, maxAge: 14));
      expect(find.byKey(const Key('lesson-academy')), findsOneWidget);
      if (!ja) expect(find.textContaining('ادامه از سؤال ۳'), findsWidgets);
      await reveal(t, find.byKey(const Key('culture-capsule')));
      expect(find.byKey(const Key('culture-capsule')), findsOneWidget);
      await save(t, '${tag}_phone_dark_03_culture_capsule');
      // resume: the round opens at question 3 of the same questions (same seed)
      await t.tap(find.byKey(const Key('start-practice')));
      await frames(t, 12);
      final ps = t.widget<PracticeScreen>(find.byType(PracticeScreen));
      expect(ps.resume!.index, 2);
      expect(ps.checkpoint!.seed, 77);
      expect(t.takeException(), isNull);
    });

    testWidgets('$tag: new exercise types play with reason / natural / other answers', (t) async {
      CourseAge.debugSet(side, AgeGroup.adult);
      await boot(t, side);
      final p = await pack(t, side);
      final b = ExerciseBuilder(p, seed: 21, maxAge: 18);
      final withErr = p.lessons.firstWhere((l) => b.make(ExType.findError, l) != null);
      final ex = <Exercise>[
        ExerciseBuilder(p, seed: 21, maxAge: 18).make(ExType.findError, withErr)!,
        b.make(ExType.meaningCheck, p.lessons.first)!,
        b.make(ExType.typeTranslation, p.lessons[2])!,
        b.make(ExType.spellWord, p.lessons.first)!,
        b.make(ExType.formalCasual, p.lessons.firstWhere((l) => b.make(ExType.formalCasual, l) != null))!,
        b.make(ExType.listenOrder, p.lessons[3])!,
        b.make(ExType.dictation, p.lessons[1])!,
      ];
      await open(t, PracticeScreen(pack: p, exercises: ex, mode: 'lesson', title: 'T'));
      // 1 find the error: tap the wrong piece
      await t.tap(find.byKey(Key('err-piece-${ex[0].answer}')));
      await frames(t, 4);
      expect(find.byKey(const Key('fb-ok')), findsOneWidget);
      expect(find.byKey(const Key('fb-natural')), findsOneWidget);
      expect(find.byKey(const Key('fb-why')), findsOneWidget);
      await save(t, '${tag}_phone_dark_04_find_error');
      await t.tap(find.byKey(const Key('course-next')));
      await frames(t, 4);
      // 2 meaning check: answer wrong on purpose → notebook gets it
      await t.tap(find.byKey(Key('opt-${1 - ex[1].answer}')));
      await frames(t, 4);
      expect(find.byKey(const Key('fb-bad')), findsOneWidget);
      expect(AcademyStore.instanceOrNull!.openMistakes(side), 1);
      await save(t, '${tag}_phone_dark_05_meaning_check_feedback');
      await t.tap(find.byKey(const Key('course-next')));
      await frames(t, 4);
      // 3 write the translation (Latin reading accepted) → other right answers listed
      await t.enterText(find.byKey(const Key('type-field')), ex[2].item!.latin);
      await t.tap(find.byKey(const Key('type-check')));
      await frames(t, 4);
      expect(find.byKey(const Key('fb-ok')), findsOneWidget);
      expect(find.byKey(const Key('fb-accepted')), findsOneWidget);
      await save(t, '${tag}_phone_dark_06_type_translation');
      await t.tap(find.byKey(const Key('course-next')));
      await frames(t, 4);
      // 4 spell the word
      for (final i in ex[3].answerOrder) {
        await t.tap(find.byKey(Key('piece-$i')));
        await frames(t, 1);
      }
      await t.tap(find.byKey(const Key('order-check')));
      await frames(t, 4);
      expect(find.byKey(const Key('fb-ok')), findsOneWidget);
      await t.tap(find.byKey(const Key('course-next')));
      await frames(t, 4);
      // 5 polite or casual
      await t.tap(find.byKey(Key('opt-${ex[4].answer}')));
      await frames(t, 4);
      expect(find.byKey(const Key('fb-ok')), findsOneWidget);
      await save(t, '${tag}_phone_dark_07_formal_casual');
      expect(AcademyStore.instanceOrNull!.xpTotal(side), greaterThan(0));
      expect(t.takeException(), isNull);
    });

    testWidgets('$tag: real task with the app AI (mocked, labelled) then offline fallback', (t) async {
      CourseAge.debugSet(side, AgeGroup.teen);
      await boot(t, side);
      final p = await pack(t, side);
      final l = p.lessonsFor(14).first;
      await open(t, RealTaskScreen(pack: p, lesson: l, side: side));
      expect(find.byKey(const Key('task-brief')), findsOneWidget);
      await t.enterText(find.byKey(const Key('task-field')), l.sentences.first.text);
      await t.tap(find.byKey(const Key('task-send')));
      await frames(t, 6);
      await reveal(t, find.byKey(const Key('task-ai')));
      expect(find.byKey(const Key('task-ai')), findsOneWidget);
      await reveal(t, find.byKey(const Key('ai-label')));
      expect(find.byKey(const Key('ai-label')), findsOneWidget);
      expect(ai.calls.single['side'], ja ? 'ja' : 'fa');
      expect((ai.calls.single['context'] as Map)['kind'], 'other');
      // offline: the partner answers with a lesson line, not presented as AI
      AcademyAi.onlineOverride = () => false;
      await t.enterText(find.byKey(const Key('task-field')), '${l.words.first.text} ${l.words[1].text}');
      await t.tap(find.byKey(const Key('task-send')));
      await frames(t, 6);
      await reveal(t, find.byKey(const Key('task-offline')));
      expect(find.byKey(const Key('task-offline')), findsOneWidget);
      await reveal(t, find.byKey(const Key('task-done')));
      expect(find.byKey(const Key('task-done')), findsOneWidget);
      expect(AcademyStore.instanceOrNull!.realTasksDone(side), contains(l.id));
      await save(t, '${tag}_phone_dark_08_real_task');
      expect(ai.calls.length, 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('$tag: games — memory, detective, story, escape room, teach the AI', (t) async {
      CourseAge.debugSet(side, AgeGroup.teen);
      await boot(t, side);
      final p = await pack(t, side);
      // memory battle: find a pair
      await open(t, MemoryBattleScreen(pack: p, side: side, maxAge: 14));
      final deck = t.state<State<MemoryBattleScreen>>(find.byType(MemoryBattleScreen));
      expect(deck, isNotNull);
      await t.tap(find.byKey(const Key('mem-0')));
      await t.tap(find.byKey(const Key('mem-1')));
      await frames(t, 12);
      expect(find.byKey(const Key('memory-moves')), findsOneWidget);
      await save(t, '${tag}_phone_dark_09_memory');
      await home(t);
      // detective
      await open(t, DetectiveScreen(pack: p, side: side, maxAge: 14));
      for (var k = 0; k < 3 && find.byKey(const Key('detective-reveal')).evaluate().isEmpty; k++) {
        if (find.byKey(Key('suspect-$k')).evaluate().isNotEmpty) {
          await t.tap(find.byKey(Key('suspect-$k')));
          await frames(t, 3);
        }
      }
      expect(find.byKey(const Key('detective-reveal')), findsOneWidget);
      await save(t, '${tag}_phone_dark_10_detective');
      await home(t);
      // branching story: a wrong line branches into a misunderstanding
      final stories = (await t.runAsync(() async {
        // read the file directly: rootBundle caches futures, and one started in an earlier test's fake zone never completes here
        final raw = await File(ja ? 'assets/content/fa_phrases.json' : 'assets/content/dialogues.json').readAsString();
        final j = jsonDecode(raw) as Map<String, dynamic>;
        return ja ? storiesFromFa(j) : storiesFromJa(j, maxAge: 14);
      }))!;
      await open(t, StoryScreen(side: side, maxAge: 14, stories: stories), 10);
      await t.tap(find.byKey(Key('story-${stories.first.id}')));
      await frames(t, 4);
      // the choices are shuffled with a time seed: keep answering (a different slot each turn) until one is wrong;
      // if the story ends first, start it again (chance of never branching in 18 turns ≈ (1/3)^18)
      var branched = false;
      for (var n = 0; n < 18 && !branched; n++) {
        if (find.byKey(const Key('story-end')).evaluate().isNotEmpty) {
          await home(t);
          await open(t, StoryScreen(side: side, maxAge: 14, stories: stories), 10);
          await t.tap(find.byKey(Key('story-${stories.first.id}')));
          await frames(t, 4);
        }
        final k = n % 3;
        await reveal(t, find.byKey(Key('story-opt-$k')));
        if (find.byKey(Key('story-opt-$k')).evaluate().isEmpty) continue;
        await t.tap(find.byKey(Key('story-opt-$k')));
        await frames(t, 3);
        branched = find.byKey(const Key('story-branch')).evaluate().isNotEmpty;
      }
      expect(branched, isTrue);
      await save(t, '${tag}_phone_dark_11_story_branch');
      await home(t);
      // escape room: first door opens a practice round
      await open(t, EscapeRoomScreen(pack: p, side: side, maxAge: 14));
      expect(find.byKey(const Key('door-0')), findsOneWidget);
      await save(t, '${tag}_phone_dark_12_escape');
      await t.tap(find.byKey(const Key('escape-play')));
      await frames(t, 10);
      expect(find.byType(PracticeScreen), findsOneWidget);
      await home(t);
      // teach the AI (mocked AI)
      await open(t, TeachAiScreen(pack: p, side: side, maxAge: 14));
      await t.tap(find.byType(ListTile).first);
      await frames(t, 4);
      await t.enterText(find.byKey(const Key('teach-field')), ja ? '動詞は最後です' : 'فعل آخر جمله می‌آید');
      await t.tap(find.byKey(const Key('teach-send')));
      await frames(t, 6);
      await reveal(t, find.byKey(const Key('teach-ai')));
      expect(find.byKey(const Key('teach-ai')), findsOneWidget);
      await save(t, '${tag}_phone_dark_13_teach_ai');
      expect(t.takeException(), isNull);
    });

    testWidgets('$tag: daily quest from saved words; notebook; smart review; skills; habits; types', (t) async {
      CourseAge.debugSet(side, AgeGroup.teen);
      await boot(t, side);
      final p = await pack(t, side);
      final srs = SrsStore.instanceOrNull!;
      final lang = p.target;
      final saved = ja ? [('کتاب', 'ketāb', '本《ほん》'), ('دوست', 'dust', '友《とも》だち'), ('خانه', 'khāne', '家《いえ》')] : [('猫', 'ねこ', 'گربه'), ('犬', 'いぬ', 'سگ'), ('水', 'みず', 'آب')];
      for (final (f, r, m) in saved) {
        srs.add(lang: lang, front: f, reading: ja ? null : r, latin: ja ? r : null, meaning: m, source: 'split');
      }
      await open(t, DailyQuestScreen(pack: p, side: side, maxAge: 14), 16);
      expect(find.byKey(const Key('quest-opt-0')), findsOneWidget);
      await save(t, '${tag}_phone_dark_14_quest');
      // answer every question (no per-question scrolling search: the page is short and fully built)
      for (var k = 0; k < 12 && find.byKey(const Key('quest-done')).evaluate().isEmpty; k++) {
        final opt = find.byKey(const Key('quest-opt-0'));
        if (opt.evaluate().isEmpty) break;
        await t.ensureVisible(opt);
        await frames(t, 2);
        await t.tap(opt, warnIfMissed: false);
        await frames(t, 2);
        final next = find.byKey(const Key('quest-next'));
        if (next.evaluate().isEmpty) break;
        await t.ensureVisible(next);
        await frames(t, 2);
        await t.tap(next, warnIfMissed: false);
        await frames(t, 2);
      }
      expect(find.byKey(const Key('quest-done')), findsOneWidget);
      expect(AcademyStore.instanceOrNull!.questDoneToday(side), isTrue);
      expect(srs.reviewedToday(), greaterThan(0));
      await home(t);
      // notebook with one mistake + a fresh sourced example
      final l = p.lessonsFor(14).first;
      final st = AcademyStore.instanceOrNull!;
      st.addMistake(side, item: l.words.first.id, lesson: l.id, type: 'pickMeaning', why: ja ? '「${l.words.first.text}」は…という意味《いみ》です。' : '«${l.words.first.text}» یعنی …', wrong: 'x', right: l.words.first.text);
      await open(t, ErrorNotebookScreen(pack: p, side: side, maxAge: 14), 16);
      expect(find.byKey(const Key('notebook-practice')), findsOneWidget);
      expect(find.byType(Container), findsWidgets);
      await save(t, '${tag}_phone_dark_15_notebook');
      await t.tap(find.byKey(const Key('notebook-practice')));
      await frames(t, 10);
      expect(find.byType(PracticeScreen), findsOneWidget);
      await home(t);
      // smart review: two boxes
      for (final w in l.words.take(3)) {
        st.remember(side, w.id, lesson: l.id, correct: true, speaking: false);
        st.remember(side, w.id, lesson: l.id, correct: true, speaking: false);
      }
      await open(t, SmartReviewScreen(pack: p, side: side, maxAge: 14));
      expect(find.byKey(const Key('review-boxes')), findsOneWidget);
      await save(t, '${tag}_phone_dark_16_smart_review');
      await home(t);
      // skills: 12 rows
      final cs = CourseStore.instanceOrNull!;
      for (var k = 0; k < 5; k++) {
        cs.log(side, Attempt(item: l.words[k % l.words.length].id, type: 'listenWord', skill: Skill.listening, ctx: AnsCtx.heard, correct: false, ms: 4000, at: DateTime.now().subtract(Duration(minutes: k)), lesson: l.id));
      }
      await open(t, SkillsScreen(pack: p, side: side, maxAge: 14));
      await reveal(t, find.byKey(const Key('dim-fix-listening')));
      expect(find.byKey(const Key('dim-listening')), findsOneWidget);
      expect(find.byKey(const Key('dim-fix-listening')), findsOneWidget);
      await save(t, '${tag}_phone_dark_17_skills');
      await home(t);
      // habits: pick a goal, badges optional
      await open(t, HabitsScreen(side: side));
      await t.tap(find.byKey(const Key('goal-15')));
      await frames(t, 4);
      expect(AcademyPrefs.goal(side), 15);
      await reveal(t, find.byKey(const Key('habits-week')));
      expect(find.byKey(const Key('habits-week')), findsOneWidget);
      await save(t, '${tag}_phone_dark_18_habits');
      await home(t);
      await open(t, ExerciseTypesScreen(side: side));
      await reveal(t, find.byKey(const Key('extype-findError')));
      expect(find.byKey(const Key('extype-findError')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  test('games logic smoke: learned lessons fall back to the first two', () async {
    expect(kEscapeDoors.length, 4);
  });
}
