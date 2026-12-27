// Readings of Japanese spans for the learning tools, computed ON THE DEVICE, never taken from the model:
//   • romaji and the dictionary reading come from the app's romaji engine (kuromoji + JmdictFurigana + JMdict
//     readings, ja_text.dart RomajiMemo); a word with several readings keeps all of them, a word without a
//     dictionary reading is marked uncertain and shows no reading;
//   • a span that cuts through the middle of a kanji word the engine read as one unit gets no reading (it cannot be
//     split without guessing); a kana slice is its own reading.
import '../../core/widgets/ja_text.dart';
import '../../romaji/kana_hepburn.dart' show isKanji;
import '../../romaji/romaji_engine.dart';

class JaWord {
  JaWord({required this.start, required this.end, required this.token});
  final int start, end;
  final RomajiToken token;
}

class JaSpanReading {
  JaSpanReading({required this.kana, required this.romaji, required this.uncertain, this.candidates = const []});

  /// Hiragana reading of the span, null when unknown.
  final String? kana;

  /// Modified Hepburn from the engine ('' when unknown).
  final String romaji;
  final bool uncertain;

  /// Several possible readings of a word in the span (hiragana), most frequent first.
  final List<String> candidates;
  bool get ambiguous => candidates.length > 1;
}

bool _hasKanji(String s) => s.runes.any(isKanji);

/// The engine's words of [text] with their offsets (surfaces are laid end to end over the text).
Future<List<JaWord>> jaWords(String text) async {
  final r = await RomajiMemo.of(text);
  final out = <JaWord>[];
  var at = 0;
  for (final t in r.tokens) {
    if (t.surface.isEmpty) continue;
    final i = text.indexOf(t.surface, at);
    if (i < 0) continue;
    out.add(JaWord(start: i, end: i + t.surface.length, token: t));
    at = i + t.surface.length;
  }
  return out;
}

/// Reading of text[s, e) from [words] (see the file header); null when nothing can be said without guessing.
JaSpanReading? spanReading(String text, List<JaWord> words, int s, int e) {
  if (s < 0 || e > text.length || s >= e) return null;
  final kana = StringBuffer();
  final romaji = <String>[];
  var uncertain = false;
  final cands = <String>[];
  var covered = s;
  for (final w in words) {
    if (w.end <= s || w.start >= e) continue;
    if (w.start > covered && text.substring(covered, w.start).trim().isNotEmpty) return null; // a gap the engine skipped
    final cs = w.start < s ? s : w.start, ce = w.end > e ? e : w.end;
    final partial = cs != w.start || ce != w.end;
    final piece = text.substring(cs, ce);
    final t = w.token;
    if (partial) {
      if (!isKana(piece)) return null; // cannot split a kanji word's reading without guessing
      kana.write(toHiragana(piece));
      romaji.add(kanaToHepburn(piece) ?? '');
    } else if (t.reading == null) {
      if (_hasKanji(piece)) uncertain = true;
      if (isKana(piece)) {
        kana.write(toHiragana(piece));
        romaji.add(t.romaji);
      } else if (piece.trim().isNotEmpty && _hasKanji(piece)) {
        return JaSpanReading(kana: null, romaji: '', uncertain: true);
      }
    } else {
      if (t.ambiguous) {
        for (final c in t.candidates) {
          cands.add(toHiragana(c.reading));
        }
      }
      kana.write(toHiragana(t.reading!));
      romaji.add(t.romaji);
      uncertain = uncertain || t.uncertain;
    }
    covered = ce;
  }
  if (kana.isEmpty) return null;
  return JaSpanReading(kana: uncertain ? null : kana.toString(), romaji: romaji.join(' ').trim(), uncertain: uncertain, candidates: cands);
}
