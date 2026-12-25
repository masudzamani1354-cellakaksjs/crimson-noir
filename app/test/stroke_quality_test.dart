// Stroke checking against real KanjiVG data, at the three writing levels (آسان / معمولی / سخت).
// Good samples: synthetic finger writing (stroke_samples.dart, `wobble` in KanjiVG units of a
// 109-unit box: 1 ≈ neat, 2 ≈ careful finger, 3 ≈ normal finger, 5 ≈ hasty, 8 ≈ sloppy).
// Bad samples: wrong order, reversed stroke, missing / extra stroke, a moved stroke, a hook, and
// look-alike characters written instead of the target.

import 'package:crimson_noir/features/academy/stroke_engine.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stroke_samples.dart';

const kana = ['あ', 'き', 'ぬ', 'ア', 'ツ'];
const kanji = ['木', '学', '書', '右', '左', '士', '川', '口'];
const levels = WritingLevel.values;

String why(StrokeReport r) => '${r.level.name} ${r.score} ${r.passed ? 'pass' : 'fail'}: ${r.explainFa().join(' | ')}';

void main() {
  final db = openDictAsset();
  final skip = db == null ? 'dict.sqlite.gz not built' : false;
  late DictDb d;
  setUpAll(() {
    if (db != null) d = db;
  });
  StrokeReport check(List<List<Offset>> t, List<List<Offset>> u, WritingLevel l) => compareStrokes(t, u, level: l);

  group('good writing', () {
    for (final ch in [...kana, ...kanji]) {
      test('$ch: neat (wobble 1) passes every level, careful (2) passes easy+normal, hasty (5) easy, sloppy (8) never hard', () {
        final t = kvg(d, ch);
        for (final seed in [3, 9]) {
          for (final l in levels) {
            final r = check(t, handwrite(t, wobble: 1, seed: seed), l);
            expect(r.passed, isTrue, reason: '$ch neat ${why(r)}');
          }
          for (final l in [WritingLevel.easy, WritingLevel.normal]) {
            final r = check(t, handwrite(t, wobble: 2, seed: seed), l);
            expect(r.passed, isTrue, reason: '$ch careful ${why(r)}');
          }
          final hasty = handwrite(t, wobble: 5, seed: seed);
          expect(check(t, hasty, WritingLevel.easy).passed, isTrue, reason: '$ch hasty on easy ${why(check(t, hasty, WritingLevel.easy))}');
          final sloppy = handwrite(t, wobble: 8, seed: seed);
          expect(check(t, sloppy, WritingLevel.hard).passed, isFalse, reason: '$ch sloppy on hard');
        }
      });
    }
    test('sloppy (wobble 8) fails normal for most characters', () {
      var failed = 0, n = 0;
      for (final ch in [...kana, ...kanji]) {
        final t = kvg(d, ch);
        for (final seed in [3, 9]) {
          n++;
          if (!check(t, handwrite(t, wobble: 8, seed: seed), WritingLevel.normal).passed) failed++;
        }
      }
      expect(failed, greaterThanOrEqualTo((n * 0.8).ceil()), reason: '$failed/$n');
    });
    test('normal finger writing (wobble 3) passes normal for most characters, hard for few', () {
      var normal = 0, hard = 0, n = 0;
      for (final ch in [...kana, ...kanji]) {
        final t = kvg(d, ch);
        for (final seed in [3, 9]) {
          n++;
          final u = handwrite(t, wobble: 3, seed: seed);
          if (check(t, u, WritingLevel.normal).passed) normal++;
          if (check(t, u, WritingLevel.hard).passed) hard++;
        }
      }
      expect(normal, greaterThanOrEqualTo((n * 0.9).floor()), reason: 'normal $normal/$n');
      expect(hard, lessThan(normal));
    });
    test('scores: hard ≤ normal ≤ easy for every sample', () {
      for (final ch in [...kana, ...kanji]) {
        final t = kvg(d, ch);
        for (final w in [1.0, 3.0, 5.0, 8.0]) {
          final u = handwrite(t, wobble: w, seed: 4);
          final e = check(t, u, WritingLevel.easy).score, n = check(t, u, WritingLevel.normal).score, h = check(t, u, WritingLevel.hard).score;
          expect(e, greaterThanOrEqualTo(n), reason: '$ch w$w');
          expect(n, greaterThanOrEqualTo(h), reason: '$ch w$w');
        }
      }
    });
  }, skip: skip);

  group('wrong writing', () {
    for (final ch in [...kana, ...kanji]) {
      test('$ch: order, direction, count, moved stroke and hook', () {
        final t = kvg(d, ch);
        final h = handwrite(t, wobble: 1.5, seed: 5);
        // two strokes swapped: the shapes are right, so it PASSES with an order note (order is lenient)
        final swapped = [h[1], h[0], ...h.skip(2)];
        for (final l in levels) {
          final r = check(t, swapped, l);
          expect(r.orderOk, isFalse, reason: '$ch swapped ${why(r)}');
          expect(r.passed, isTrue, reason: '$ch swapped ${why(r)}');
          expect(r.passedWithOrderNote, isTrue);
          expect(r.explainFa().join(), contains('ترتیب'));
        }
        // first stroke drawn backwards
        final reversed = [h[0].reversed.toList(), ...h.skip(1)];
        for (final l in [WritingLevel.normal, WritingLevel.hard]) {
          final r = check(t, reversed, l);
          expect(r.directionOk, isFalse, reason: '$ch reversed ${why(r)}');
          expect(r.passed, isFalse);
        }
        // a stroke missing / one stroke too many: never accepted
        final missing = h.sublist(0, h.length - 1);
        final extra = [...h, h.last.map((p) => p + const Offset(30, 30)).toList()];
        for (final l in levels) {
          expect(check(t, missing, l).passed, isFalse, reason: '$ch missing ${l.name}');
          expect(check(t, missing, l).countOk, isFalse);
          expect(check(t, extra, l).passed, isFalse, reason: '$ch extra ${l.name}');
        }
        // the middle stroke moved / given a hook it does not have: rejected on hard
        final k = t.length ~/ 2;
        final moved = [for (var i = 0; i < h.length; i++) i == k ? h[i].map((p) => p + const Offset(40, 0)).toList() : h[i]];
        expect(check(t, moved, WritingLevel.hard).passed, isFalse, reason: '$ch moved ${why(check(t, moved, WritingLevel.hard))}');
        final hook = [...h[k], for (var j = 1; j <= 8; j++) h[k].last + Offset(0, -6.0 * j)];
        final hooked = [for (var i = 0; i < h.length; i++) i == k ? hook : h[i]];
        expect(check(t, hooked, WritingLevel.hard).passed, isFalse, reason: '$ch hook ${why(check(t, hooked, WritingLevel.hard))}');
      });
    }

    test('a stroke moved far away is a shape/position error on normal too', () {
      final t = kvg(d, '三');
      final h = handwrite(t, wobble: 1, seed: 1);
      final r = check(t, [h[0], h[1].map((p) => p + const Offset(0, 120)).toList(), h[2]], WritingLevel.normal);
      expect(r.passed, isFalse, reason: why(r));
    });

    // [target, written] — the right stroke count but another character
    const lookalikes = [('右', '左'), ('左', '右'), ('士', '土'), ('土', '士'), ('未', '末'), ('末', '未'), ('ツ', 'シ'), ('ソ', 'ン'), ('ぬ', 'め'), ('わ', 'れ')];
    for (final (target, written) in lookalikes) {
      test('$written written for $target is rejected on normal and hard', () {
        final t = kvg(d, target);
        final u = handwrite(kvg(d, written), wobble: 1, seed: 2);
        for (final l in [WritingLevel.normal, WritingLevel.hard]) {
          final r = check(t, u, l);
          expect(r.passed, isFalse, reason: '$written for $target ${why(r)}');
          expect(r.weak, isNotEmpty);
        }
      });
    }
    test('右 written in the order of 左 (and vice versa) fails even on easy', () {
      for (final (a, b) in [('右', '左'), ('左', '右')]) {
        final r = check(kvg(d, a), handwrite(kvg(d, b), wobble: 1, seed: 2), WritingLevel.easy);
        expect(r.orderOk, isFalse);
        expect(r.passed, isFalse, reason: why(r));
      }
    });
    test('easy forgives one stroke in the wrong order but reports it', () {
      final t = kvg(d, '木');
      final h = handwrite(t, wobble: 1, seed: 1);
      final r = check(t, [h[1], h[0], h[2], h[3]], WritingLevel.easy);
      expect(r.orderOk, isFalse);
      expect(r.passed, isTrue);
      expect(r.explainFa().join(), contains('ترتیب'));
    });
  }, skip: skip);

  test('Persian report: low score with no flagged stroke is not called «عالی»', () {
    final r = StrokeReport(expectedCount: 1, userCount: 1, perStroke: [StrokeFeedback(templateIndex: 0, userIndex: 0, issues: {}, distance: 5)], score: 60, alignedUser: const []);
    expect(r.explainFa().single, isNot(contains('عالی')));
    expect(r.passed, isFalse, reason: 'normal needs 70+');
  });
  test('hausdorff catches a tail that an average hides', () {
    final a = [for (var i = 0; i <= 40; i++) Offset(i * 2.0, 0)];
    final b = [...a, for (var j = 1; j <= 5; j++) Offset(80, -4.0 * j)];
    expect(hausdorff(a, b), greaterThan(15));
    expect(hausdorff(a, a), 0);
  });
}
