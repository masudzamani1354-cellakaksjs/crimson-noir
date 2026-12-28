// «هوش مصنوعی» / 「AIアシスタント」: the pure parts of the in-scope AI helper (no Flutter), so they are easy to test.
//  • AiSession   — the chat of one side: recent turns + a rolling memory summary (same idea as «مکالمه»'s
//                  converse_memory: the last turns go as they are, older ones are folded into a short summary by the
//                  server and only the summary is sent afterwards).
//  • Reading check — Japanese readings in a reply come from the model (labelled AI). Each 漢字《かな》 pair and each
//                  listed word is compared with the app's own dictionary (JMdict): same reading → "matches the
//                  dictionary", different → flagged with the dictionary's readings, not in the dictionary → stays "AI".
//  • Line split  — which line of a reply is Japanese (RubyLabel) and which is Persian (BidiText).
import '../../core/mode/app_side.dart';

enum AiRole { user, ai }

/// How an AI reading compares with the app's dictionary.
enum ReadingCheck { matches, differs, unchecked }

class AiWord {
  AiWord(this.text, {this.reading, this.check = ReadingCheck.unchecked, this.dictReadings = const []});
  final String text;
  final String? reading;
  ReadingCheck check;
  List<String> dictReadings;
}

/// One reading the model wrote (as furigana or in its word list), after the dictionary check.
class ReadingNote {
  ReadingNote(this.surface, this.reading, this.check, this.dictReadings);
  final String surface;
  final String reading;
  final ReadingCheck check;
  final List<String> dictReadings;
}

/// Opened from a dictionary entry, a slang/کنایه/proverb detail or a laws detail («از هوش مصنوعی بپرس» / 「AIに聞く」).
class AssistantContext {
  const AssistantContext({required this.kind, required this.title, this.text = ''});
  /// dictionary | slang | kinaye | proverb | law | other (the server's context kinds).
  final String kind;
  final String title;
  final String text;
  Map<String, dynamic> toJson() => {'kind': kind, 'title': title, if (text.isNotEmpty) 'text': text};
}

class AiMessage {
  AiMessage.user(this.text, {this.context})
      : role = AiRole.user,
        words = const [],
        offTopic = false,
        refused = false,
        cached = false,
        readings = const [];
  AiMessage.ai(this.text, {this.words = const [], this.offTopic = false, this.refused = false, this.cached = false, this.readings = const []})
      : role = AiRole.ai,
        context = null;
  final AiRole role;
  final String text;
  final List<AiWord> words;
  final bool offTopic, refused, cached;
  final List<ReadingNote> readings;
  final AssistantContext? context;

  bool get isUser => role == AiRole.user;
  int get mismatches => readings.where((r) => r.check == ReadingCheck.differs).length + words.where((w) => w.check == ReadingCheck.differs).length;
}

class AiSessionLimits {
  static const recentTurns = 10; // sent as they are
  static const foldAt = 6; // older turns not yet in the summary → ask the server to fold them
  static const maxFold = 24;
  static const maxTurnChars = 1200;
  static const maxMessageChars = 1500;
}

/// The chat of one side (kept in memory while the app runs).
class AiSession {
  final List<AiMessage> messages = [];
  String summary = '';
  /// How many turns (from the start) are already inside [summary].
  int folded = 0;
  int _pendingFold = 0;

  List<Map<String, String>> _turns() => [
        for (final m in messages)
          {'role': m.isUser ? 'user' : 'ai', 'text': m.text.length > AiSessionLimits.maxTurnChars ? m.text.substring(0, AiSessionLimits.maxTurnChars) : m.text},
      ];

  /// The request body for [message] (the message itself is NOT yet in [messages]).
  Map<String, dynamic> bodyFor(String message, AppSide side, {AssistantContext? context}) {
    final turns = _turns();
    final recentStart = turns.length > AiSessionLimits.recentTurns ? turns.length - AiSessionLimits.recentTurns : 0;
    final older = recentStart > folded ? turns.sublist(folded, recentStart) : const <Map<String, String>>[];
    final fold = older.length >= AiSessionLimits.foldAt ? older.sublist(older.length > AiSessionLimits.maxFold ? older.length - AiSessionLimits.maxFold : 0) : const <Map<String, String>>[];
    _pendingFold = fold.isEmpty ? 0 : older.length;
    return {
      'message': message,
      'side': side == AppSide.ja ? 'ja' : 'fa',
      if (turns.isNotEmpty) 'history': turns.sublist(recentStart),
      if (summary.isNotEmpty) 'summary': summary,
      if (fold.isNotEmpty) 'summary_update': {'previous': summary, 'turns': fold},
      if (context != null) 'context': context.toJson(),
    };
  }

  /// After a successful answer: store the updated summary (when the server made one).
  void applySummary(String? s) {
    if (s != null && s.trim().isNotEmpty && _pendingFold > 0) {
      summary = s.trim();
      folded += _pendingFold;
    }
    _pendingFold = 0;
  }

  void clear() {
    messages.clear();
    summary = '';
    folded = 0;
    _pendingFold = 0;
  }
}

// ----------------------------------------------------------------------------------------------- readings

final _rubyPair = RegExp(r'([\u3400-\u9fff\uf900-\ufaff々]+)《([^》]+)》');
final _hira = RegExp(r'^[\u3041-\u309f]+');
final _kanaOnly = RegExp(r'^[\u3041-\u309f\u30a0-\u30ffー・\s]+$');
final _hasKanji = RegExp(r'[\u3400-\u9fff\uf900-\ufaff々]');

/// Katakana → hiragana, spaces and dots dropped (readings are compared this way).
String hiraOf(String s) => String.fromCharCodes([
      for (final r in s.runes)
        if (r != 0x20 && r != 0x30fb && r != 0x3000) (r >= 0x30a1 && r <= 0x30f6) ? r - 0x60 : r,
    ]);

typedef ReadingLookup = List<String> Function(String surface);

/// Compares an AI [reading] of [base] (+ the kana written right after it, okurigana) with the dictionary.
ReadingNote checkReading(String base, String reading, ReadingLookup lookup, {String after = ''}) {
  final trail = _hira.firstMatch(after)?.group(0) ?? '';
  final max = trail.length > 4 ? 4 : trail.length;
  final r = hiraOf(reading);
  for (var k = max; k >= 0; k--) {
    final okuri = trail.substring(0, k);
    final cands = lookup('$base$okuri');
    if (cands.isEmpty) continue;
    final dict = [for (final c in cands) hiraOf(c)];
    final ok = dict.contains('$r$okuri');
    // the dictionary readings without the okurigana, for display next to the AI one
    final shown = [for (final d in dict) (okuri.isNotEmpty && d.endsWith(okuri)) ? d.substring(0, d.length - okuri.length) : d];
    return ReadingNote(base, reading, ok ? ReadingCheck.matches : ReadingCheck.differs, shown.toSet().toList());
  }
  return ReadingNote(base, reading, ReadingCheck.unchecked, const []);
}

/// Every 漢字《かな》 pair in [reply], checked against the dictionary (each surface once).
List<ReadingNote> checkReplyReadings(String reply, ReadingLookup lookup) {
  final out = <ReadingNote>[];
  final seen = <String>{};
  for (final m in _rubyPair.allMatches(reply)) {
    final base = m.group(1)!, reading = m.group(2)!;
    if (!seen.add('$base|$reading')) continue;
    out.add(checkReading(base, reading, lookup, after: reply.substring(m.end)));
  }
  return out;
}

/// Fills [AiWord.check] for each listed word with a reading.
void checkWords(List<AiWord> words, ReadingLookup lookup) {
  for (final w in words) {
    final r = w.reading;
    if (r == null || r.isEmpty || !_hasKanji.hasMatch(w.text)) continue;
    final cands = lookup(w.text);
    if (cands.isEmpty) continue;
    final dict = [for (final c in cands) hiraOf(c)];
    w.dictReadings = dict.toSet().toList();
    w.check = dict.contains(hiraOf(r)) ? ReadingCheck.matches : ReadingCheck.differs;
  }
}

/// The server's answer → a message (readings checked when a dictionary is there).
AiMessage messageFromJson(Map<String, dynamic> j, {ReadingLookup? lookup}) {
  final reply = (j['reply'] as String? ?? '').trim();
  final words = <AiWord>[
    for (final w in (j['words'] as List? ?? const []))
      if (w is Map && (w['text'] as String? ?? '').trim().isNotEmpty)
        AiWord((w['text'] as String).trim(), reading: (w['reading'] as String?)?.trim().isEmpty == true ? null : (w['reading'] as String?)?.trim()),
  ];
  final look = lookup ?? (_) => const <String>[];
  final notes = checkReplyReadings(reply, look);
  checkWords(words, look);
  return AiMessage.ai(
    reply,
    words: words,
    offTopic: j['off_topic'] == true,
    refused: j['refused'] == 'slur',
    cached: j['cached'] == true,
    readings: notes,
  );
}

// ----------------------------------------------------------------------------------------------- lines

final _ja = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff々]');
final _fa = RegExp(r'[\u0600-\u06ff\ufb50-\ufdff\ufe70-\ufeff]');

enum LineKind { japanese, persian, blank }

class ReplyLine {
  const ReplyLine(this.text, this.kind);
  final String text;
  final LineKind kind;
}

/// Splits a reply into lines: a line with furigana or mostly Japanese is Japanese (RubyLabel, tap → dictionary);
/// the rest is Persian/Latin (BidiText; furigana inside it shown as 漢字（かな）).
List<ReplyLine> splitReply(String reply) {
  final out = <ReplyLine>[];
  for (final raw in reply.split('\n')) {
    final t = raw.trimRight();
    if (t.trim().isEmpty) {
      if (out.isNotEmpty && out.last.kind != LineKind.blank) out.add(const ReplyLine('', LineKind.blank));
      continue;
    }
    final plain = t.replaceAllMapped(_rubyPair, (m) => m.group(1)!);
    final j = _ja.allMatches(plain).length, f = _fa.allMatches(plain).length;
    out.add(ReplyLine(t, j > 0 && j >= f ? LineKind.japanese : LineKind.persian));
  }
  while (out.isNotEmpty && out.last.kind == LineKind.blank) {
    out.removeLast();
  }
  return out;
}

/// Words of a Japanese line that can be looked up: the furigana bases (+ okurigana) and the listed words in it.
List<String> lookupWordsOf(String line, List<AiWord> words) {
  final out = <String>[];
  for (final m in _rubyPair.allMatches(line)) {
    final okuri = _hira.firstMatch(line.substring(m.end))?.group(0) ?? '';
    final base = m.group(1)!;
    out.add(okuri.isNotEmpty && okuri.length <= 3 ? '$base$okuri' : base);
  }
  final plain = line.replaceAllMapped(_rubyPair, (m) => m.group(1)!);
  for (final w in words) {
    if (plain.contains(w.text)) out.add(w.text);
  }
  return out.toSet().toList();
}

/// True for a kana-only string (no reading needed).
bool isKanaOnly(String s) => _kanaOnly.hasMatch(s);
