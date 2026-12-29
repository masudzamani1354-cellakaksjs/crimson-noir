// Academy UX (academy-ux-1229), pure logic, both sides: the 27 exercise types built only from lesson items (and
// sourced idioms), register cues (never guessed), station states, the device store (checkpoints, error notebook,
// two-box memory, points once), answer hooks, feedback (why / natural / other answers), 12 dimensions with causes,
// games, the daily quest, the real-task helpers, culture capsule choice, the AI request (no network).
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/course/academy/academy_ai.dart';
import 'package:crimson_noir/features/course/academy/academy_home.dart' show reviewExercises, dimensionPractice;
import 'package:crimson_noir/features/course/academy/academy_hooks.dart';
import 'package:crimson_noir/features/course/academy/academy_rules.dart';
import 'package:crimson_noir/features/course/academy/academy_store.dart';
import 'package:crimson_noir/features/course/academy/error_notebook.dart' show notebookPractice;
import 'package:crimson_noir/features/course/academy/examples.dart';
import 'package:crimson_noir/features/course/academy/feedback.dart';
import 'package:crimson_noir/features/course/academy/games_logic.dart';
import 'package:crimson_noir/features/course/academy/idioms.dart';
import 'package:crimson_noir/features/course/academy/lesson_screen_extras.dart' show pickCultureTopic;
import 'package:crimson_noir/features/course/academy/lesson_states.dart';
import 'package:crimson_noir/features/course/academy/real_task.dart';
import 'package:crimson_noir/features/course/academy/register_cues.dart';
import 'package:crimson_noir/features/course/course_exercises.dart';
import 'package:crimson_noir/features/course/course_model.dart';
import 'package:crimson_noir/features/course/course_progress.dart';
import 'package:crimson_noir/features/course/course_store.dart';
import 'package:crimson_noir/features/slang/slang_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String f) => jsonDecode(File('assets/content/$f').readAsStringSync()) as Map<String, dynamic>;
CoursePack _load(String n) => CoursePack(_json('course_$n.json'));

const _newTypes = [
  ExType.dictation, ExType.shadowing, ExType.pronLab, ExType.typeTranslation, ExType.formalCasual, ExType.idiom,
  ExType.listenOrder, ExType.meaningCheck, ExType.spellWord, ExType.dialogueOrder, ExType.findError,
];

void main() {
  final ja = _load('ja'), fa = _load('fa');
  final idiomsJa = idiomsFrom(SlangPack.parse(File('assets/content/kinaye_ja.json').readAsStringSync()).entries, maxAge: 18, jaSide: false);
  final idiomsFa = idiomsFrom(SlangPack.parse(File('assets/content/kinaye_fa.json').readAsStringSync()).entries, maxAge: 18, jaSide: true);

  test('27 exercise types, each with a plain name on both sides', () {
    expect(ExType.values.length, greaterThanOrEqualTo(27));
    for (final t in ExType.values) {
      expect(exTypeName(t, fa: true), isNotEmpty);
      expect(exTypeName(t, fa: false), isNotEmpty);
    }
    expect(exTypeName(ExType.findError, fa: false), contains('まちがい'));
  });

  test('new types: built only from the lesson (idiom from sourced packs), valid answers, every type somewhere', () {
    for (final (p, ids) in [(ja, idiomsJa), (fa, idiomsFa)]) {
      final made = <ExType, int>{};
      for (final l in p.lessonsFor(18)) {
        final own = {for (final it in l.items) it.id};
        for (final t in _newTypes) {
          for (var seed = 1; seed <= 3; seed++) {
            final e = ExerciseBuilder(p, seed: seed, maxAge: 18, idioms: ids).make(t, l);
            if (e == null) continue;
            made[t] = (made[t] ?? 0) + 1;
            if (e.item != null) expect(own.contains(e.item!.id), isTrue, reason: '${l.id} $t');
            if (e.options.isNotEmpty) {
              expect(e.options.toSet().length, e.options.length, reason: '${l.id} $t ${e.options}');
              expect(e.answer, inInclusiveRange(0, e.options.length - 1));
            }
            if (e.pieces.isNotEmpty) {
              final built = [for (final i in e.answerOrder) e.pieces[i]];
              switch (t) {
                case ExType.listenOrder:
                  expect(built.join().replaceAll(' ', ''), e.item!.chunks().join().replaceAll(' ', ''));
                case ExType.spellWord:
                  expect(built.join(), e.expected);
                  if (p.ja) expect(built.join(), e.item!.kana); // Japanese: the recorded reading, never guessed
                case ExType.dialogueOrder:
                  expect(built, [for (final d in l.dialogue) d['t'] as String].where(built.contains).toList());
                default:
                  break;
              }
            }
            if (t == ExType.findError) {
              final wrongTok = l.errors.map((x) => ((x['wrong'] as Map)['t'] as String)).toList();
              expect(wrongTok.any((w) => w.contains(e.options[e.answer])), isTrue);
              expect(e.explain, isNotEmpty);
            }
            if (t == ExType.idiom) {
              expect(ids.any((q) => q.id == e.idiom!.id), isTrue);
              expect(e.idiom!.meaning, e.options[e.answer]);
            }
            if (t == ExType.dictation || t == ExType.typeTranslation) expect(e.accepted, contains(e.item!.text));
          }
        }
      }
      for (final t in _newTypes) {
        expect(made[t] ?? 0, greaterThan(0), reason: '${p.target} $t never made');
      }
      // ignore: avoid_print
      print('course_${p.target} new types made (3 seeds): ${{for (final e in made.entries) e.key.name: e.value}}');
    }
  });

  test('practice rounds now carry the new types; exams still from the lesson only', () {
    for (final p in [ja, fa]) {
      final types = <ExType>{};
      for (final l in p.lessonsFor(18)) {
        final b = ExerciseBuilder(p, seed: 11, maxAge: 18, idioms: p.ja ? idiomsJa : idiomsFa);
        for (var r = 1; r <= 3; r++) {
          types.addAll(b.practiceRound(l, r).map((e) => e.type));
        }
        final exam = b.lessonExam(l);
        expect(exam.length, greaterThanOrEqualTo(8));
      }
      expect(types.length, greaterThanOrEqualTo(24), reason: '${p.target}: ${types.map((t) => t.name)}');
    }
  });

  test('register cues: only certain lines; Japanese です／ます → polite, plain だ / ない → casual; Persian written vs spoken', () {
    var jp = 0, jc = 0, fp = 0;
    for (final l in ja.lessons) {
      for (final s in l.sentences) {
        final c = registerOf(s);
        if (c == null) continue;
        final last = [for (final t in s.tokens) if (t is List && !RegExp(r'^[。、！？「」…〜.,!?]+$').hasMatch('${t[0]}')) '${t[0]}'];
        if (c.register == Register.polite) {
          jp++;
          expect(last.any((x) => RegExp(r'(です|ます|ました|ません|でした|ましょう|ください|ございます|いたします)$').hasMatch(x)), isTrue, reason: s.text);
        } else {
          jc++;
        }
        expect(c.basisFa, isNotEmpty);
      }
    }
    for (final l in fa.lessons) {
      for (final s in l.sentences) {
        final c = registerOf(s);
        if (c == null) continue;
        if (c.register == Register.polite) fp++;
        expect(c.basisJa, isNotEmpty);
      }
    }
    expect(jp, greaterThan(50));
    expect(jc, greaterThan(3));
    expect(fp, greaterThan(10));
    // greetings are not judged
    final greet = ja.lessons.expand((l) => l.sentences).where((s) => s.text == 'こんにちは。');
    for (final g in greet) {
      expect(registerOf(g), isNull);
    }
  });

  test('station states', () {
    expect(stationState(open: false, stage: 3, hasCheckpoint: true, best: null), StationState.locked);
    expect(stationState(open: true, stage: 0, hasCheckpoint: false, best: null), StationState.open);
    expect(stationState(open: true, stage: 0, hasCheckpoint: true, best: null), StationState.inProgress);
    expect(stationState(open: true, stage: 2, hasCheckpoint: false, best: null), StationState.inProgress);
    expect(stationState(open: true, stage: 5, hasCheckpoint: false, best: 0.75), StationState.done);
    expect(stationState(open: true, stage: 5, hasCheckpoint: false, best: 0.95, realTaskDone: true), StationState.mastered);
    expect(stationState(open: true, stage: 5, hasCheckpoint: false, best: 0.95, realTaskDone: true, openMistakes: 1), StationState.needsReview);
    expect(stationState(open: true, stage: 5, hasCheckpoint: false, best: 0.8, dueItems: 2), StationState.needsReview);
    expect(stationCode(tokyoStyle: true, lineIndex: 0, lineId: 'N5', stationNo: 3), 'N5-03');
    expect(stationCode(tokyoStyle: false, lineIndex: 1, lineId: 'A2', stationNo: 12), '2-12');
    for (final s in StationState.values) {
      expect(stationLabel(s, fa: true), isNotEmpty);
      expect(stationLabel(s, fa: false), isNotEmpty);
    }
  });

  group('store', () {
    late AcademyStore st;
    var now = DateTime(2026, 12, 29, 10);
    setUp(() {
      st = AcademyStore.inMemory()..clock = () => now;
    });
    tearDown(AcademyStore.debugReset);

    test('checkpoints: saved per lesson + kind, with marks; cleared', () {
      st.saveCheckpoint(AppSide.fa, const Checkpoint(lesson: 'ja01', kind: 'round2', seed: 42, index: 3, right: 2, total: 9, marks: '101'));
      expect(st.checkpoint(AppSide.fa, 'ja01', 'round2')!.seed, 42);
      expect(st.checkpoint(AppSide.fa, 'ja01', 'round2')!.marks, '101');
      expect(st.checkpoint(AppSide.ja, 'ja01', 'round2'), isNull); // sides separate
      expect(st.checkpoints(AppSide.fa).keys, ['ja01']);
      st.clearCheckpoint(AppSide.fa, 'ja01', 'round2');
      expect(st.checkpoint(AppSide.fa, 'ja01', 'round2'), isNull);
    });

    test('mistakes: reason kept, repeat raises count, two wins = fixed, never auto-deleted', () {
      st.addMistake(AppSide.fa, item: 'ja01.w0', lesson: 'ja01', type: 'pickMeaning', why: 'x', wrong: 'a', right: 'b');
      st.addMistake(AppSide.fa, item: 'ja01.w0', lesson: 'ja01', type: 'pickMeaning', why: 'y', wrong: 'c', right: 'b');
      expect(st.mistakes(AppSide.fa).single.count, 2);
      expect(st.mistakes(AppSide.fa).single.why, 'y');
      expect(st.winItem(AppSide.fa, 'ja01.w0'), 0);
      expect(st.winItem(AppSide.fa, 'ja01.w0'), 1);
      expect(st.openMistakes(AppSide.fa), 0);
      expect(st.mistakes(AppSide.fa, open: false, fixed: true).single.resolved, isTrue);
    });

    test('two boxes: recognised vs said aloud; wrong → box 0 due in 10 minutes', () {
      st.remember(AppSide.fa, 'i1', correct: true, speaking: false);
      st.remember(AppSide.fa, 'i1', correct: true, speaking: false);
      expect(st.memory(AppSide.fa, 'i1')!.knowsInTest, isTrue);
      expect(st.memory(AppSide.fa, 'i1')!.canUse, isFalse);
      expect(st.dueUse(AppSide.fa).map((m) => m.item), contains('i1')); // known in tests, never said → due to say
      st.remember(AppSide.fa, 'i1', correct: true, speaking: true);
      st.remember(AppSide.fa, 'i1', correct: true, speaking: true);
      expect(st.memory(AppSide.fa, 'i1')!.canUse, isTrue);
      st.remember(AppSide.fa, 'i1', correct: false, speaking: false);
      expect(st.memory(AppSide.fa, 'i1')!.testBox, 0);
      expect(st.dueTest(AppSide.fa), isEmpty);
      now = now.add(const Duration(minutes: 11));
      expect(st.dueTest(AppSide.fa).single.item, 'i1');
    });

    test('points: each reason pays once; week windows', () {
      expect(st.addXp(AppSide.fa, 5, 'a'), 5);
      expect(st.addXp(AppSide.fa, 5, 'a'), 0);
      expect(st.xpTotal(AppSide.fa), 5);
      final (tf, tt, lf, lt) = weekWindows(DateTime(2026, 12, 29, 15));
      expect(tt.difference(tf).inDays, 6);
      expect(tf.difference(lt).inDays, 1);
      expect(lt.difference(lf).inDays, 6);
      expect(st.xpBetween(AppSide.fa, tf, tt), 5);
      expect(st.xpBetween(AppSide.fa, lf, lt), 0);
    });

    test('games keep your own best only', () {
      expect(st.saveGame(AppSide.fa, 'memory', 20, higherIsBetter: false), isTrue);
      expect(st.saveGame(AppSide.fa, 'memory', 25, higherIsBetter: false), isFalse);
      expect(st.game(AppSide.fa, 'memory')!.best, 20);
      expect(st.game(AppSide.fa, 'memory')!.last, 25);
    });

    test('hooks: wrong → notebook with reason; right → memory + points once a day; skip changes nothing', () {
      final l = ja.lessons.first;
      final e = ExerciseBuilder(ja, seed: 3, maxAge: 18).make(ExType.pickMeaning, l)!;
      final wrong = e.options[(e.answer + 1) % e.options.length];
      AcademyHooks.onAnswer(AppSide.fa, ja, e, false, picked: wrong);
      final m = st.mistakes(AppSide.fa).single;
      expect(m.why, isNotEmpty);
      expect(m.wrong, wrong);
      expect(AcademyHooks.onAnswer(AppSide.fa, ja, e, true), greaterThan(0));
      // the second right answer fixes the notebook entry (+3); after that the same item + type + day pays nothing
      expect(AcademyHooks.onAnswer(AppSide.fa, ja, e, true), Xp.mistakeFixed);
      expect(st.openMistakes(AppSide.fa), 0);
      expect(AcademyHooks.onAnswer(AppSide.fa, ja, e, true), 0);
      final before = st.memory(AppSide.fa, e.item!.id)!.seen;
      AcademyHooks.onAnswer(AppSide.fa, ja, e, true, skipped: true);
      AcademyHooks.onAnswer(AppSide.fa, ja, e, true, mode: 'placement');
      expect(st.memory(AppSide.fa, e.item!.id)!.seen, before);
    });
  });

  test('feedback: why + chosen meaning, natural version for mistakes, other right answers for typing', () {
    final l = ja.lessons.first;
    final b = ExerciseBuilder(ja, seed: 5, maxAge: 18);
    final pm = b.make(ExType.pickMeaning, l)!;
    final wrong = pm.options[(pm.answer + 1) % pm.options.length];
    final f = feedbackFor(pm, ok: false, picked: wrong, pack: ja);
    expect(f.why.length, greaterThanOrEqualTo(2));
    final fe = [for (final x in ja.lessons) ExerciseBuilder(ja, seed: 6, maxAge: 18).make(ExType.findError, x)].whereType<Exercise>().first;
    final ff = feedbackFor(fe, ok: false, picked: fe.options[(fe.answer + 1) % fe.options.length], pack: ja);
    expect(ff.natural, isNotNull);
    expect(ff.why, isNotEmpty);
    final tr = b.make(ExType.typeReading, l)!;
    final ft = feedbackFor(tr, ok: true, picked: tr.item!.latin, pack: ja);
    expect(ft.accepted, isNotEmpty);
    expect(ft.natural, tr.item!.text); // typed in romaji → the Japanese way of writing it
    // Japanese side: explanation in Japanese
    final pf = ExerciseBuilder(fa, seed: 5, maxAge: 18).make(ExType.pickMeaning, fa.lessons.first)!;
    expect(feedbackFor(pf, ok: true, pack: fa).why.first, contains('意味'));
  });

  test('12 dimensions: scores, weak only with enough answers, causes', () {
    final t0 = DateTime(2026, 12, 20);
    Attempt a(String item, String type, AnsCtx ctx, bool ok, int min, {String? pattern}) =>
        Attempt(item: item, type: type, skill: Skill.vocab, ctx: ctx, correct: ok, ms: 3000, at: t0.add(Duration(minutes: min)), pattern: pattern);
    final log = <Attempt>[
      for (var i = 0; i < 4; i++) a('w$i', 'pickMeaning', AnsCtx.read, true, i),
      for (var i = 0; i < 4; i++) a('w$i', 'listenWord', AnsCtx.heard, false, 10 + i),
      for (var i = 0; i < 3; i++) a('s$i', 'fillBlank', AnsCtx.read, false, 20 + i, pattern: 'ja05'),
      a('s9', 'spotError', AnsCtx.read, false, 30, pattern: 'ja05'),
    ];
    final d = {for (final s in dimensionScores(log, now: t0.add(const Duration(hours: 1)))) s.dim: s};
    expect(d.length, 12);
    expect(d[Dim.listening]!.weak, isTrue);
    expect(d[Dim.listening]!.cause, DimCause.earOnly);
    expect(d[Dim.grammar]!.weak, isTrue);
    expect(d[Dim.grammar]!.cause, DimCause.rule);
    expect(d[Dim.vocab]!.weak, isFalse);
    expect(d[Dim.idioms]!.measured, isFalse);
    for (final c in DimCause.values) {
      expect(causeText(c, Dim.vocab, fa: true), isNotEmpty);
      expect(causeText(c, Dim.vocab, fa: false), isNotEmpty);
    }
    // a mini-course uses that dimension's types, missed items first, other items in the re-test
    final ws = ja.lessons.first.words;
    final score = DimScore(Dim.vocab, 0, 6, cause: DimCause.notLearned, items: [ws[0].id, ws[1].id]);
    final pr = dimensionPractice(ja, score, seed: 3, maxAge: 18, stage: 0);
    expect(pr, isNotEmpty);
    expect(pr.every((e) => kDimPractice[Dim.vocab]!.contains(e.type)), isTrue);
    expect(pr.any((e) => e.item?.id == ws[0].id || e.item?.id == ws[1].id), isTrue);
  });

  test('games: escape doors, detective cases, memory deck, stories, choices', () {
    final ls = learnedLessons(ja, const {}, maxAge: 0);
    expect(ls.length, 2);
    expect(learnedLessons(ja, {ja.lessons[3].id: 0.8}, maxAge: 18).single.id, ja.lessons[3].id);
    for (var d = 0; d < kEscapeDoors.length; d++) {
      final ex = escapeDoor(ja, ls, d, seed: 9, maxAge: 0);
      expect(ex.length, greaterThanOrEqualTo(2), reason: 'door $d');
    }
    final cases = detectiveCases(ja.lessons.take(10).toList(), seed: 2);
    expect(cases, isNotEmpty);
    for (final c in cases) {
      expect(c.suspects[c.culprit], isNot(c.right));
      expect(c.suspects.toSet().length, c.suspects.length);
    }
    final deck = memoryDeck(ja.lessons.take(4).toList(), seed: 4);
    expect(deck.length, 12);
    for (var p = 0; p < 6; p++) {
      expect(deck.where((c) => c.pair == p).length, 2);
    }
    final storiesJa = storiesFromJa(_json('dialogues.json'), maxAge: 18);
    final kids = storiesFromJa(_json('dialogues.json'), maxAge: 0);
    expect(storiesJa.length, greaterThan(kids.length));
    expect(kids.any((s) => s.id == 'izakaya' || s.id == 'first_date' || s.id == 'street_fight'), isFalse);
    final storiesFa = storiesFromFa(_json('fa_phrases.json'));
    expect(storiesFa.length, greaterThan(10));
    final s = storiesFa.first;
    final i = s.lines.indexWhere((l) => l.speaker == 1);
    final (opts, right) = storyChoices(s, i, storiesFa, seed: 1);
    expect(opts[right].text, s.lines[i].text);
    expect(opts.length, 3);
  });

  test('daily quest: saved words first, lesson words only to reach 4; readings only when recorded', () {
    final saved = [
      const QuestWord(front: '猫', reading: 'ねこ', meaning: 'گربه', cardId: 1),
      const QuestWord(front: '犬', reading: 'いぬ', meaning: 'سگ', cardId: 2),
      const QuestWord(front: '本', meaning: 'کتاب', cardId: 3),
    ];
    final fill = [for (final w in ja.lessons.first.words) QuestWord(front: w.text, reading: w.kana, meaning: w.meaning, saved: false)];
    final q = buildQuest(saved, fill, seed: 1);
    expect(q.length, 10);
    final fronts = {for (final x in q) x.word.front};
    expect(fronts.containsAll({'猫', '犬', '本'}), isTrue);
    expect(fronts.length, 4); // 3 saved + 1 to reach 4
    for (final x in q) {
      expect(x.options.toSet().length, x.options.length);
      if (x.kind == QuestKind.reading) expect(x.word.reading, isNotNull);
    }
    expect(buildQuest(const [], const [], seed: 1), isEmpty);
  });

  test('real task: lesson words found, offline partner answers with a lesson line, done after two uses', () {
    final l = ja.lessons.first;
    final w = l.words.first;
    expect(lessonWordsIn('${w.text}です', l, targetJa: true).map((x) => x.id), contains(w.id));
    expect(lessonWordsIn('${w.kana}です', l, targetJa: true).map((x) => x.id), contains(w.id));
    expect(closestLine(l.sentences.first.text, l, targetJa: true), isNotNull);
    final fl = fa.lessons.first;
    expect(lessonWordsIn('${fl.words.first.text}!', fl, targetJa: false), isNotEmpty);
    expect(realTaskComplete(const [RealTaskTurn(user: true, text: 'a', used: ['x'])]), isFalse);
    expect(realTaskComplete(const [RealTaskTurn(user: true, text: 'a', used: ['x']), RealTaskTurn(user: false, text: 'b'), RealTaskTurn(user: true, text: 'c', used: ['y'])]), isTrue);
  });

  test('AI request: the app assistant route with role, lesson lines, side; capped history', () {
    final b = AcademyAi.buildBody(AppSide.fa, role: 'partner', message: 'お茶をください', history: [for (var i = 0; i < 14; i++) AiTurn(i.isEven, 't$i')], title: 'L', lines: const ['a', 'b'], goal: 'چای سفارش بده');
    expect(b['side'], 'fa');
    expect((b['history'] as List).length, 10);
    expect(b['message'], contains('お茶をください'));
    expect((b['context'] as Map)['text'], contains('چای سفارش بده'));
    final s = AcademyAi.buildBody(AppSide.ja, role: 'student', message: 'x', history: const [], title: 'T', lines: const []);
    expect(s['side'], 'ja');
    expect(s.containsKey('history'), isFalse);
    expect(s['message'] as String, contains('生徒'));
  });

  test('culture capsule: topic from the lesson words, else in turn; sourced topics', () {
    final topics = [for (final t in _json('culture.json')['topics'] as List) (t as Map).cast<String, dynamic>()];
    final greet = ja.lessons.firstWhere((l) => l.items.any((i) => i.text.contains('こんにちは') || i.text.contains('おはよう')));
    expect(pickCultureTopic(greet, topics)!['id'], 'greeting');
    for (final l in [...ja.lessons, ...fa.lessons]) {
      final t = pickCultureTopic(l, topics)!;
      expect((t['sources'] as List? ?? _json('culture.json')['sources'] as List), isNotEmpty);
    }
  });

  test('notebook + review practice: other types than the miss, items of the side only', () {
    final l = ja.lessons.first;
    final ms = [
      Mistake(id: 1, item: l.words.first.id, lesson: l.id, type: 'pickMeaning', why: '', wrong: '', right: '', at: DateTime(2026), wins: 0, resolved: false, count: 1),
      Mistake(id: 2, item: 'err:${l.id}:x', lesson: l.id, type: 'findError', why: '', wrong: '', right: '', at: DateTime(2026), wins: 0, resolved: false, count: 1),
    ];
    final ex = notebookPractice(ja, ms, seed: 4, maxAge: 18);
    expect(ex.length, 2);
    expect(ex.first.type, isNot(ExType.pickMeaning));
    expect(ex.first.item!.id, l.words.first.id);
    final mem = [ItemMemory(item: l.words.first.id, lesson: l.id, testBox: 2, testDue: DateTime(2026), useBox: 0, useDue: null, seen: 2, msAvg: 0)];
    expect(reviewExercises(ja, mem, speaking: true, seed: 1, maxAge: 18).single.type, anyOf(ExType.speak, ExType.shadowing));
    expect(kSpeakingTypes.contains(reviewExercises(ja, mem, speaking: false, seed: 1, maxAge: 18).single.type), isFalse);
  });

  test('fresh examples come from the sourced pool, contain the word, not the item itself', () {
    final pool = ExamplePool.merge([ExamplePool.fromGrammar(_json('grammar.json')), ExamplePool.fromCourse(ja, maxAge: 18)]);
    var found = 0;
    for (final l in ja.lessons.take(20)) {
      for (final w in l.words) {
        final ex = freshExamples(w, pool, ja: true);
        for (final e in ex) {
          expect(e.text, isNot(w.text));
          expect(exampleHasWord(e, w.text, ja: true), isTrue);
          expect(e.source, isNotEmpty);
        }
        found += ex.length;
      }
    }
    expect(found, greaterThan(10));
  });

  test('idioms: sourced meaning only; age filter removes adult categories', () {
    final all = SlangPack.parse(File('assets/content/kinaye_ja.json').readAsStringSync()).entries;
    final kids = idiomsFrom(all, maxAge: 0, jaSide: false, cap: 5000);
    final adults = idiomsFrom(all, maxAge: 18, jaSide: false, cap: 5000);
    expect(adults.length, greaterThan(kids.length));
    final adultIds = {for (final e in all) if (e.cat == 'adult') e.id};
    expect(kids.any((q) => adultIds.contains(q.id)), isFalse);
    expect(adults.every((q) => q.meaning.isNotEmpty), isTrue);
    expect(idiomsFa, isNotEmpty);
  });
}
