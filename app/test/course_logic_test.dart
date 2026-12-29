// Course logic: packs (both sides, separate), exercise generation (random, varied, no slurs), diagnosis rules (WHY,
// not only where), remedial plans (new items in the re-test, other types after a failed stage), age gate, store.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/features/course/course_diagnosis.dart';
import 'package:crimson_noir/features/course/course_exercises.dart';
import 'package:crimson_noir/features/course/course_model.dart';
import 'package:crimson_noir/features/course/course_practice.dart' show typedOk, normFa;
import 'package:crimson_noir/features/course/course_remedial.dart';
import 'package:crimson_noir/features/course/course_store.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:flutter_test/flutter_test.dart';

CoursePack _load(String n) => CoursePack(jsonDecode(File('assets/content/course_$n.json').readAsStringSync()) as Map<String, dynamic>);

void main() {
  final ja = _load('ja'), fa = _load('fa');

  test('two separate packs: target ja for the Persian side, target fa for the Japanese side', () {
    expect(ja.target, 'ja');
    expect(fa.target, 'fa');
    expect(coursePackName(AppSide.fa), 'course_ja');
    expect(coursePackName(AppSide.ja), 'course_fa');
    expect(ja.title, contains('صفر تا صد'));
    expect(fa.title, contains('ペルシア語'));
    // designed for each language, not a translation: different lesson ids and titles
    expect(ja.lessons.map((l) => l.id).toSet().intersection(fa.lessons.map((l) => l.id).toSet()), isEmpty);
  });

  test('every lesson is filled', () {
    for (final p in [ja, fa]) {
      expect(p.lessons.length, greaterThanOrEqualTo(50));
      for (final l in p.lessons) {
        expect(l.explain, isNotEmpty, reason: l.id);
        expect(l.words.length, greaterThanOrEqualTo(4), reason: l.id);
        expect(l.sentences.length, greaterThanOrEqualTo(2), reason: l.id);
        expect(l.grammar, isNotEmpty, reason: l.id);
        expect(l.errors, isNotEmpty, reason: l.id);
        for (final it in l.items) {
          expect(it.latin, isNotEmpty, reason: it.id);
          expect(it.meaning, isNotEmpty, reason: it.id);
        }
      }
    }
  });

  test('age gate: groups map to lesson ages; 18+ unit only for adults; under-14 never sees sensitive items', () {
    expect(AgeGroup.under14.maxAge, 0);
    expect(AgeGroup.teen.maxAge, 14);
    expect(AgeGroup.adult.maxAge, 18);
    for (final p in [ja, fa]) {
      final kid = p.lessonsFor(0);
      expect(kid.every((l) => l.sens.isEmpty), isTrue);
      expect(p.lessonsFor(14).any((l) => l.age == 18), isFalse);
      expect(p.lessonsFor(18).any((l) => l.age == 18), isTrue);
      expect(kid.length, lessThan(p.lessonsFor(14).length));
    }
    expect(AgeGroup.teen.apiValue, '14-17');
  });

  test('exercises: random per seed, many types, every word met, slurs never used', () {
    for (final p in [ja, fa]) {
      for (final l in p.lessonsFor(18)) {
        final a = ExerciseBuilder(p, seed: 1, maxAge: 18).practice(l);
        final b = ExerciseBuilder(p, seed: 2, maxAge: 18).practice(l);
        expect(a.map((e) => e.type).toSet().length, greaterThanOrEqualTo(8), reason: l.id);
        final met = {for (final e in a) e.item?.id};
        for (final w in l.words) {
          expect(met, contains(w.id), reason: '${l.id} ${w.id}');
        }
        // the same lesson with another seed asks differently
        expect(a.map((e) => '${e.type}|${e.options.join()}|${e.pieces.join()}').join(), isNot(b.map((e) => '${e.type}|${e.options.join()}|${e.pieces.join()}').join()));
        final slurs = {for (final s in l.sens.where((s) => s.slur)) s.text};
        for (final e in a) {
          for (final s in slurs) {
            expect([...e.options, ...e.pieces, e.prompt, e.item?.text ?? ''].any((x) => x.contains(s)), isFalse, reason: '${l.id}: $s');
          }
          if (e.options.isNotEmpty && e.type != ExType.register) {
            expect(e.options.toSet().length, e.options.length, reason: '${l.id} ${e.type}');
            expect(e.answer, inInclusiveRange(0, e.options.length - 1));
          }
          if (e.pieces.isNotEmpty) {
            expect([for (final i in e.answerOrder) e.pieces[i]].join(p.ja ? '' : ' ').replaceAll(' ', ''), e.item!.chunks().join().replaceAll(' ', ''));
          }
        }
      }
    }
  });

  test('exams and placement draw from allowed lessons only', () {
    final b = ExerciseBuilder(ja, seed: 5, maxAge: 0, mode: 'exam');
    final ex = b.exam(ja.lessons, n: 40);
    expect(ex.length, 40);
    expect(ex.every((e) => ja.lesson(e.lessonId!)!.age == 0), isTrue);
    final pl = ExerciseBuilder(fa, seed: 3, maxAge: 0, mode: 'placement').placement();
    expect(pl.length, greaterThanOrEqualTo(fa.levels.length * 5));
    // all right → last level; all wrong → first
    expect(placementLevel([for (final e in pl) (e, false)], fa), 0);
    expect(placementLevel([for (final e in pl) (e, true)], fa), fa.levels.length - 1);
  });

  Attempt at(String item, bool ok, AnsCtx ctx, DateTime t, {Skill skill = Skill.vocab, String? pattern, String type = 'pickMeaning', String? lesson}) =>
      Attempt(item: item, type: type, skill: skill, ctx: ctx, correct: ok, ms: 3000, at: t, pattern: pattern, lesson: lesson);

  test('diagnosis: listening (read right, heard wrong) is told apart from not-learned', () {
    final t0 = DateTime(2026, 12, 1);
    final log = [
      at('w1', true, AnsCtx.read, t0),
      at('w1', false, AnsCtx.heard, t0.add(const Duration(minutes: 1)), skill: Skill.listening),
      at('w1', false, AnsCtx.heard, t0.add(const Duration(minutes: 2)), skill: Skill.listening),
      at('w2', false, AnsCtx.read, t0),
      at('w2', false, AnsCtx.heard, t0.add(const Duration(minutes: 3))),
    ];
    final d = diagnose(log, now: t0.add(const Duration(minutes: 5)));
    final listen = d.findings.firstWhere((f) => f.cause == Cause.listening);
    expect(listen.targets, ['w1']);
    final nl = d.findings.firstWhere((f) => f.cause == Cause.notLearned);
    expect(nl.targets, ['w2']);
    expect(whyText(listen, ja: false), contains('شنیدن'));
    expect(whyText(listen, ja: true), contains('聞《き》'));
  });

  test('diagnosis: forgetting after days, grammar across words of one pattern, speed under the clock', () {
    final t0 = DateTime(2026, 12, 1);
    final log = <Attempt>[
      at('w1', true, AnsCtx.read, t0),
      at('w1', false, AnsCtx.read, t0.add(const Duration(days: 5))),
      for (final w in ['s1', 's2', 's3']) at(w, false, AnsCtx.read, t0, skill: Skill.grammar, pattern: 'ja20', type: 'fillBlank'),
      for (var i = 0; i < 6; i++) at('u$i', true, AnsCtx.read, t0),
      for (var i = 0; i < 6; i++) at('u$i', i < 1, AnsCtx.timed, t0.add(const Duration(minutes: 9))),
    ];
    final d = diagnose(log, now: t0.add(const Duration(days: 5)));
    final causes = d.findings.map((f) => f.cause).toSet();
    expect(causes, containsAll([Cause.forgotten, Cause.grammar, Cause.speed]));
    expect(d.findings.first.cause, Cause.grammar); // one rule fixes many items: first
    expect(d.findings.firstWhere((f) => f.cause == Cause.grammar).pattern, 'ja20');
    expect(d.findings.firstWhere((f) => f.cause == Cause.forgotten).targets, ['w1']);
  });

  test('diagnosis: structure (words known, order wrong) and improvement', () {
    final t0 = DateTime(2026, 12, 1);
    final log = <Attempt>[
      for (var i = 0; i < 5; i++) at('w$i', true, AnsCtx.read, t0, lesson: 'ja19'),
      at('s1', false, AnsCtx.written, t0, skill: Skill.writing, pattern: 'ja19', type: 'wordOrder'),
      at('s2', false, AnsCtx.written, t0, skill: Skill.writing, pattern: 'ja19', type: 'buildSentence'),
      at('x', false, AnsCtx.read, t0),
      at('x', true, AnsCtx.read, t0.add(const Duration(minutes: 1))),
      at('x', true, AnsCtx.read, t0.add(const Duration(minutes: 2))),
      at('x', true, AnsCtx.read, t0.add(const Duration(minutes: 3))),
    ];
    final d = diagnose(log);
    expect(d.findings.any((f) => f.cause == Cause.structure && f.pattern == 'ja19'), isTrue);
    expect(d.improved, contains('x'));
    expect(d.mastered, contains('x'));
  });

  test('remedial: re-test uses items not practised; a failed stage switches the exercise types', () {
    final l = ja.lesson('ja20')!;
    final f = Finding(Cause.grammar, [for (final s in l.sentences) s.id], pattern: 'ja20', evidence: {'items': 3, 'wrong': 4});
    final p0 = buildRemedial(f, ja, stage: 0, maxAge: 18, seed: 11);
    final p1 = buildRemedial(f, ja, stage: 1, maxAge: 18, seed: 11);
    expect(p0.practice, isNotEmpty);
    expect(p0.retest, isNotEmpty);
    expect(p0.practice.first.type, isNot(p1.practice.first.type));
    final practised = {for (final e in p0.practice) e.item?.id};
    final fresh = p0.retest.where((e) => e.item != null && !practised.contains(e.item!.id));
    expect(fresh, isNotEmpty);
    final lf = fa.lesson('fa04')!;
    final fl = Finding(Cause.listening, [for (final w in lf.words.take(2)) w.id], evidence: {'read_right': 2, 'heard_wrong': 3});
    final pl = buildRemedial(fl, fa, stage: 0, maxAge: 0, seed: 4, speech: false);
    expect(pl.practice.every((e) => e.type != ExType.speak), isTrue);
    expect(pl.practice.where((e) => e.ctx == AnsCtx.heard), isNotEmpty);
  });

  test('typing check: kana / romaji for Japanese, Persian letters (harakat, ي/ك) or Latin for Persian', () {
    final w = ja.lesson('ja03')!.words.first; // いぬ
    expect(typedOk('いぬ', w, targetJa: true), isTrue);
    expect(typedOk('イヌ', w, targetJa: true), isTrue);
    expect(typedOk('inu', w, targetJa: true), isTrue);
    expect(typedOk('ねこ', w, targetJa: true), isFalse);
    final f = fa.lesson('fa02')!.words.first; // آب
    expect(typedOk('آب', f, targetJa: false), isTrue);
    expect(typedOk('ab', f, targetJa: false), isTrue);
    expect(normFa('كتابِ'), 'کتاب');
  });

  test('store: answers, lessons, exams, time, remedial state, own lessons; per side', () {
    final s = CourseStore.inMemory();
    s.log(AppSide.fa, Attempt(item: 'a', type: 'pickMeaning', skill: Skill.vocab, ctx: AnsCtx.read, correct: true, ms: 900, at: DateTime(2026)));
    s.log(AppSide.ja, Attempt(item: 'b', type: 'listenWord', skill: Skill.listening, ctx: AnsCtx.heard, correct: false, ms: 1900, at: DateTime(2026)));
    expect(s.attempts(AppSide.fa).map((a) => a.item), ['a']);
    expect(s.attempts(AppSide.ja).single.ctx, AnsCtx.heard);
    s.markLesson(AppSide.fa, 'ja01', 0.8);
    s.markLesson(AppSide.fa, 'ja01', 0.6);
    expect(s.lessonsDone(AppSide.fa)['ja01'], 0.8);
    expect(s.lessonsDone(AppSide.ja), isEmpty);
    s.addExam(AppSide.ja, 'level', 'A1', 20, 30);
    expect(s.exams(AppSide.ja).single.ratio, closeTo(0.667, 0.01));
    s.addTime(AppSide.fa, 120);
    expect(s.totalSeconds(AppSide.fa), 120);
    s.setRemedial(AppSide.fa, 'grammar:ja20', 1, 'open');
    expect(s.remedial(AppSide.fa, 'grammar:ja20')!.stage, 1);
    final id = s.addMyLesson(AppSide.fa, '猫が好きです。', 'گربه دوست دارم.');
    expect(s.myLessons(AppSide.fa).single.id, id);
    s.setPlacement(AppSide.ja, 1);
    expect(s.placement(AppSide.ja), 1);
    expect(s.placement(AppSide.fa), isNull);
    CourseStore.debugReset();
  });

  test('pictures: every picture word has a file and a licence record', () {
    for (final p in [ja, fa]) {
      for (final l in p.lessons) {
        for (final w in l.words.where((w) => w.image != null)) {
          expect(File('assets/course_img/${w.image}.jpg').existsSync(), isTrue, reason: w.image);
          final m = p.images[w.image] as Map;
          expect(m['licence'], isNotEmpty);
          expect((m['source'] as String).startsWith('https://commons.wikimedia.org/') || (m['source'] as String).startsWith('app illustration'), isTrue, reason: w.image);
        }
      }
    }
  });
}
