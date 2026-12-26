// Strict grading for «جمله‌ی خودم» (user feedback 2026-12-26):
//  • gradeChars — the learner's written sentence against the target, character by character (an edit-distance
//    alignment, so one missing character does not mark the rest wrong). Only spaces are ignored.
//  • scoreSpeech — "Say it": both sides as kana readings, split into morae, compared with a weighted mora edit
//    distance (voicing slips and a lost っ / ー / ん cost less than a wrong mora). Pass at 85 %; unrelated speech
//    is labelled «نامرتبط» and scores near 0.
// Readings come only from the backend's /v1/analyze or the bundled analyzer (kuromoji/IPADIC); a word with no
// known reading makes the reading unknown (null) — nothing is guessed.
import 'dart:math' as math;

import '../../core/models/models.dart';
import '../../romaji/romaji_engine.dart';

enum CharOp { match, wrong, missing, extra }

class CharCell {
  const CharCell(this.op, {this.expected, this.got});
  final CharOp op;
  final String? expected;
  final String? got;
}

class CharGrade {
  const CharGrade(this.cells, this.target);
  final List<CharCell> cells;
  final String target;
  int get matches => cells.where((c) => c.op == CharOp.match).length;
  int get errors => cells.length - matches;
  bool get perfect => errors == 0 && cells.isNotEmpty;

  /// Matches over the longer of target / answer (strict: extra characters lower it too).
  double get score {
    final t = cells.where((c) => c.op != CharOp.extra).length;
    final a = cells.where((c) => c.op != CharOp.missing).length;
    final n = math.max(t, a);
    return n == 0 ? 0 : matches / n;
  }

  /// The target characters that were written wrong or left out.
  List<String> get wrongTargetChars => [for (final c in cells) if (c.op == CharOp.wrong || c.op == CharOp.missing) c.expected!];
}

List<String> _chars(String s) => s.replaceAll(RegExp(r'\s+'), '').runes.map(String.fromCharCode).toList();

/// Character-by-character alignment of [answer] against [target]. Exact characters only (ひ ≠ ヒ, 。≠ .).
CharGrade gradeChars(String target, String answer) {
  final t = _chars(target), a = _chars(answer);
  final n = t.length, m = a.length;
  final d = List.generate(n + 1, (i) => List<int>.filled(m + 1, 0));
  for (var i = 0; i <= n; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= m; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= m; j++) {
      d[i][j] = math.min(math.min(d[i - 1][j] + 1, d[i][j - 1] + 1), d[i - 1][j - 1] + (t[i - 1] == a[j - 1] ? 0 : 1));
    }
  }
  final cells = <CharCell>[];
  var i = n, j = m;
  while (i > 0 || j > 0) {
    if (i > 0 && j > 0 && d[i][j] == d[i - 1][j - 1] + (t[i - 1] == a[j - 1] ? 0 : 1)) {
      cells.add(CharCell(t[i - 1] == a[j - 1] ? CharOp.match : CharOp.wrong, expected: t[i - 1], got: a[j - 1]));
      i--;
      j--;
    } else if (i > 0 && d[i][j] == d[i - 1][j] + 1) {
      cells.add(CharCell(CharOp.missing, expected: t[i - 1]));
      i--;
    } else {
      cells.add(CharCell(CharOp.extra, got: a[j - 1]));
      j--;
    }
  }
  return CharGrade(cells.reversed.toList(), target);
}

// ------------------------------------------------------------------------------------------- kana / morae

String toHiraganaAll(String s) => String.fromCharCodes(s.runes.map((r) => r >= 0x30A1 && r <= 0x30F6 ? r - 0x60 : r));

final _kana = RegExp(r'[\u3041-\u3096\u30A1-\u30FAー]');
const _smallYoon = 'ゃゅょぁぃぅぇぉゎ';

/// Hiragana morae of a kana reading (きゃ is one mora; っ, ん and ー are their own). Non-kana is dropped.
List<String> toMorae(String kana) {
  final h = toHiraganaAll(kana).runes.map(String.fromCharCode).where((c) => _kana.hasMatch(c)).toList();
  final out = <String>[];
  for (final c in h) {
    if (_smallYoon.contains(c) && out.isNotEmpty && !['っ', 'ん', 'ー'].contains(out.last)) {
      out[out.length - 1] += c;
    } else {
      out.add(c);
    }
  }
  return out;
}

const _voicing = ['かが', 'きぎ', 'くぐ', 'けげ', 'こご', 'さざ', 'しじ', 'すず', 'せぜ', 'そぞ', 'ただ', 'ちぢ', 'つづ', 'てで', 'とど', 'はばぱ', 'ひびぴ', 'ふぶぷ', 'へべぺ', 'ほぼぽ'];

bool _voicingPair(String a, String b) {
  final x = a.substring(0, 1), y = b.substring(0, 1);
  if (a.substring(1) != b.substring(1)) return false;
  return _voicing.any((g) => g.contains(x) && g.contains(y));
}

/// Cost of hearing [b] where [a] was expected.
double moraSubCost(String a, String b) {
  if (a == b) return 0;
  if (_voicingPair(a, b)) return 0.5; // か ↔ が
  if (a == 'ー' || b == 'ー') return 0.4; // long vowel written/heard as a vowel mora
  if ((a == 'ぢ' && b == 'じ') || (a == 'づ' && b == 'ず') || (a == 'じ' && b == 'ぢ') || (a == 'ず' && b == 'づ')) return 0;
  return 1;
}

double moraIndelCost(String m) => switch (m) {
  'っ' => 0.5,
  'ー' => 0.4,
  'ん' => 0.7,
  _ => 1,
};

class SpeechScore {
  const SpeechScore({required this.score, required this.raw, required this.target, required this.heard, required this.wrong});
  /// 0..1 shown to the learner; near 0 for unrelated speech.
  final double score;
  /// 1 − weighted distance / target morae (before the unrelated-speech curve).
  final double raw;
  final List<String> target;
  final List<String> heard;
  /// Indexes into [target] of morae that were wrong or missing.
  final Set<int> wrong;
  static const pass = 0.85;
  bool get passed => score >= pass;
  bool get unrelated => raw < 0.4;
}

/// Weighted mora edit distance between the expected and the heard kana readings.
SpeechScore scoreSpeech(String targetKana, String heardKana) {
  final t = toMorae(targetKana), h = toMorae(heardKana);
  final n = t.length, m = h.length;
  if (n == 0) return SpeechScore(score: 0, raw: 0, target: t, heard: h, wrong: const {});
  final d = List.generate(n + 1, (i) => List<double>.filled(m + 1, 0));
  for (var i = 1; i <= n; i++) {
    d[i][0] = d[i - 1][0] + moraIndelCost(t[i - 1]);
  }
  for (var j = 1; j <= m; j++) {
    d[0][j] = d[0][j - 1] + moraIndelCost(h[j - 1]);
  }
  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= m; j++) {
      d[i][j] = math.min(math.min(d[i - 1][j] + moraIndelCost(t[i - 1]), d[i][j - 1] + moraIndelCost(h[j - 1])), d[i - 1][j - 1] + moraSubCost(t[i - 1], h[j - 1]));
    }
  }
  final wrong = <int>{};
  var i = n, j = m;
  while (i > 0 || j > 0) {
    if (i > 0 && j > 0 && (d[i][j] - (d[i - 1][j - 1] + moraSubCost(t[i - 1], h[j - 1]))).abs() < 1e-9) {
      if (moraSubCost(t[i - 1], h[j - 1]) > 0) wrong.add(i - 1);
      i--;
      j--;
    } else if (i > 0 && (d[i][j] - (d[i - 1][j] + moraIndelCost(t[i - 1]))).abs() < 1e-9) {
      wrong.add(i - 1);
      i--;
    } else {
      j--;
    }
  }
  final total = t.fold<double>(0, (s, x) => s + moraIndelCost(x));
  final raw = (1 - d[n][m] / total).clamp(0.0, 1.0);
  // unrelated speech must not look half right: below 60 % the score falls steeply (0.4 → 0.08, 0.3 → 0.02)
  final shown = raw >= 0.6 ? raw : raw * math.pow(raw / 0.6, 4);
  return SpeechScore(score: shown.toDouble(), raw: raw, target: t, heard: h, wrong: wrong);
}

// ------------------------------------------------------------------------------------------- readings

/// Every reading of [text] the bundled analyzer allows: a word with several dictionary readings (私: わたし /
/// わたくし) contributes each of them; kana is kept as written; punctuation dropped. Empty when a kanji word has no
/// dictionary reading at all (then nothing is scored — never guessed). At most [cap] combinations.
List<String> readingsFromRomaji(RomajiResult r, {int cap = 32}) {
  var out = <String>[''];
  for (final t in r.tokens) {
    final s = t.surface.trim();
    if (s.isEmpty) continue;
    List<String> opts;
    if (!RegExp(r'[\u3400-\u9FFF々]').hasMatch(s)) {
      opts = [s.runes.map(String.fromCharCode).where((c) => _kana.hasMatch(c)).join()];
    } else if (t.candidates.isNotEmpty) {
      opts = {for (final c in t.candidates) c.reading}.toList();
    } else if (t.reading != null && !t.uncertain) {
      opts = [t.reading!];
    } else {
      return const [];
    }
    out = [for (final a in out) for (final o in opts) a + o];
    if (out.length > cap) out = out.sublist(0, cap);
  }
  return [for (final x in out) toHiraganaAll(x)];
}

/// The single reading of [r], or null when the analyzer has none or several (the target sentence is never guessed).
String? readingFromRomaji(RomajiResult r) {
  final all = readingsFromRomaji(r).toSet();
  return all.length == 1 ? all.first : null;
}

/// Scores [heardReadings] (every reading the recognizer's text allows) against [target]; the best one counts.
SpeechScore? bestSpeechScore(String target, List<String> heardReadings) {
  SpeechScore? best;
  for (final h in heardReadings) {
    final s = scoreSpeech(target, h);
    if (best == null || s.raw > best.raw) best = s;
  }
  return best;
}

/// The reading of the target sentence from /v1/analyze (every word's reading_kana, kana words as written);
/// null when a kanji word has none.
String? readingFromAnalysis(AnalysisResult a) {
  if (a.words.isEmpty) return null;
  final b = StringBuffer();
  for (final w in a.words) {
    final s = w.surface.trim();
    final hasKanji = RegExp(r'[\u3400-\u9FFF々]').hasMatch(s);
    if (!hasKanji) {
      b.write(s.runes.map(String.fromCharCode).where((c) => _kana.hasMatch(c)).join());
    } else {
      final r = w.readingKana?.trim();
      if (r == null || r.isEmpty) return null;
      b.write(r);
    }
  }
  return toHiraganaAll(b.toString());
}
