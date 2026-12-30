// Fresh examples for the error notebook and reviews, ONLY from the app's sourced material (never written here, never
// AI): Persian side = reviewed JLPT grammar examples (grammar.json, rv = ok) + the course's own sentences; Japanese side
// = the Tehrani phrasebook (fa_phrases.json, Wikivoyage / Wiktionary) + the course's own sentences. Each example keeps
// its recorded reading and meaning.
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../../../core/off_main.dart';
import '../../learn/learn_pack.dart';
import '../course_model.dart';
import '../course_progress.dart';

final Map<String, Future<ExamplePool>> _pools = {};

Future<ExamplePool> examplePoolFor(CoursePack pack, int maxAge) => _pools.putIfAbsent('${pack.target}.$maxAge.${LearnPacks.revision.value}', () async {
      ExamplePool ext;
      try {
        // grammar.json is ~5 MB: decode and pick the examples on a background isolate (no frame drop on open)
        final ja = pack.ja;
        final raw = await rootBundle.loadString(ja ? 'assets/content/grammar.json' : 'assets/content/fa_phrases.json', cache: false);
        ext = await OffMain.run(() => buildExternalPool(raw, ja: ja), debugName: 'cn-examples');
      } catch (_) {
        ext = ExamplePool(const []);
      }
      return ExamplePool.merge([ext, ExamplePool.fromCourse(pack, maxAge: maxAge)]);
    });

/// Pure (sendable in, sendable out): the sourced examples of grammar.json (ja) or fa_phrases.json (fa).
ExamplePool buildExternalPool(String raw, {required bool ja}) {
  final j = jsonDecode(raw) as Map<String, dynamic>;
  return ja ? ExamplePool.fromGrammar(j) : ExamplePool.fromPhrases(j);
}

String _faNorm(String s) => s.replaceAll('\u064A', '\u06CC').replaceAll('\u0643', '\u06A9').replaceAll(RegExp(r'[.,!?؟،؛:«»()\[\]"…]'), '').trim();

bool exampleHasWord(MoreExample e, String word, {required bool ja}) {
  if (word.trim().isEmpty) return false;
  if (ja) {
    if (e.tokens.isNotEmpty) return e.tokens.any((t) => t is List && t.isNotEmpty && t[0] == word);
    return word.length >= 2 && e.text.contains(word);
  }
  final w = _faNorm(word);
  if (w.contains(' ')) return _faNorm(e.text).contains(w);
  return _faNorm(e.text).split(RegExp(r'\s+')).contains(w);
}

/// Up to [n] examples that contain [it] (a word: the word; a sentence: one of its lesson words), not the item's own
/// sentence, rotated by [turn] so each return of a mistake shows other examples when there are more.
List<MoreExample> freshExamples(CItem it, ExamplePool pool, {required bool ja, int n = 2, int turn = 0}) {
  final words = it.isWord ? [it.text] : [for (final w in it.lesson.words) if (it.text.contains(w.text)) w.text];
  final hits = <MoreExample>[];
  final seen = <String>{it.text};
  for (final e in pool.entries) {
    if (seen.contains(e.text)) continue;
    if (words.any((w) => exampleHasWord(e, w, ja: ja))) {
      seen.add(e.text);
      hits.add(e);
    }
    if (hits.length >= 30) break;
  }
  if (hits.isEmpty) return const [];
  final start = (turn * n) % hits.length;
  return [for (var k = 0; k < n && k < hits.length; k++) hits[(start + k) % hits.length]];
}
