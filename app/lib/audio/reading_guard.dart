// Kanji readings before ANY speech synthesis (goal: 100 % correct readings, the engine never guesses).
//
// For a text to be spoken, [ReadingGuard.plan] builds:
//   expected — the full reading (hiragana) from, in order: the correction dictionary
//              (assets/voice/reading_corrections.json: names and known exceptions), then Google Mecari's readings
//              (bundled content: precomputed; free text: the on-device Mecari model when it is downloaded);
//   kanaText — the same text with every kanji / digit / Latin word replaced by that reading (kana words, particles
//              and punctuation unchanged), which an engine can only read one way.
// The VOICEVOX worker (voicevox_device.dart) synthesises the original text when Open JTalk's own reading
// (the AudioQuery morae) matches [expected], keeping its natural accent, and the kana text otherwise.
// Without a reading for some kanji word (no Mecari model, no dictionary entry) the plan says so ([complete]
// false) and only the dictionary's corrections are applied: nothing is invented.
import 'dart:convert';

import 'package:flutter/services.dart';

import '../features/readings/mecari/mecari_models.dart';
import '../romaji/kana_hepburn.dart';

class ReadingCorrection {
  const ReadingCorrection(this.surface, this.kana, {this.note = ''});
  final String surface;
  final String kana;
  final String note;
}

/// The correction dictionary: exact surfaces with their only correct reading in this app's content (names,
/// counters, words engines misread). Longest surface wins.
class ReadingCorrections {
  ReadingCorrections(List<ReadingCorrection> entries) : entries = [...entries]..sort((a, b) => b.surface.length.compareTo(a.surface.length));
  final List<ReadingCorrection> entries;

  static const asset = 'assets/voice/reading_corrections.json';
  static ReadingCorrections? _cached;
  static ReadingCorrections get cachedOrEmpty => _cached ?? ReadingCorrections(const []);

  static ReadingCorrections parse(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return ReadingCorrections([
      for (final e in (j['entries'] as List).cast<Map>()) ReadingCorrection(e['surface'] as String, e['kana'] as String, note: e['note'] as String? ?? ''),
    ]);
  }

  static Future<ReadingCorrections> load([AssetBundle? bundle]) async {
    if (_cached != null) return _cached!;
    try {
      return _cached = parse(await (bundle ?? rootBundle).loadString(asset));
    } catch (_) {
      return _cached = ReadingCorrections(const []);
    }
  }

  /// The correction covering offset [i] of [text] (longest first), or null.
  ReadingCorrection? at(String text, int i) {
    for (final e in entries) {
      if (e.surface.isNotEmpty && text.startsWith(e.surface, i)) return e;
    }
    return null;
  }
}

class ReadingPlan {
  const ReadingPlan(this.text, this.expected, this.kanaText, {required this.complete, this.corrected = 0});
  final String text;

  /// Full reading in hiragana (null when some kanji word has no known reading).
  final String? expected;

  /// [text] with kanji / digit / Latin words written in kana.
  final String kanaText;

  /// Every word has a reading (dictionary or Mecari).
  final bool complete;

  /// How many dictionary corrections were applied.
  final int corrected;

  bool get changesText => kanaText != text;
}

final RegExp _needsReading = RegExp(r'[\u3400-\u9FFF\uF900-\uFAFF々〆0-9０-９A-Za-zＡ-Ｚａ-ｚ]');
final RegExp _kanaOnly = RegExp(r'^[\u3041-\u3096\u30A1-\u30FAー・\s、。！？!?「」『』（）()…〜～,.\-]*$');

class ReadingGuard {
  /// Builds the plan from the dictionary and a Mecari analysis of exactly [text] (may be null).
  static ReadingPlan plan(String text, {MecariAnalysis? mecari, ReadingCorrections? corrections}) {
    final dict = corrections ?? ReadingCorrections.cachedOrEmpty;
    final exp = StringBuffer();
    final out = StringBuffer();
    var complete = true;
    var corrected = 0;
    final toks = (mecari != null && mecari.text == text) ? mecari.tokens : const <MecariToken>[];
    var ti = 0;
    var i = 0;
    while (i < text.length) {
      final c = dict.at(text, i);
      if (c != null) {
        exp.write(toHiragana(c.kana));
        out.write(toHiragana(c.kana));
        corrected++;
        i += c.surface.length;
        continue;
      }
      // the Mecari token starting here (tokens are UTF-16 offsets into text)
      while (ti < toks.length && toks[ti].end <= i) {
        ti++;
      }
      final t = ti < toks.length && toks[ti].start == i ? toks[ti] : null;
      if (t != null && !_overlapsCorrection(dict, text, t.start, t.end)) {
        final needs = _needsReading.hasMatch(t.surface);
        if (needs) {
          if (t.reading != null && t.reading!.isNotEmpty) {
            exp.write(t.reading);
            out.write(t.reading);
          } else {
            complete = false;
            out.write(t.surface);
          }
        } else {
          exp.write(t.surface);
          out.write(t.surface);
        }
        i = t.end;
        continue;
      }
      // no token: one character as it is
      final ch = String.fromCharCode(text.codeUnitAt(i));
      if (_needsReading.hasMatch(ch)) complete = false;
      exp.write(ch);
      out.write(ch);
      i++;
    }
    return ReadingPlan(text, complete ? exp.toString() : null, out.toString(), complete: complete, corrected: corrected);
  }

  static bool _overlapsCorrection(ReadingCorrections d, String text, int s, int e) {
    for (var k = s; k < e; k++) {
      if (d.at(text, k) != null) return true;
    }
    return false;
  }

  /// True when the text has nothing that needs a reading (kana and punctuation only).
  static bool kanaOnly(String text) => _kanaOnly.hasMatch(text);
}

// ------------------------------------------------------------------------------------------------ comparison

const _vowelOf = {
  'ア': 'a', 'カ': 'a', 'ガ': 'a', 'サ': 'a', 'ザ': 'a', 'タ': 'a', 'ダ': 'a', 'ナ': 'a', 'ハ': 'a', 'バ': 'a', 'パ': 'a', 'マ': 'a', 'ヤ': 'a', 'ラ': 'a', 'ワ': 'a', 'ャ': 'a', 'ァ': 'a',
  'イ': 'i', 'キ': 'i', 'ギ': 'i', 'シ': 'i', 'ジ': 'i', 'チ': 'i', 'ヂ': 'i', 'ニ': 'i', 'ヒ': 'i', 'ビ': 'i', 'ピ': 'i', 'ミ': 'i', 'リ': 'i', 'ィ': 'i',
  'ウ': 'u', 'ク': 'u', 'グ': 'u', 'ス': 'u', 'ズ': 'u', 'ツ': 'u', 'ヅ': 'u', 'ヌ': 'u', 'フ': 'u', 'ブ': 'u', 'プ': 'u', 'ム': 'u', 'ユ': 'u', 'ル': 'u', 'ュ': 'u', 'ゥ': 'u', 'ヴ': 'u',
  'エ': 'e', 'ケ': 'e', 'ゲ': 'e', 'セ': 'e', 'ゼ': 'e', 'テ': 'e', 'デ': 'e', 'ネ': 'e', 'ヘ': 'e', 'ベ': 'e', 'ペ': 'e', 'メ': 'e', 'レ': 'e', 'ェ': 'e',
  'オ': 'o', 'コ': 'o', 'ゴ': 'o', 'ソ': 'o', 'ゾ': 'o', 'ト': 'o', 'ド': 'o', 'ノ': 'o', 'ホ': 'o', 'ボ': 'o', 'ポ': 'o', 'モ': 'o', 'ヨ': 'o', 'ロ': 'o', 'ヲ': 'o', 'ョ': 'o', 'ォ': 'o',
};
const _vowelMora = {'a': 'ア', 'i': 'イ', 'u': 'ウ', 'e': 'エ', 'o': 'オ'};

/// Canonical morae of a reading for comparison: katakana, small kana joined to the previous mora, long vowels
/// (ー, おう/おお, えい) as the plain vowel, and the particle spellings は/へ/を equal to わ/え/お and づ/ぢ to ず/じ.
/// Consonants count (こえ ≠ ごえ, いかり ≠ おこり).
List<String> canonicalMorae(String kana) {
  final k = toKatakana(kana);
  final out = <String>[];
  String? lastVowel;
  for (final r in k.runes) {
    var c = String.fromCharCode(r);
    if ('ャュョァィゥェォヮ'.contains(c) && out.isNotEmpty) {
      out[out.length - 1] = out.last + c;
      lastVowel = _vowelOf[c] ?? lastVowel;
      continue;
    }
    if (c == 'ー') {
      if (lastVowel != null) out.add(_vowelMora[lastVowel]!);
      continue;
    }
    if (c == 'ン' || c == 'ッ') {
      out.add(c);
      lastVowel = null;
      continue;
    }
    final v = _vowelOf[c];
    if (v == null) continue; // punctuation, spaces, symbols
    c = switch (c) { 'ヲ' => 'オ', 'ヅ' => 'ズ', 'ヂ' => 'ジ', 'ワ' => 'ハ', 'ヘ' => 'エ', _ => c };
    // long vowels written with a vowel kana: おう → おお, えい → ええ (as spoken)
    if (lastVowel == 'o' && c == 'ウ') c = 'オ';
    if (lastVowel == 'e' && c == 'イ') c = 'エ';
    out.add(c);
    lastVowel = v;
  }
  // the particle spelling は ~ わ and へ ~ え: compare with わ→は and へ→え folded (done above), so both sides match
  return [for (final m in out) m == 'ワ' ? 'ハ' : m];
}

/// True when two readings say the same morae ([canonicalMorae]).
bool sameReading(String a, String b) {
  final x = canonicalMorae(a), y = canonicalMorae(b);
  if (x.length != y.length) return false;
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

/// The reading Open JTalk chose, from an AudioQuery's morae (katakana mora texts, pauses skipped).
String queryReading(Map<String, dynamic> q) {
  final b = StringBuffer();
  for (final ap in (q['accent_phrases'] ?? q['accentPhrases']) as List) {
    for (final m in (ap as Map)['moras'] as List) {
      b.write((m as Map)['text'] as String);
    }
  }
  return b.toString();
}
