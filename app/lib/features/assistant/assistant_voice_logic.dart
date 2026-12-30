// The pure parts of the AI helper's voice features (no Flutter, easy to test).
//  • speechUnits — an AI answer cut into sentences, each in ONE language: Japanese runs go to the Japanese engine,
//                  Persian runs to the Persian engine (one engine per utterance). Furigana from the answer is used as
//                  the spoken reading ONLY where the reading matched the app's dictionary; elsewhere the kanji is
//                  left for the engine's own reader (Mecari). Latin-only bits (N5, JLPT, romaji) are not read aloud.
//  • practicePhrases — the sentences of the language the user is learning (for «بگو و مقایسه کن» / 「まねして言う」).
//  • sttLangFor — which language the mic listens in by default (practice: the language being learned).
import 'assistant_logic.dart';

final _rubyPair = RegExp(r'([\u3400-\u9fff\uf900-\ufaff々]+)《([^》]+)》');
final _jaChar = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff々ー]');
final _faChar = RegExp(r'[\u0621-\u063a\u0641-\u064a\u067e\u0686\u0698\u06a9\u06af\u06cc\u06c0\u0622\ufb50-\ufdff\ufe70-\ufeff]');
final _sentenceEnd = RegExp(r'[。！？!?؟.]');

/// One sentence of an answer, in one language.
class SpeechUnit {
  const SpeechUnit({required this.lang, required this.display, required this.speak, required this.line});
  /// 'ja' | 'fa'
  final String lang;
  /// As written in the answer (furigana markup kept, for highlighting).
  final String display;
  /// What the engine reads.
  final String speak;
  /// Index of the answer line ([splitReply]) it belongs to.
  final int line;
  @override
  String toString() => '$lang:$speak';
}

/// 漢字《かな》 → the kana when the dictionary agreed with it, else the kanji (the engine reads it with Mecari).
String spokenJapanese(String s, List<ReadingNote> notes) {
  final ok = <String>{for (final n in notes) if (n.check == ReadingCheck.matches) '${n.surface}|${hiraOf(n.reading)}'};
  return s.replaceAllMapped(_rubyPair, (m) => ok.contains('${m.group(1)}|${hiraOf(m.group(2)!)}') ? m.group(2)! : m.group(1)!);
}

String? _scriptOf(String ch) {
  if (_jaChar.hasMatch(ch)) return 'ja';
  if (_faChar.hasMatch(ch)) return 'fa';
  return null; // neutral: spaces, digits, punctuation, Latin, brackets
}

/// Splits one line into runs of one script. Neutral characters stay with the run they follow (a leading neutral
/// stretch goes with the first run). Furigana markup is kept inside Japanese runs.
List<(String, String)> languageRuns(String line) {
  // protect ruby pairs so the reading inside 《》 never starts a run of its own
  final tokens = <String>[];
  var i = 0;
  for (final m in _rubyPair.allMatches(line)) {
    for (final r in line.substring(i, m.start).runes) {
      tokens.add(String.fromCharCode(r));
    }
    tokens.add(m.group(0)!);
    i = m.end;
  }
  for (final r in line.substring(i).runes) {
    tokens.add(String.fromCharCode(r));
  }
  final runs = <(String?, StringBuffer)>[];
  for (final t in tokens) {
    final sc = t.length > 1 ? 'ja' : _scriptOf(t);
    if (runs.isEmpty) {
      runs.add((sc, StringBuffer(t)));
    } else if (sc == null || runs.last.$1 == sc) {
      runs.last.$2.write(t);
    } else if (runs.last.$1 == null) {
      runs[runs.length - 1] = (sc, runs.last.$2..write(t));
    } else {
      runs.add((sc, StringBuffer(t)));
    }
  }
  return [
    for (final r in runs)
      if (r.$1 != null && r.$2.toString().trim().isNotEmpty) (r.$1!, r.$2.toString()),
  ];
}

/// Cuts a run at sentence ends (the end mark stays with its sentence).
List<String> _sentences(String run) {
  final out = <String>[];
  var start = 0;
  for (final m in _sentenceEnd.allMatches(run)) {
    // a '.' inside a number (1.5) or a Latin abbreviation is not a sentence end
    if (m.group(0) == '.' && m.end < run.length && RegExp(r'[0-9A-Za-z]').hasMatch(run[m.end])) continue;
    out.add(run.substring(start, m.end));
    start = m.end;
  }
  if (start < run.length) out.add(run.substring(start));
  return [for (final s in out) if (s.trim().isNotEmpty) s];
}

/// Drops quote marks left at the edges of a run («が» → が) and a bracket pair that wraps the whole sentence
/// (「わたしの本」 → わたしの本); brackets inside a sentence (「エ」の音です) stay.
String _trimEdges(String s) {
  var t = s.trim().replaceAll(RegExp(r'^[«»"\s]+|[«»"\s]+$'), '').trim();
  const pairs = {'「': '」', '『': '』', '(': ')', '（': '）'};
  for (final e in pairs.entries) {
    if (t.startsWith(e.key) && t.endsWith(e.value) && t.indexOf(e.value) == t.length - e.value.length) t = t.substring(e.key.length, t.length - e.value.length).trim();
  }
  // a lone closing/opening bracket left by the run split
  if (RegExp(r'^[」』）)]').hasMatch(t)) t = t.substring(1).trim();
  if (RegExp(r'[「『（(]$').hasMatch(t)) t = t.substring(0, t.length - 1).trim();
  return t;
}

/// The whole answer as sentences to read, in order.
List<SpeechUnit> speechUnits(AiMessage m) {
  final out = <SpeechUnit>[];
  final lines = splitReply(m.text);
  for (var li = 0; li < lines.length; li++) {
    final l = lines[li];
    if (l.kind == LineKind.blank) continue;
    for (final (lang, run) in languageRuns(l.text)) {
      for (final s in _sentences(run)) {
        // quote marks and brackets left over at the edges of a run are not part of the sentence
        final display = _trimEdges(s);
        if (display.isEmpty) continue;
        final speak = lang == 'ja' ? spokenJapanese(display, [...m.readings, for (final w in m.words) if (w.reading != null) ReadingNote(w.text, w.reading!, w.check, w.dictReadings)]) : display;
        // nothing to say once the brackets/punctuation are gone
        final letters = lang == 'ja' ? _jaChar.allMatches(speak).length : _faChar.allMatches(speak).length;
        if (letters == 0) continue;
        out.add(SpeechUnit(lang: lang, display: display, speak: speak.replaceAll(RegExp(r'[「」『』（）()《》«»]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim(), line: li));
      }
    }
  }
  return out;
}

/// Sentences in the language being learned (fa side learns Japanese, ja side learns Persian), each once.
List<SpeechUnit> practicePhrases(AiMessage m, {required bool jaSide}) {
  final want = jaSide ? 'fa' : 'ja';
  final seen = <String>{};
  return [
    for (final u in speechUnits(m))
      if (u.lang == want && u.speak.length <= 120 && seen.add(u.speak)) u,
  ];
}

/// The mic's default language. Hands-free speaking practice: the language the side is learning (fa side →
/// Japanese, ja side → Persian). Typing-by-voice into the chat: the user's own language (questions are usually
/// asked in it). The user's last pick wins over both (saved).
String sttLangFor({required bool jaSide, bool practice = false}) => practice ? (jaSide ? 'fa' : 'ja') : (jaSide ? 'ja' : 'fa');

final _boundary = RegExp(r'[。！？!?؟.\n]');

/// While an answer streams: the part whose sentences have ended (up to the last sentence end or line break), so the
/// voice never reads a sentence that is still being written. A '.' counts only when something follows it (1.5, N5.).
/// An unclosed reading (漢字《か…) is cut off first.
String stableSpeechPrefix(String raw) {
  var t = raw;
  final open = t.lastIndexOf('《');
  if (open >= 0 && t.indexOf('》', open) < 0) t = t.substring(0, open);
  for (var p = t.length - 1; p >= 0; p--) {
    final c = t[p];
    if (!_boundary.hasMatch(c)) continue;
    if (c == '.' || c == '!' || c == '?') {
      if (p + 1 >= t.length) continue; // may be "1." of "1.5" or more "!!!" coming
      if (!RegExp(r'\s').hasMatch(t[p + 1])) continue;
    }
    return t.substring(0, p + 1);
  }
  return '';
}
