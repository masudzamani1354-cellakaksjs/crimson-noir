// Tolerant stroke matching: wobbly but correct handwriting passes; only clearly wrong direction,
// order or count is reported. Synthetic templates (no dictionary needed) plus real KanjiVG data
// when the dictionary asset is built.
import 'dart:io';
import 'dart:math' as math;

import 'package:crimson_noir/features/academy/stroke_engine.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:flutter_test/flutter_test.dart';

List<Offset> line(Offset a, Offset b, [int n = 20]) => [for (var i = 0; i <= n; i++) Offset.lerp(a, b, i / n)!];

/// "Handwriting": canvas scale + offset, a sine wobble across the stroke, jitter, and a slightly
/// shortened / overshot ending — what a finger on a phone really produces.
List<List<Offset>> handwrite(List<List<Offset>> strokes, {double wobble = 3, double scale = 3.2, int seed = 1}) {
  final rnd = math.Random(seed);
  return [
    for (final (k, s) in strokes.indexed)
      () {
        final dense = resample(s, 40);
        final out = <Offset>[];
        for (var i = 0; i < dense.length; i++) {
          final t = i / (dense.length - 1);
          final dir = i == 0 ? dense[1] - dense[0] : dense[i] - dense[i - 1];
          final len = dir.distance == 0 ? 1.0 : dir.distance;
          final normal = Offset(-dir.dy / len, dir.dx / len);
          final w = math.sin(t * math.pi * 3 + k) * wobble + (rnd.nextDouble() - 0.5) * wobble * 0.6;
          out.add(dense[i] + normal * w);
        }
        // a slightly short start and a small overshoot at the end
        final tail = out.last + (out.last - out[out.length - 2]) * 2;
        return [...out.skip(2), tail].map((p) => p * scale + const Offset(37, 52)).toList();
      }(),
  ];
}

void main() {
  // 十: horizontal, then vertical.   三: three horizontals.   口: down, right-then-down, bottom.
  final ten = [line(const Offset(18, 52), const Offset(92, 52)), line(const Offset(55, 14), const Offset(55, 98))];
  final san = [
    line(const Offset(28, 24), const Offset(82, 24)),
    line(const Offset(34, 54), const Offset(76, 54)),
    line(const Offset(16, 88), const Offset(94, 88)),
  ];
  final kuchi = [
    line(const Offset(26, 28), const Offset(26, 86)),
    [...line(const Offset(26, 28), const Offset(84, 28)), ...line(const Offset(84, 28), const Offset(84, 86)).skip(1)],
    line(const Offset(26, 82), const Offset(84, 82)),
  ];

  group('easy level: wobbly but correct strokes pass', () {
    for (final (name, t) in [('十', ten), ('三', san), ('口', kuchi)]) {
      for (final seed in [1, 2, 3]) {
        test('$name (seed $seed)', () {
          final r = compareStrokes(t, handwrite(t, seed: seed), level: WritingLevel.easy);
          expect(r.countOk, isTrue);
          expect(r.directionOk, isTrue, reason: r.explainFa().join('\n'));
          expect(r.orderOk, isTrue, reason: r.explainFa().join('\n'));
          expect(r.shapeOk, isTrue, reason: r.explainFa().join('\n'));
          expect(r.score, greaterThanOrEqualTo(80));
        });
      }
    }
    test('strong wobble (5 units) still has no false direction/order errors', () {
      final r = compareStrokes(san, handwrite(san, wobble: 5, seed: 7), level: WritingLevel.easy);
      expect(r.directionOk, isTrue);
      expect(r.orderOk, isTrue);
      expect(r.score, greaterThanOrEqualTo(70));
    });
    test('written small in a corner is fine', () {
      final r = compareStrokes(ten, handwrite(ten, scale: 1.1), level: WritingLevel.easy);
      expect(r.weak, isEmpty);
    });
  });

  group('clearly wrong writing is still reported', () {
    test('reversed stroke', () {
      final w = handwrite(ten);
      final r = compareStrokes(ten, [w[0], w[1].reversed.toList()]);
      expect(r.perStroke[1].issues, contains(StrokeIssue.direction));
      expect(r.perStroke[0].issues, isNot(contains(StrokeIssue.direction)));
    });
    test('swapped order', () {
      final w = handwrite(ten);
      final r = compareStrokes(ten, [w[1], w[0]]);
      expect(r.orderOk, isFalse);
    });
    test('missing stroke', () {
      final w = handwrite(san);
      final r = compareStrokes(san, [w[0], w[2]]);
      expect(r.countOk, isFalse);
      expect(r.perStroke[1].issues, contains(StrokeIssue.missing));
    });
    test('a vertical line for 一 is a bad shape', () {
      final r = compareStrokes([line(const Offset(14, 54), const Offset(96, 54))], [
        [const Offset(50, 10), const Offset(55, 100)],
      ]);
      expect(r.shapeOk, isFalse);
      expect(r.score, lessThan(60));
    });
  });

  test('DTW forgives uneven speed', () {
    final a = line(const Offset(0, 0), const Offset(100, 0), 40);
    // the same line drawn slowly at the start and fast at the end
    final b = [for (var i = 0; i <= 40; i++) Offset(100 * math.pow(i / 40, 2).toDouble(), 0)];
    expect(dtwDistance(resample(b, 32), resample(a, 32)), lessThan(2));
  });

  final asset = File('assets/db/dict.sqlite.gz');
  final skip = asset.existsSync() ? false : 'dict.sqlite.gz not built';
  group('real KanjiVG templates', () {
    late DictDb db;
    setUpAll(() {
      if (skip != false) return;
      final dir = Directory.systemTemp.createTempSync('cn_tol');
      final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
      db = DictDb.openFile(f.path);
    });
    for (final ch in ['木', '学', '書', 'あ', 'き', '川']) {
      test('wobbly $ch passes', () {
        final t = [for (final d in db.strokes(ch)!.paths) ParsedStroke.parse(d).points];
        for (final seed in [1, 2]) {
          final r = compareStrokes(t, handwrite(t, wobble: 2.5, seed: seed), level: WritingLevel.easy);
          expect(r.directionOk, isTrue, reason: '$ch: ${r.explainFa().join(' | ')}');
          expect(r.orderOk, isTrue, reason: '$ch: ${r.explainFa().join(' | ')}');
          expect(r.score, greaterThanOrEqualTo(75), reason: '$ch: ${r.explainFa().join(' | ')}');
        }
      });
    }
  }, skip: skip);

  group('معمولی (default) and سخت are strict', () {
    test('default level is normal', () {
      final w = handwrite(san, wobble: 5, seed: 7);
      expect(compareStrokes(san, w).score, compareStrokes(san, w, level: WritingLevel.normal).score);
    });
    test('neat writing still scores well on normal', () {
      for (final (t, seed) in [(ten, 1), (san, 2)]) {
        final r = compareStrokes(t, handwrite(t, wobble: 1.5, seed: seed));
        expect(r.score, greaterThanOrEqualTo(85), reason: r.explainFa().join(' | '));
      }
    });
    test('sloppy (very wobbly) strokes score low', () {
      for (final seed in [1, 2, 3]) {
        expect(compareStrokes(san, handwrite(san, wobble: 8, seed: seed)).score, lessThan(60));
        expect(compareStrokes(san, handwrite(san, wobble: 8, seed: seed), level: WritingLevel.hard).score, lessThan(30));
      }
    });
    test('crooked strokes are not 100 and are reported', () {
      final crooked = [for (final s in san) [s.first, s.last + const Offset(0, 18)]];
      final r = compareStrokes(san, crooked);
      expect(r.score, lessThan(75));
      expect(r.shapeOk, isFalse);
      expect(compareStrokes(san, crooked, level: WritingLevel.hard).score, lessThan(r.score));
    });
    test('a half-length stroke is reported (relative length)', () {
      final short = [...san]..[0] = san[0].sublist(0, san[0].length ~/ 2 + 1);
      final r = compareStrokes(san, short);
      expect(r.perStroke[0].issues, anyOf(contains(StrokeIssue.length), contains(StrokeIssue.start)));
      expect(r.score, lessThan(85));
    });
    test('wrong start/end position is reported on normal', () {
      final shifted = [san[0], [for (final p in san[1]) p + const Offset(26, 0)], san[2]];
      final r = compareStrokes(san, shifted);
      expect(r.weak, isNotEmpty);
      expect(r.score, lessThan(100));
    });
    test('100 needs a clean character', () {
      expect(compareStrokes(ten, [for (final s in ten) s.map((p) => p * 3).toList()]).score, 100);
      expect(compareStrokes(ten, handwrite(ten, wobble: 3, seed: 3)).score, lessThan(100));
    });
    test('hard is stricter than normal, normal stricter than easy', () {
      final w = handwrite(san, wobble: 3.5, seed: 4);
      final e = compareStrokes(san, w, level: WritingLevel.easy).score;
      final n = compareStrokes(san, w).score;
      final h = compareStrokes(san, w, level: WritingLevel.hard).score;
      expect(e, greaterThanOrEqualTo(n));
      expect(n, greaterThan(h));
    });
  });
}
