// Persian sentence-level speech text with a word map, for natural Edge reading and word-level karaoke.
//
// The voice gets the WHOLE sentence (never word clips glued together): Edge's neural voice then gives the sentence
// its own melody, stress and pauses. Before that the text is only re-WRITTEN so the voice reads it right
// (fa_text.dart normalizeFaForTts: Arabic ي/ك → Persian ی/ک, digits → words, Persian punctuation for pauses, stray
// zero-width marks) plus the half-space (ZWNJ) a typed space often replaces: «می خواهم» → «می‌خواهم», «کتاب ها» →
// «کتاب‌ها». Without it Edge reads «می» as its own word with a break after it — one of the things that made the
// voice sound choppy and robotic. No word is removed, softened or replaced (no censorship).
//
// Each spoken word keeps where it came from in the ORIGINAL text, so the highlight lights the word the user sees
// even when digits became words or two typed words became one spoken word.
import 'dart:math' as math;

import 'fa_text.dart';

/// One word of the original text and what the voice is given for it.
class FaWord {
  FaWord(this.origStart, this.origEnd, this.spoken);

  /// [origStart, origEnd) in the original text.
  final int origStart, origEnd;

  /// The normalised form the voice reads (may contain spaces: «۱۲۳» → «صد و بیست و سه»).
  String spoken;

  /// [spokenStart, spokenEnd) in [FaSpeechText.spoken].
  int spokenStart = 0, spokenEnd = 0;
}

class FaSpeechText {
  FaSpeechText(this.original, this.spoken, this.words);
  final String original;

  /// The text sent to the voice (whole sentences).
  final String spoken;
  final List<FaWord> words;

  /// Index of the word containing spoken character [offset] (or the last word before it), -1 when none.
  int wordAtSpoken(int offset) {
    var best = -1;
    for (var i = 0; i < words.length; i++) {
      if (words[i].spokenStart <= offset) {
        best = i;
      } else {
        break;
      }
    }
    return best;
  }
}

// a typed space where Persian writes a half-space: the verb prefixes می / نمی before a Persian word, and the plural /
// superlative suffixes after one (the common cases a Persian text normaliser fixes; the word itself is unchanged).
const _prefixes = {'می', 'نمی'};
const _suffixes = {'ها', 'های', 'هایی', 'ترین', 'هایم', 'هایت', 'هایش', 'هایمان', 'هایتان', 'هایشان'};
final RegExp _faLetterStart = RegExp(r'^[\u0621-\u064A\u067E\u0686\u0698\u06A9\u06AF\u06CC\u0622]');
final RegExp _faLetterEnd = RegExp(r'[\u0621-\u064A\u067E\u0686\u0698\u06A9\u06AF\u06CC\u0622]$');

/// The voice's text and the word map for [original]. Newlines between words stay newlines (sentence breaks).
FaSpeechText prepareFaSpeech(String original) {
  final toks = RegExp(r'\S+').allMatches(original).toList();
  final words = <FaWord>[];
  final seps = <String>[]; // separator BEFORE each word: ' ' or '\n'
  var i = 0;
  while (i < toks.length) {
    var start = toks[i].start, end = toks[i].end;
    var spoken = normalizeFaForTts(toks[i][0]!);
    final gapBefore = i == 0 ? '' : original.substring(toks[i - 1].end, toks[i].start);
    // prefix + next word (same line)
    while (i + 1 < toks.length && _prefixes.contains(spoken) && !original.substring(end, toks[i + 1].start).contains('\n')) {
      final next = normalizeFaForTts(toks[i + 1][0]!);
      if (!_faLetterStart.hasMatch(next)) break;
      spoken = '$spoken$zwnj$next';
      end = toks[i + 1].end;
      i++;
    }
    // word + suffix (same line)
    while (i + 1 < toks.length && !original.substring(end, toks[i + 1].start).contains('\n')) {
      final next = normalizeFaForTts(toks[i + 1][0]!);
      final bare = next.replaceAll(RegExp(r'[،؛؟!.:]+$'), '');
      if (!_suffixes.contains(bare) || !_faLetterEnd.hasMatch(spoken)) break;
      spoken = '$spoken$zwnj$next';
      end = toks[i + 1].end;
      i++;
    }
    if (RegExp(r'^[-–—]+$').hasMatch(spoken) && words.isNotEmpty) {
      // a dash between words is a pause, not a word: a comma on the word before it
      if (!RegExp(r'[،,.!?؟…:;؛]$').hasMatch(words.last.spoken)) words.last.spoken = '${words.last.spoken}،';
      i++;
      continue;
    }
    if (spoken.isNotEmpty) {
      words.add(FaWord(start, end, spoken));
      seps.add(words.length == 1 ? '' : (gapBefore.contains('\n') ? '\n' : ' '));
    }
    i++;
  }
  final b = StringBuffer();
  for (var k = 0; k < words.length; k++) {
    b.write(seps[k]);
    words[k].spokenStart = b.length;
    b.write(words[k].spoken);
    words[k].spokenEnd = b.length;
  }
  return FaSpeechText(original, b.toString(), words);
}

/// Rough syllable count of a Persian word (each syllable has one vowel; long vowels are written with ا آ و ی,
/// short ones are not, so consonant runs add the unwritten ones). Used only to spread time when the voice gives
/// no word timings (offline Piper, Gemini, an old server).
int faSyllables(String w) {
  var v = 0, c = 0;
  for (final r in w.runes) {
    final ch = String.fromCharCode(r);
    if ('اآویؤئ'.contains(ch)) {
      v++;
    } else if (RegExp(r'[\u0621-\u064A\u067E\u0686\u0698\u06A9\u06AF\u06CC]').hasMatch(ch)) {
      c++;
    } else if (RegExp(r'[A-Za-z]').hasMatch(ch)) {
      c++; // Latin inside Persian (names): about two letters a syllable
    }
  }
  if (v == 0 && c == 0) return 0;
  return math.max(1, math.max(v, (c + 1) ~/ 2));
}

/// Pause weight after a word (in syllables): a comma is a short breath, a sentence end a longer one.
double _pauseAfter(String spoken) {
  if (RegExp(r'[.!?؟…]$').hasMatch(spoken)) return 2.5;
  if (RegExp(r'[،,;؛:]$').hasMatch(spoken)) return 1.4;
  return 0;
}

/// Time span (ms) of each word of [t] inside one audio piece covering spoken characters [pieceStart, pieceEnd).
/// With Edge's word timings ([edgeWords]: text, startMs, endMs in order) each word gets the times Edge reported
/// for its spoken words; without them the piece's duration is spread over the words by syllables and pauses.
/// Returns (wordIndex, startMs, endMs) for the words of this piece, in order.
List<(int, int, int)> faWordTimes(FaSpeechText t, int pieceStart, int pieceEnd, int durMs, {List<(String, int, int)> edgeWords = const [], int leadMs = 120, int tailMs = 200}) {
  final idx = [
    for (var i = 0; i < t.words.length; i++)
      if (t.words[i].spokenStart >= pieceStart && t.words[i].spokenStart < pieceEnd) i,
  ];
  if (idx.isEmpty) return const [];
  if (edgeWords.isNotEmpty) {
    final piece = t.spoken.substring(pieceStart, math.min(pieceEnd, t.spoken.length));
    final start = <int, int>{}, end = <int, int>{};
    var cursor = 0;
    for (final (text, s, e) in edgeWords) {
      final at = piece.indexOf(text, cursor);
      if (at < 0) continue;
      cursor = at + text.length;
      final w = t.wordAtSpoken(pieceStart + at);
      if (w < 0) continue;
      start[w] = math.min(start[w] ?? s, s);
      end[w] = math.max(end[w] ?? e, e);
    }
    if (start.isNotEmpty) {
      final out = <(int, int, int)>[];
      var prevEnd = 0;
      for (var k = 0; k < idx.length; k++) {
        final w = idx[k];
        final s = start[w];
        if (s != null) {
          out.add((w, s, end[w]!));
          prevEnd = end[w]!;
        } else {
          // a word Edge did not report (punctuation alone): a zero-length span at the previous end
          out.add((w, prevEnd, prevEnd));
        }
      }
      return out;
    }
  }
  final weights = [for (final w in idx) faSyllables(t.words[w].spoken).toDouble()];
  final pauses = [for (final w in idx) _pauseAfter(t.words[w].spoken)];
  final total = weights.fold<double>(0, (a, b) => a + b) + pauses.fold<double>(0, (a, b) => a + b) - (pauses.isEmpty ? 0 : pauses.last);
  final usable = math.max(1, durMs - leadMs - tailMs);
  var tm = leadMs.toDouble();
  final out = <(int, int, int)>[];
  for (var k = 0; k < idx.length; k++) {
    final d = total <= 0 ? 0.0 : usable * weights[k] / total;
    out.add((idx[k], tm.round(), (tm + d).round()));
    tm += d;
    if (k < idx.length - 1 && total > 0) tm += usable * pauses[k] / total;
  }
  return out;
}

/// The word being heard at player position [posMs]: the last word that has started (so the highlight never
/// jumps back to nothing in a pause between words), -1 before the first word.
int faWordAt(List<(int, int, int)> times, int posMs) {
  var best = -1;
  for (final (w, s, _) in times) {
    if (s <= posMs) {
      best = w;
    } else {
      break;
    }
  }
  return best;
}

/// [start, end) of the word around original character [charPos] in [text] (the highlighted word), null if none.
(int, int)? faWordRangeAt(String text, int charPos) {
  if (charPos < 0 || charPos >= text.length) return null;
  for (final m in RegExp(r'\S+').allMatches(text)) {
    if (charPos >= m.start && charPos < m.end) return (m.start, m.end);
    if (m.start > charPos) return (m.start, m.end);
  }
  return null;
}
