// Course order + stages + more examples (both sides, no network).
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/course/course_exercises.dart';
import 'package:crimson_noir/features/course/course_model.dart';
import 'package:crimson_noir/features/course/course_progress.dart';
import 'package:crimson_noir/features/course/course_store.dart';
import 'package:flutter_test/flutter_test.dart';

CoursePack _load(String n) => CoursePack(jsonDecode(File('assets/content/course_$n.json').readAsStringSync()) as Map<String, dynamic>);
Map<String, dynamic> _json(String f) => jsonDecode(File('assets/content/$f').readAsStringSync()) as Map<String, dynamic>;

void main() {
  final ja = _load('ja'), fa = _load('fa');

  for (final (name, p) in [('ja', ja), ('fa', fa)]) {
    group('course_$name', () {
      test('only the first lesson is open at the start; passing one opens the next; passed stay open', () {
        for (final maxAge in [0, 14, 18]) {
          final v = p.lessonsFor(maxAge);
          var open = unlockedLessons(v, {});
          expect(open, {v.first.id});
          final passed = <String, double>{v[0].id: 0.8};
          open = unlockedLessons(v, passed);
          expect(open, {v[0].id, v[1].id});
          expect(nextLesson(v, passed)!.id, v[1].id);
          passed[v[1].id] = 0.9;
          open = unlockedLessons(v, passed);
          expect(open.contains(v[2].id), isTrue);
          expect(open.contains(v[3].id), isFalse);
        }
      });

      test('age gate kept: 18+ lessons never appear for under-14 / teens, so they never unlock', () {
        final kid = p.lessonsFor(0);
        expect(kid.any((l) => l.age > 0), isFalse);
        final all = {for (final l in kid) l.id: 1.0};
        expect(unlockedLessons(kid, all).length, kid.length);
        expect(p.lessonsFor(14).any((l) => l.age == 18), isFalse);
      });

      test('placement opens lower levels and the first lesson of the placed level only', () {
        final v = p.lessonsFor(0);
        final open = unlockedLessons(v, {}, placementLevel: 1);
        final lv0 = v.where((l) => l.level.index == 0).map((l) => l.id).toSet();
        final lv1 = v.where((l) => l.level.index == 1).toList();
        expect(open.containsAll(lv0), isTrue);
        expect(open.contains(lv1.first.id), isTrue);
        expect(open.contains(lv1[1].id), isFalse);
      });

      test('level exam opens only when every lesson of the level is passed', () {
        final lv = p.levels.first;
        final ls = lv.lessons.where((l) => l.age == 0).toList();
        final passed = {for (final l in ls.skip(1)) l.id: 1.0};
        expect(levelExamOpen(lv, 0, passed), isFalse);
        passed[ls.first.id] = 0.7;
        expect(levelExamOpen(lv, 0, passed), isTrue);
      });

      test('every lesson: 3 practice rounds + exam, built only from the lesson items, enough questions', () {
        final counts = <int>[];
        for (final l in p.lessonsFor(18)) {
          final b = ExerciseBuilder(p, seed: 7, maxAge: 18);
          final own = {for (final it in l.items) it.id};
          var total = 0;
          for (var r = 1; r <= ExerciseBuilder.practiceRounds; r++) {
            final ex = b.practiceRound(l, r, speech: false);
            expect(ex, isNotEmpty, reason: '${l.id} round $r');
            for (final e in ex) {
              if (e.item != null) expect(own.contains(e.item!.id), isTrue, reason: '${l.id} r$r ${e.type}');
            }
            total += ex.length;
          }
          final exam = b.lessonExam(l);
          expect(exam.length, greaterThanOrEqualTo(8), reason: l.id);
          counts.add(total);
          expect(total, greaterThanOrEqualTo(10), reason: l.id);
        }
        // ignore: avoid_print
        print('course_$name practice questions per lesson: min ${counts.reduce((a, b) => a < b ? a : b)} max ${counts.reduce((a, b) => a > b ? a : b)}');
      });

      test('more examples come from sourced packs + other lessons, contain the word, never the lesson own sentences', () {
        final ext = name == 'ja' ? ExamplePool.fromGrammar(_json('grammar.json')) : ExamplePool.fromPhrases(_json('fa_phrases.json'));
        final pool = ExamplePool.merge([ext, ExamplePool.fromCourse(p, maxAge: 18)]);
        var total = 0;
        for (final l in p.lessonsFor(18)) {
          final more = pool.forLesson(l, ja: p.ja);
          final own = {for (final s in l.sentences) s.text};
          for (final e in more) {
            expect(own.contains(e.text), isFalse);
            expect(e.meaning, isNotEmpty);
            expect(e.source, isNotEmpty);
          }
          expect(more.length, lessThanOrEqualTo(8));
          total += more.length;
        }
        expect(total, greaterThan(p.lessons.length)); // on average more than one extra example per lesson
      });
    });
  }

  test('stages: learn → rounds in order → exam; retry allowed after passing', () {
    expect(LessonStage.roundOpen(0, 1), isFalse);
    expect(LessonStage.roundOpen(LessonStage.learned, 1), isTrue);
    expect(LessonStage.roundOpen(LessonStage.learned, 2), isFalse);
    expect(LessonStage.roundOpen(LessonStage.afterRound(1), 2), isTrue);
    expect(LessonStage.examOpen(LessonStage.afterRound(2), passed: false), isFalse);
    expect(LessonStage.examOpen(LessonStage.practiced, passed: false), isTrue);
    expect(LessonStage.examOpen(0, passed: true), isTrue);
    expect(kPassMark, 0.7);
  });

  test('store: stage only goes up, per side; level exam pass recorded', () {
    final s = CourseStore.inMemory();
    s.setStage(AppSide.fa, 'ja01', 3);
    s.setStage(AppSide.fa, 'ja01', 1);
    expect(s.stage(AppSide.fa, 'ja01'), 3);
    expect(s.stage(AppSide.ja, 'ja01'), 0);
    s.addExam(AppSide.fa, 'level', 'N5', 6, 10);
    expect(s.levelsPassed(AppSide.fa), isEmpty);
    s.addExam(AppSide.fa, 'level', 'N5', 8, 10);
    expect(s.levelsPassed(AppSide.fa), {'N5'});
    CourseStore.debugReset();
  });
}
