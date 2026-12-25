// Writing academy, user feedback 2026-12-25: scribbles must not pass. SHAPE is strict at every level (each
// stroke's path vs its KanjiVG stroke: DTW, Fréchet, Hausdorff, start/end, position, length, angle, and the
// whole drawing's coverage); ORDER is lenient (wrong order = a note, not a fail).
import 'dart:math' as math;
import 'dart:ui';

import 'package:crimson_noir/features/academy/stroke_engine.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stroke_samples.dart';

/// Random finger scribbles with the RIGHT stroke count: wiggly walks, zigzags and straight lines anywhere on a
/// 350 px canvas.
List<List<Offset>> scribble(int n, int seed, {int kind = 0}) {
  final r = math.Random(seed);
  return [
    for (var k = 0; k < n; k++)
      () {
        var p = Offset(40 + r.nextDouble() * 270, 40 + r.nextDouble() * 270);
        final pts = <Offset>[p];
        final steps = 8 + r.nextInt(30);
        var ang = r.nextDouble() * 2 * math.pi;
        for (var i = 0; i < steps; i++) {
          if (kind == 0) ang += (r.nextDouble() - 0.5) * 2.5;
          if (kind == 1 && i % 6 == 5) ang += math.pi * (0.6 + r.nextDouble() * 0.8);
          p = p + Offset(math.cos(ang), math.sin(ang)) * (4 + r.nextDouble() * 10);
          pts.add(p);
        }
        return pts;
      }(),
  ];
}

const multi = ['あ', 'き', 'ぬ', 'ア', 'ツ', '木', '学', '書', '右', '左', '士', '川', '口', '二', '三', 'い', 'こ', 'ハ', '人', '入', '十', '大', 'か', 'さ', 'た', 'な', 'ま', 'や', 'わ', 'を', 'カ', 'サ', 'タ', 'ナ', '日', '月', '水', '火', '山', '女'];

void main() {
  final db = openDictAsset();
  final skip = db == null ? 'dict.sqlite.gz not built' : false;
  late DictDb d;
  setUpAll(() {
    if (db != null) d = db;
  });

  test('random scribbles with the right stroke count fail at EVERY level', () {
    final passed = <String>[];
    var n = 0;
    for (final ch in multi) {
      final t = kvg(d, ch);
      for (var seed = 0; seed < 25; seed++) {
        for (final kind in [0, 1, 2]) {
          final u = scribble(t.length, seed * 11 + kind, kind: kind);
          for (final l in WritingLevel.values) {
            n++;
            final r = compareStrokes(t, u, level: l);
            if (r.passed) passed.add('$ch seed$seed kind$kind ${l.name} ${r.score}');
          }
        }
      }
    }
    expect(passed, isEmpty, reason: '${passed.length}/$n scribbles passed: ${passed.take(10)}');
  }, skip: skip);

  test('one stroke replaced by a scribble fails (normal and hard)', () {
    for (final ch in ['木', '学', 'あ', '書', '右']) {
      final t = kvg(d, ch);
      final h = handwrite(t, wobble: 1, seed: 3);
      final k = t.length ~/ 2;
      final bad = [for (var i = 0; i < h.length; i++) i == k ? scribble(1, 40 + i)[0] : h[i]];
      for (final l in [WritingLevel.easy, WritingLevel.normal, WritingLevel.hard]) {
        final r = compareStrokes(t, bad, level: l);
        expect(r.passed, isFalse, reason: '$ch ${l.name} ${r.score} ${r.explainFa()}');
      }
    }
  }, skip: skip);

  test('a correct trace (the template itself, any size / place on the canvas) passes every level', () {
    for (final ch in multi) {
      final t = kvg(d, ch);
      for (final (scale, off) in [(3.2, const Offset(30, 40)), (1.6, const Offset(150, 10)), (2.4, const Offset(0, 0))]) {
        final u = [for (final s in t) s.map((p) => p * scale + off).toList()];
        for (final l in WritingLevel.values) {
          final r = compareStrokes(t, u, level: l);
          expect(r.passed, isTrue, reason: '$ch ${l.name} ${r.score} ${r.explainFa()}');
          expect(r.score, greaterThanOrEqualTo(95));
          expect(r.orderOk, isTrue);
        }
      }
    }
  }, skip: skip);

  test('correct shapes in the WRONG order pass with an order note (not a fail)', () {
    for (final ch in ['木', '学', '書', '川', '口', '三', 'き', 'あ', '十', '大']) {
      final t = kvg(d, ch);
      final h = handwrite(t, wobble: 1, seed: 7);
      final reversedOrder = h.reversed.toList();
      for (final l in WritingLevel.values) {
        final r = compareStrokes(t, reversedOrder, level: l);
        expect(r.passed, isTrue, reason: '$ch ${l.name} ${r.score} ${r.explainFa()}');
        expect(r.orderOk, isFalse, reason: '$ch: the wrong order is reported');
        expect(r.passedWithOrderNote, isTrue);
        expect(r.explainFa().join(' '), contains('نکته‌ی ترتیب'));
        expect(r.score, lessThan(100), reason: 'a wrong order never scores a perfect 100');
      }
    }
  }, skip: skip);

  test('missing or extra strokes are rejected; a stroke in the wrong place is rejected on normal', () {
    for (final ch in ['木', 'あ', '口']) {
      final t = kvg(d, ch);
      final h = handwrite(t, wobble: 1, seed: 2);
      for (final l in WritingLevel.values) {
        expect(compareStrokes(t, h.sublist(1), level: l).passed, isFalse);
        expect(compareStrokes(t, [...h, scribble(1, 9)[0]], level: l).passed, isFalse);
      }
      final moved = [for (var i = 0; i < h.length; i++) i == 0 ? h[i].map((p) => p + const Offset(70, 70)).toList() : h[i]];
      expect(compareStrokes(t, moved, level: WritingLevel.normal).passed, isFalse, reason: '$ch moved stroke');
    }
  }, skip: skip);

  test('Fréchet: an in-order walk is cheap, a zigzag near the same line is not', () {
    final line = [for (var i = 0; i <= 40; i++) Offset(i * 2.0, 0)];
    final zig = [for (var i = 0; i <= 40; i++) Offset(((i * 7) % 40) * 2.0, (i % 2) * 3.0)];
    expect(frechet(line, line), 0);
    expect(frechet(line, zig), greaterThan(20));
    expect(hausdorff(line, zig), lessThan(10), reason: 'Hausdorff alone would miss the zigzag');
  });
}
