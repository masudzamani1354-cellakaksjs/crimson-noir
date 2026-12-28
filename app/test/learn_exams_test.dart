// Practice tests (lib/features/learn/exams): built only from the app's packs, deterministic per stage, every
// question has distinct options with the right answer among them, and the right answer really is right.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crimson_noir/features/learn/exams/exam_builder.dart';
import 'package:crimson_noir/features/learn/fa/fa_conjugator.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> pack(String n) => jsonDecode(File('assets/content/$n.json').readAsStringSync()) as Map<String, dynamic>;

void main() {
  final grammar = pack('grammar'), particles = pack('particles'), keigo = pack('keigo');

  void valid(ExamQ q) {
    expect(q.options.length, greaterThanOrEqualTo(3), reason: q.stem);
    expect(q.options.toSet().length, q.options.length, reason: 'distinct options: ${q.options}');
    expect(q.answer, inInclusiveRange(0, q.options.length - 1));
  }

  test('every JLPT level: 10 stages of 10 valid questions, same stage = same test', () {
    for (final l in kJlptLevels) {
      for (var s = 0; s < kStagesPerLevel; s++) {
        final a = buildJlptStage(grammar: grammar, particles: particles, keigo: keigo, level: l, stage: s);
        expect(a.length, kStageSize, reason: '$l stage $s');
        a.forEach(valid);
        final b = buildJlptStage(grammar: grammar, particles: particles, keigo: keigo, level: l, stage: s);
        expect([for (final q in b) q.stem], [for (final q in a) q.stem]);
      }
    }
  });

  test('vocab: the answer is the token reading from the reviewed example', () {
    final qs = vocabQs(grammar, 'N5', Random(3), 20);
    expect(qs, isNotEmpty);
    for (final q in qs) {
      valid(q);
      final tok = (q.example!['tok'] as List).cast<List>().firstWhere((t) => t[0] == q.focus);
      expect(q.options[q.answer], tok[2]);
      expect(q.stem, contains(q.focus));
    }
  });

  test('grammar / reading / listening answers come from the same point / example', () {
    for (final q in grammarQs(grammar, 'N3', Random(4), 10)) {
      valid(q);
      final p = (grammar['points'] as List).cast<Map>().firstWhere((p) => (p['examples'] as List).any((e) => (e as Map)['ja'] == q.stem && (p['pattern'] == q.options[q.answer])));
      expect(p['level'], 'N3');
    }
    for (final q in meaningQs(grammar, 'N2', Random(5), 10, listening: true)) {
      valid(q);
      expect(q.options[q.answer], q.example!['fa']);
      expect(q.clipId, startsWith('gr.'));
    }
  });

  test('mock exam has every section in order', () {
    final qs = buildJlptMock(grammar: grammar, level: 'N4', seed: 1);
    expect(qs.length, kMockSections.values.reduce((a, b) => a + b));
    expect(qs.first.kind, ExamKind.vocab);
    expect(qs.last.kind, ExamKind.listening);
    qs.forEach(valid);
  });

  test('Persian tests (Japanese side): conj answer is the engine form; phrases and names valid', () {
    final verbs = [for (final v in (pack('fa_verbs')['verbs'] as List).cast<Map>()) FaVerb.fromJson(v)];
    for (var l = 0; l < kFaLevels.length; l++) {
      for (var s = 0; s < kStagesPerLevel; s++) {
        final qs = buildFaStage(verbs: verbs, culture: pack('culture'), ency: pack('ency'), level: l, stage: s);
        expect(qs.length, 10, reason: 'level $l stage $s');
        qs.forEach(valid);
      }
    }
    final qs = faConjQs(verbs, 0, Random(2), 30);
    for (final q in qs) {
      final v = verbs.firstWhere((v) => v.inf == q.stem);
      final forms = {
        for (final t in kFaTenses)
          for (var p = 0; p < 6; p++) FaConjugator(v).form(t.id, p).fa,
      };
      expect(forms, contains(q.options[q.answer]));
      expect(q.speak, q.options[q.answer]);
    }
  });
}
