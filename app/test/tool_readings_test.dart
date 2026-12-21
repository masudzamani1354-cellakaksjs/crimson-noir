// Data tool (not a regular test): checks hand-written / AI-written kana against the romaji engine and
// produces the exact romaji for bundled content. Runs only when CN_READINGS_IN is set:
//   CN_READINGS_IN=/path/in.json CN_READINGS_OUT=/path/out.json flutter test test/tool_readings_test.dart
// in.json: [{"id": "...", "ja": "...", "kana": "..."}]
// out.json: [{"id", "status": exact|resolved|mismatch|uncertain, "romaji", "engine_kana", "tokens": [[surface, romaji, kana]]}]
//   exact     — the engine is certain and its reading equals the given kana
//   resolved  — the engine offered several readings and the given kana picks exactly one line
//   mismatch  — no reading the engine offers equals the given kana (a human must look)
//   uncertain — the engine has a word without a dictionary reading
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter_test/flutter_test.dart';

String norm(String s) {
  final h = toHiragana(s);
  final b = StringBuffer();
  for (final r in h.runes) {
    final c = String.fromCharCode(r);
    if ((r >= 0x3041 && r <= 0x3096) || c == 'ー') b.write(c);
  }
  return b.toString();
}

void main() {
  final inPath = Platform.environment['CN_READINGS_IN'];
  final outPath = Platform.environment['CN_READINGS_OUT'];
  test('readings tool', () async {
    final engine = RomajiEngine.instance..useWorker = false;
    await engine.warmUp();
    final items = (jsonDecode(File(inPath!).readAsStringSync()) as List).cast<Map>();
    final out = <Map<String, dynamic>>[];
    var counts = <String, int>{};
    for (final it in items) {
      final ja = it['ja'] as String;
      final want = norm(it['kana'] as String? ?? '');
      final r = await engine.convert(ja);
      var combos = <Map<int, String>>[{}];
      for (final i in r.ambiguousIndexes) {
        combos = [
          for (final c in combos)
            for (final cand in r.tokens[i].candidates) {...c, i: cand.reading},
        ];
        if (combos.length > 256) break;
      }
      String kanaOf(Map<int, String> ch) {
        final b = StringBuffer();
        for (var i = 0; i < r.tokens.length; i++) {
          final t = r.tokens[i];
          b.write(ch[i] ?? t.reading ?? (isKana(t.surface) ? t.surface : ''));
        }
        return norm(b.toString());
      }

      String status;
      Map<int, String> pick = {};
      final matches = [for (final c in combos) if (kanaOf(c) == want) c];
      if (r.hasUncertain) {
        status = 'uncertain';
        if (matches.isNotEmpty) pick = matches.first;
      } else if (matches.isEmpty) {
        status = 'mismatch';
        pick = combos.first;
      } else {
        pick = matches.first;
        status = r.ambiguousIndexes.isEmpty ? 'exact' : 'resolved';
      }
      counts[status] = (counts[status] ?? 0) + 1;
      out.add({
        'id': it['id'],
        'status': status,
        'romaji': r.romajiWith(pick),
        'engine_kana': kanaOf(pick),
        'given_kana': want,
        'tokens': [
          for (var i = 0; i < r.tokens.length; i++)
            if (r.tokens[i].surface.trim().isNotEmpty)
              [
                r.tokens[i].surface,
                () {
                  final t = r.tokens[i];
                  final p = pick[i];
                  if (p != null) {
                    for (final c in t.candidates) {
                      if (c.reading == p) return c.romaji;
                    }
                  }
                  return t.romaji;
                }(),
                toHiragana(pick[i] ?? r.tokens[i].reading ?? ''),
              ],
        ],
      });
    }
    File(outPath!).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(out));
    // ignore: avoid_print
    print('readings: $counts');
  }, skip: inPath == null ? 'data tool: set CN_READINGS_IN' : null, timeout: const Timeout(Duration(minutes: 30)));
}
