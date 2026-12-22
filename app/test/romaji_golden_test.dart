// Golden romaji test: data/golden/romaji_golden.json (103 sentences, checked against JMdict and
// data/hepburn.py by data/check_golden.py). Measures the engine OFFLINE:
//  * reachable  — the correct line is one of the lines the engine offers (every word certain and
//                 right, or the right reading is among an ambiguous word's candidates);
//  * exact      — the engine's own line, with nothing chosen, is already correct;
//  * ambiguity  — the words flagged ambiguous, with their candidate sets, match the golden list.
// The thresholds are the measured values, so any regression fails.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final engine = RomajiEngine.instance;
  final golden = (jsonDecode(File('../data/golden/romaji_golden.json').readAsStringSync()) as Map)['sentences'] as List;

  setUpAll(() async {
    engine.useWorker = false;
    await engine.warmUp();
  });

  Set<String> lines(RomajiResult r) {
    var combos = <Map<int, String>>[{}];
    for (final i in r.ambiguousIndexes) {
      combos = [
        for (final c in combos)
          for (final cand in r.tokens[i].candidates) {...c, i: cand.reading},
      ];
    }
    return {for (final c in combos) r.romajiWith(c)};
  }

  test('golden sentences', () async {
    var reachable = 0, exact = 0, flagsRight = 0, flagsExpected = 0, flagsMade = 0, firstCandidate = 0;
    final misses = <String>[];
    final dump = <Map<String, dynamic>>[];
    for (final s in golden.cast<Map>()) {
      final ja = s['ja'] as String;
      final want = <String>{s['romaji'] as String, ...(s['accept'] as List).cast<String>()};
      final r = await engine.convert(ja);
      final offered = lines(r);
      if (offered.any(want.contains)) {
        reachable++;
      } else {
        misses.add('#${s['id']} $ja → ${r.romaji} (want ${s['romaji']})');
      }
      if (want.contains(r.romaji)) exact++;
      if (r.ambiguousIndexes.isNotEmpty) {
        // for the live AI test (backend/test/live_readings.ts): which candidates make a correct line
        dump.add({
          'id': s['id'],
          'sentence': ja,
          'queries': [
            for (final i in r.ambiguousIndexes)
              {
                'id': 's${s['id']}_$i',
                'surface': r.tokens[i].surface,
                'candidates': [for (final c in r.tokens[i].candidates) {'reading': toHiragana(c.reading), 'romaji': c.romaji}],
                'correct': _correct(r, i, want),
              },
          ],
        });
      }
      if (want.contains(r.romajiWith({for (final i in r.ambiguousIndexes) i: r.tokens[i].candidates.first.reading}))) firstCandidate++;
      final amb = (s['ambiguous'] as Map).cast<String, List>();
      flagsExpected += amb.length;
      for (final i in r.ambiguousIndexes) {
        flagsMade++;
        final t = r.tokens[i];
        final g = amb[t.surface];
        if (g != null && g.toSet().containsAll(t.candidates.map((c) => c.romaji)) && t.candidates.length == g.length) {
          flagsRight++;
        } else {
          misses.add('#${s['id']} flag ${t.surface}: ${t.candidates.map((c) => c.romaji).toList()} vs golden $g');
        }
      }
    }
    final out = Platform.environment['CN_GOLDEN_DUMP'];
    if (out != null) File(out).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(dump));
    final n = golden.length;
    String pct(int a, int b) => '${(100 * a / b).toStringAsFixed(1)}% ($a/$b)';
    // ignore: avoid_print
    print('GOLDEN n=$n reachable=${pct(reachable, n)} exact-offline=${pct(exact, n)} '
        'first-candidate=${pct(firstCandidate, n)} ambiguity-precision=${pct(flagsRight, flagsMade)} '
        'ambiguity-recall=${pct(flagsRight, flagsExpected)}\n${misses.join('\n')}');
    expect(n, greaterThanOrEqualTo(103));
    expect(reachable, n, reason: 'every golden line must stay reachable (103/103 on 2026-12-21)');
    expect(exact, greaterThanOrEqualTo(62), reason: 'exact offline line regressed');
    expect(firstCandidate, greaterThanOrEqualTo(85), reason: 'first-candidate line regressed');
    expect(flagsRight, flagsMade, reason: 'every flagged word matches the golden candidates');
    expect(flagsRight, flagsExpected, reason: 'every golden ambiguity is flagged');
  });
}

/// Candidates of token [i] that appear in a correct line (whole-word match when no line is reachable).
List<String> _correct(RomajiResult r, int i, Set<String> want) {
  var combos = <Map<int, String>>[{}];
  for (final j in r.ambiguousIndexes) {
    combos = [
      for (final c in combos)
        for (final cand in r.tokens[j].candidates) {...c, j: cand.reading},
    ];
  }
  final out = <String>{for (final c in combos) if (want.contains(r.romajiWith(c))) c[i]!};
  if (out.isEmpty) {
    final words = {for (final w in want) ...w.replaceAll(RegExp(r'[.,!?]'), '').split(' ')};
    out.addAll([for (final c in r.tokens[i].candidates) if (words.contains(c.romaji)) c.reading]);
  }
  return [for (final k in out) toHiragana(k)];
}
