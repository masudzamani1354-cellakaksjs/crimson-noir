// Synchronous romaji analysis: morphemes (from the kuromoji IPADIC analyzer) -> word tokens with
// dictionary readings -> Modified Hepburn. Pure Dart; runs inside the engine's worker isolate.
import 'compound_readings.g.dart';
import 'counter_readings.g.dart';
import 'kana_hepburn.dart';
import 'reading_tables.g.dart';

/// One morpheme from the analyzer (IPADIC feature columns).
class Morph {
  Morph({
    required this.surface,
    required this.pos,
    this.pos1 = '*',
    this.pos2 = '*',
    this.cform = '*',
    this.basic = '*',
    this.reading,
    this.known = true,
  });

  factory Morph.fromKuromoji(Map<String, dynamic> m) {
    String s(String k) => (m[k] as String?) ?? '*';
    final r = m['reading'] as String?;
    return Morph(
      surface: s('surface_form'),
      pos: s('pos'),
      pos1: s('pos_detail_1'),
      pos2: s('pos_detail_2'),
      cform: s('conjugated_form'),
      basic: s('basic_form'),
      reading: (r == null || r == '*' || r.isEmpty) ? null : r,
      known: m['word_type'] == 'KNOWN',
    );
  }

  final String surface;
  final String pos;
  final String pos1;
  final String pos2;
  final String cform;
  final String basic;
  final String? reading;
  final bool known;

  bool get inflecting => pos == '動詞' || pos == '形容詞' || pos == '助動詞';
}

/// One possible reading of an ambiguous word (all of them come from JMdict, never guessed).
class ReadingCand {
  ReadingCand(this.reading, this.romaji, this.lemma, this.dictReading);

  /// Reading of the whole token, katakana (開いた -> アイタ).
  final String reading;
  final String romaji;

  /// JMdict written form to look the meaning up by (開いた -> 開く; 何で -> 何で or 何).
  final String lemma;

  /// Hiragana reading of [lemma] for this candidate (あく), selects the JMdict entry and senses.
  final String dictReading;

  List<Object?> toWire() => [reading, romaji, lemma, dictReading];
  static ReadingCand fromWire(List<Object?> w) => ReadingCand(w[0] as String, w[1] as String, w[2] as String, w[3] as String);
}

/// A word-level token produced by the engine (plain data so it can cross isolates).
class CoreToken {
  CoreToken(this.surface, this.reading, this.romaji, this.uncertain, {this.kind = TokenKind.word, this.lemma, this.pos, this.cands, this.rule});
  final String surface;
  final String? lemma; // dictionary form of the word's head morpheme (食べ -> 食べる)
  final String? pos; // IPADIC part of speech of the head morpheme
  String? reading; // katakana
  String romaji;
  bool uncertain;
  final TokenKind kind;

  /// Two or more JMdict readings that fit here (most frequent first); null when the reading is
  /// certain. While set, [romaji] is all of them joined by '/'.
  List<ReadingCand>? cands;

  /// Name of the certain context rule that fixed the reading ('nan+counter', 'tsuitachi', ...).
  String? rule;

  bool get ambiguous => cands != null && cands!.length > 1;

  /// Fix the reading to candidate [i] (a certain rule or a context choice).
  void choose(int i, String rule) {
    final c = cands![i];
    reading = c.reading;
    romaji = c.romaji;
    cands = null;
    this.rule = rule;
  }

  List<Object?> toWire() => [surface, reading, romaji, uncertain, kind.index, lemma, pos, cands?.map((c) => c.toWire()).toList(), rule];
  static CoreToken fromWire(List<Object?> w) => CoreToken(
    w[0] as String,
    w[1] as String?,
    w[2] as String,
    w[3] as bool,
    kind: TokenKind.values[w[4] as int],
    lemma: w[5] as String?,
    pos: w[6] as String?,
    cands: (w[7] as List?)?.map((x) => ReadingCand.fromWire((x as List).cast<Object?>())).toList(),
    rule: w[8] as String?,
  );
}

enum TokenKind { word, punct, space }

const Map<String, String> punctMap = {
  '。': '.',
  '、': ',',
  '！': '!',
  '？': '?',
  '：': ':',
  '；': ';',
  '，': ',',
  '．': '.',
  '（': '(',
  '）': ')',
  '［': '[',
  '］': ']',
  '｛': '{',
  '｝': '}',
  '〜': '~',
  '～': '~',
  '・': '·',
  '…': '…',
  '‥': '‥',
  '　': ' ',
  '「': '「',
  '」': '」',
  '『': '『',
  '』': '』',
  '【': '[',
  '】': ']',
  '〈': '<',
  '〉': '>',
  '《': '«',
  '》': '»',
  '♪': '♪',
  '〇': '0',
};

const Map<String, String> _compoundParticles = {
  'によって': 'ni yotte',
  'により': 'ni yori',
  'について': 'ni tsuite',
  'にとって': 'ni totte',
  'として': 'to shite',
  'に対して': 'ni taishite',
  'に関して': 'ni kanshite',
  'において': 'ni oite',
  'に従って': 'ni shitagatte',
  'に沿って': 'ni sotte',
  'によると': 'ni yoru to',
  'によれば': 'ni yoreba',
};

const String _numeralChars = '〇一二三四五六七八九十百千万何';

String _toAsciiWidth(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0xFF01 && r <= 0xFF5E) {
      b.writeCharCode(r - 0xFEE0);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// 0..9999 -> kanji numerals (for counter lookup of "3人" -> 三人).
String? _intToKanji(int n) {
  if (n < 0 || n > 9999) return null;
  if (n == 0) return '〇';
  const d = ['', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
  final b = StringBuffer();
  void unit(int v, String u) {
    if (v == 0) return;
    if (v > 1) b.write(d[v]);
    b.write(u);
  }

  unit(n ~/ 1000, '千');
  unit((n ~/ 100) % 10, '百');
  unit((n ~/ 10) % 10, '十');
  if (n % 10 > 0) b.write(d[n % 10]);
  return b.toString();
}

class _Group {
  _Group(Morph m) : morphs = [m];
  final List<Morph> morphs;
  bool hyphenSuffix = false;

  /// Set when two analyzer words were joined as one JMdict compound ('振り|仮名').
  String? pairKey;
  Morph get head => morphs.first;
  Morph get last => morphs.last;
  String get surface => morphs.map((m) => m.surface).join();
}

bool _isPunct(Morph m) => m.pos == '記号' || punctMap.containsKey(m.surface);
bool _isSpace(Morph m) => m.surface.trim().isEmpty;
bool _isNumber(Morph m) => m.pos == '名詞' && m.pos1 == '数';

/// Should [m] be written together with the current word group [g]?
bool _attaches(_Group g, Morph m) {
  final prev = g.last;
  if (_isPunct(prev) || _isSpace(prev)) return false;
  if (prev.pos == '接頭詞') return true; // お茶, ご飯
  final headInflects = g.morphs.any((x) => x.pos == '動詞' || x.pos == '形容詞') || prev.pos == '助動詞';
  switch (m.pos) {
    case '助動詞':
      if (m.basic == 'だ' || m.basic == 'です') {
        // copula is its own word (gakusei desu), except inside a copula chain (deshita)
        return prev.pos == '助動詞' && (prev.basic == 'だ' || prev.basic == 'です');
      }
      return headInflects;
    case '助詞':
      // では, には, とは: case particle + topic は written as one word (dewa, niwa)
      if (m.surface == 'は' && m.pos1 == '係助詞' && g.morphs.every((x) => x.pos == '助詞' && x.pos1 == '格助詞')) {
        return true;
      }
      if (m.pos1 == '接続助詞' && const {'て', 'で', 'ば', 'ちゃ', 'じゃ'}.contains(m.surface)) return headInflects;
      return false;
    case '動詞':
      return m.pos1 == '接尾'; // させ, られ
    case '形容詞':
      return m.pos1 == '接尾'; // っぽい
    case '名詞':
      if (m.pos1 == '数') return _isNumber(prev);
      if (m.pos1 == '接尾') return true;
      if (m.surface == '月' && _isNumber(prev)) return true; // 4月: IPADIC reads 月 after digits as つき
      return false;
  }
  return false;
}

/// Run the engine over analyzer morphemes for one chunk of text (no 、。 handling needed here).
List<CoreToken> wordsFromMorphs(List<Morph> morphs) {
  final groups = <_Group>[];
  for (final m in morphs) {
    if (groups.isNotEmpty && _attaches(groups.last, m)) {
      if (m.pos == '名詞' && m.pos1 == '接尾' && m.pos2 == '人名') groups.last.hyphenSuffix = true;
      groups.last.morphs.add(m);
    } else {
      groups.add(_Group(m));
    }
  }
  // Common compounds the analyzer splits into two noun words (振り仮名, 旅行会社): one word, JMdict reading.
  for (var i = 0; i + 1 < groups.length; i++) {
    final a = groups[i], b = groups[i + 1];
    bool nounish(_Group g) => g.morphs.every((m) => m.pos == '名詞' || m.pos == '接頭詞' || m.pos == '動詞' && m.cform == '連用形');
    final key = '${a.surface}|${b.surface}';
    final unknownJoin = (a.morphs.any((m) => m.reading == null) || b.morphs.any((m) => m.reading == null)) &&
        compoundReadings.containsKey('${a.surface}${b.surface}');
    if (unknownJoin && nounish(a) && nounish(b)) {
      // 試 (unknown) + 着 → 試着 しちゃく: JMdict knows the whole word
      a.morphs.addAll(b.morphs);
      groups.removeAt(i + 1);
      continue;
    }
    if (compoundPairReadings.containsKey(key) && nounish(a) && nounish(b)) {
      a.morphs.addAll(b.morphs);
      a.pairKey = key;
      groups.removeAt(i + 1);
    }
  }
  final out = [
    for (final g in groups)
      for (final t in _groupToTokens(g))
        t.kind == TokenKind.word
            ? CoreToken(
                t.surface,
                t.reading,
                t.romaji,
                t.uncertain,
                lemma: _lemmaOf(g),
                pos: g.morphs.firstWhere((m) => m.pos != '接頭詞', orElse: () => g.head).pos,
                cands: t.cands,
                rule: t.rule,
              )
            : t,
  ];
  applyContextRules(out);
  return out;
}

/// Certain context rules (each one unit-tested). Anything they do not cover stays ambiguous.
///  * 何 + だ/です/の/と/ど -> なん (何だ, 何です, 何の, 何と言った, 何ど…), except 何と何 (nani to nani,
///    also when IPADIC took 何と as the adverb なんと)
///  * `<number>月` + 一日 -> ついたち (四月一日 shigatsu tsuitachi)
///  * a verb reading JMdict marks as fixed-expression only (入る いる, idiomOnlyReadings) is dropped
///    unless a verb stem (聞き|入る) or a JMdict expression start (堂に, 悦に, 念の) comes right
///    before it: 部屋に入って = haitte, certain; 堂に入っている keeps haitte / itte
/// (何 + counter -> なん is applied while reading the counter compound; 何で stays ambiguous.)
void applyContextRules(List<CoreToken> ts) {
  CoreToken? word(int i) => (i >= 0 && i < ts.length && ts[i].kind == TokenKind.word) ? ts[i] : null;
  for (var i = 0; i < ts.length; i++) {
    final t = ts[i];
    if (t.surface == '何と' && t.pos == '副詞' && !t.ambiguous) {
      // IPADIC reads 何と as the adverb なんと; in 何と何 ("what and what") it is なに + と.
      final n = word(i + 1);
      if (n != null && n.surface.startsWith('何')) {
        t.reading = 'ナニト';
        t.romaji = 'nani to';
        t.rule = 'nani-to-nani';
      }
      continue;
    }
    if (!t.ambiguous) continue;
    final idiom = t.pos == '動詞' ? idiomOnlyReadings[t.lemma] : null;
    if (idiom != null) {
      final prev = word(i - 1);
      final afterStem = prev != null && prev.pos == '動詞' && !RegExp(r'[てでただ]$').hasMatch(prev.surface);
      final before = ts.take(i).map((x) => x.surface).join();
      for (final MapEntry(key: hira, value: prefixes) in idiom.entries) {
        if (afterStem || prefixes.any(before.endsWith)) continue;
        t.cands!.removeWhere((c) => c.dictReading == hira);
      }
      if (t.cands!.length == 1) {
        t.choose(0, 'idiom-only:${t.lemma}');
      } else {
        t.romaji = t.cands!.map((c) => c.romaji).join('/');
        t.reading = t.cands!.first.reading;
      }
      continue;
    }
    if (t.surface == '何') {
      final n = word(i + 1);
      const after = ['だ', 'です', 'の', 'と', 'ど'];
      if (n != null && after.any(n.surface.startsWith)) {
        final nn = word(i + 2);
        final naniToNani = n.surface == 'と' && nn != null && nn.surface.startsWith('何');
        final k = t.cands!.indexWhere((c) => c.reading == 'ナン');
        if (!naniToNani && k >= 0) t.choose(k, 'nan-before-${after.firstWhere(n.surface.startsWith)}');
      }
      continue;
    }
    if (const {'一日', '1日', '１日'}.contains(t.surface)) {
      final p = word(i - 1);
      final k = t.cands!.indexWhere((c) => c.reading == 'ツイタチ');
      if (p != null && k >= 0 && RegExp(r'^([0-9０-９]{1,2}|[一二三四五六七八九十]{1,3}|何)月$').hasMatch(p.surface)) {
        t.choose(k, 'tsuitachi');
      }
    }
  }
}

/// Reading of one morpheme (katakana) with JmdictFurigana boundary marks when they matter.
String? _morphReading(Morph m) {
  String? r = m.reading;
  if (r == null && isKana(m.surface)) r = toKatakana(m.surface); // kana spells its own reading
  if (r == null) return null;
  return _marked(m.surface, r) ?? r;
}

/// [reading] of [form] with its '|' marks from the boundary table, or null when none apply.
String? _marked(String form, String reading) {
  final list = boundaryReadings[form];
  if (list == null) return null;
  final h = toHiragana(reading);
  for (final m in list) {
    if (m.replaceAll('|', '') == h) return toKatakana(m);
  }
  return null;
}

class _Rendered {
  _Rendered(this.romaji, this.reading, this.uncertain, this.hasReading);
  final String romaji;
  final String reading;
  final bool uncertain;
  final bool hasReading;
}

/// Romaji of a word group from one reading per morpheme (null = no reading for that morpheme).
_Rendered _render(_Group g, List<String?> readings) {
  final pieces = <String>[];
  final reading = StringBuffer();
  var kanaRun = StringBuffer();
  var uncertain = false;
  var hasReading = true;

  void flushKana({bool verbFinal = false}) {
    if (kanaRun.isEmpty) return;
    final r = readingToHepburn(kanaRun.toString(), isGodanUVerb: verbFinal);
    if (r == null) {
      uncertain = true;
    } else {
      pieces.add(r);
    }
    kanaRun = StringBuffer();
  }

  for (var i = 0; i < g.morphs.length; i++) {
    final m = g.morphs[i];
    final r = readings[i];
    if (r == '') continue; // folded into an earlier morpheme's reading (counter compounds)
    final ascii = _toAsciiWidth(m.surface);
    if (r == null && RegExp(r'^[\x21-\x7E]+$').hasMatch(ascii)) {
      flushKana();
      pieces.add(ascii);
      reading.write(ascii);
      continue;
    }
    if (r == null || !isKana(r.replaceAll('|', ''))) {
      uncertain = true;
      hasReading = false;
      continue;
    }
    reading.write(r.replaceAll('|', ''));
    // A prefix and a suffix are their own morphemes: no long vowel across them (お家 = ouchi).
    if (i > 0 && kanaRun.isNotEmpty && (g.morphs[i - 1].pos == '接頭詞' || m.pos1 == '接尾')) kanaRun.write('|');
    kanaRun.write(r);
  }
  final last = g.last;
  flushKana(verbFinal: last.pos == '動詞' && last.cform == '基本形');
  if (uncertain || pieces.isEmpty) return _Rendered(g.surface, reading.toString(), true, hasReading);

  var rom = pieces.join(' ');
  // Particles: は→wa, へ→e, を→o (only when the analyzer says it is a particle).
  if (g.morphs.every((m) => m.pos == '助詞')) {
    final s = g.surface;
    if (s == 'は') {
      rom = 'wa';
    } else if (s == 'へ') {
      rom = 'e';
    } else if (s == 'を') {
      rom = 'o';
    } else if (s.length > 1 && s.endsWith('は') && rom.endsWith('ha')) {
      rom = '${rom.substring(0, rom.length - 2)}wa'; // では, には, とは
    }
    // Compound particles (IPADIC 連語) are several words in Hepburn: によっては = ni yotte wa.
    final head = _compoundParticles[g.head.surface];
    if (head != null && g.head.pos2 == '連語') {
      const single = {'は': 'wa', 'へ': 'e', 'を': 'o'};
      rom = [head, for (final m in g.morphs.skip(1)) single[m.surface] ?? readingToHepburn(m.reading ?? toKatakana(m.surface)) ?? m.surface].join(' ');
    }
  }
  if (g.hyphenSuffix && g.morphs.length >= 2) {
    // 田中さん -> Tanaka-san
    final suffixStart = g.morphs.indexWhere((m) => m.pos1 == '接尾' && m.pos2 == '人名');
    if (suffixStart > 0) {
      String part(Iterable<int> idx) => idx.map((i) => readings[i] ?? toKatakana(g.morphs[i].surface)).join();
      final a = readingToHepburn(part(Iterable.generate(suffixStart)));
      final b = readingToHepburn(part(Iterable.generate(g.morphs.length - suffixStart, (i) => i + suffixStart)));
      if (a != null && b != null) rom = '$a-$b';
    }
  }
  if (g.head.pos1 == '固有名詞' && g.head.known && rom.isNotEmpty) {
    rom = rom[0].toUpperCase() + rom.substring(1);
  }
  return _Rendered(rom, reading.toString(), false, true);
}

List<CoreToken> _groupToTokens(_Group g) {
  if (g.morphs.length == 1) {
    final m = g.head;
    if (_isSpace(m)) return [CoreToken(m.surface, null, m.surface.contains('\n') ? '\n' : ' ', false, kind: TokenKind.space)];
    if (_isPunct(m) && (punctMap.containsKey(m.surface) || !isKana(m.surface))) {
      final p = punctMap[m.surface];
      final ascii = _toAsciiWidth(m.surface);
      return [CoreToken(m.surface, null, p ?? ascii, false, kind: TokenKind.punct)];
    }
  }
  // Numeral + counter compound with JMdict readings (一人 = hitori, 3日 = mikka, 何本 = nanbon),
  // possibly followed by more suffixes (一日中 = ichinichi + jū).
  final counter = _counterReading(g);
  if (counter != null) {
    final (key, list, k, rule) = counter;
    final rest = [for (final m in g.morphs.skip(k)) _morphReading(m)];
    final cands = <ReadingCand>[];
    for (final r in list) {
      final rr = _render(g, [_marked(key, r) != null ? toKatakana(_marked(key, r)!) : toKatakana(r), for (var i = 1; i < k; i++) '', ...rest]);
      if (!rr.uncertain && !cands.any((c) => c.romaji == rr.romaji)) cands.add(ReadingCand(rr.reading, rr.romaji, key, r));
    }
    if (cands.isEmpty) return [CoreToken(g.surface, null, g.surface, true)];
    if (cands.length == 1) return [CoreToken(g.surface, cands.single.reading, cands.single.romaji, false, rule: rule)];
    return [CoreToken(g.surface, cands.first.reading, cands.map((c) => c.romaji).join('/'), false, cands: cands)];
  }
  final nanCounter = _nanCounter(g);
  if (nanCounter != null) return [nanCounter];

  // Noun compounds IPADIC reads morpheme by morpheme against JMdict (両替所 りょうがえじょ, 風邪薬 かぜぐすり,
  // 痛み止め いたみどめ): the whole group takes JMdict's reading (compound_readings.g.dart).
  final comp = g.pairKey != null
      ? compoundPairReadings[g.pairKey]
      : (g.morphs.length > 1 || g.head.reading == null ? compoundReadings[g.surface] : null);
  if (comp != null) {
    final cands = <ReadingCand>[];
    for (final r in comp) {
      final m = _marked(g.surface, toKatakana(r));
      final rr = _render(g, [m ?? toKatakana(r), for (var i = 1; i < g.morphs.length; i++) '']);
      if (!rr.uncertain && !cands.any((c) => c.romaji == rr.romaji)) cands.add(ReadingCand(rr.reading, rr.romaji, g.surface, r));
    }
    if (cands.length == 1) return [CoreToken(g.surface, cands.single.reading, cands.single.romaji, false, rule: 'jmdict-compound')];
    if (cands.length > 1) return [CoreToken(g.surface, cands.first.reading, cands.map((c) => c.romaji).join('/'), false, cands: cands)];
  }

  final base = [for (final m in g.morphs) _morphReading(m)];
  final r0 = _render(g, base);
  if (r0.uncertain) {
    // No dictionary reading: show the original text flagged, never a guess.
    return [CoreToken(g.surface, r0.hasReading ? r0.reading : null, g.surface, true)];
  }
  // 何で: なんで "why" or なにで "by what"; only the meaning of the sentence decides.
  if (g.morphs.length == 1 && g.surface == '何で') {
    return [
      CoreToken(g.surface, 'ナンデ', 'nande/nani de', false, cands: [
        ReadingCand('ナンデ', 'nande', '何で', 'なんで'),
        ReadingCand('ナニデ', 'nani de', '何', 'なに'),
      ]),
    ];
  }
  final amb = _ambiguity(g);
  if (amb != null) {
    final (idx, options) = amb;
    final cands = <ReadingCand>[];
    for (final o in options) {
      final rs = [...base]..[idx] = o.$1;
      final r = _render(g, rs);
      if (r.uncertain || cands.any((c) => c.romaji == r.romaji)) continue;
      cands.add(ReadingCand(r.reading, r.romaji, o.$2, o.$3));
    }
    if (cands.length > 1) {
      return [CoreToken(g.surface, r0.reading, cands.map((c) => c.romaji).join('/'), false, cands: cands)];
    }
  }
  return [CoreToken(g.surface, r0.reading, r0.romaji, false)];
}

/// Coarse part-of-speech class of a morpheme, matching gen_reading_tables.py's classes.
String _posClass(Morph m) {
  switch (m.pos) {
    case '動詞':
      return 'V';
    case '形容詞':
      return 'A';
    case '接頭詞':
      return 'P';
    case '助詞':
    case '助動詞':
    case '記号':
      return 'X';
    case '名詞':
      return m.pos1 == '接尾' ? 'S' : 'N';
  }
  return 'N';
}

/// First morpheme of [g] with two or more JMdict readings that fit its part of speech:
/// (morpheme index, [(morpheme reading katakana with marks, lemma, lemma reading hiragana)]).
/// Conjugated words are looked up by their dictionary form (開いた -> 開く: ひらいた / あいた).
(int, List<(String, String, String)>)? _ambiguity(_Group g) {
  for (var i = 0; i < g.morphs.length; i++) {
    final m = g.morphs[i];
    final r = m.reading;
    if (r == null || !m.surface.runes.any(isKanji) || _isNumber(m)) continue;
    final cls = _posClass(m);
    var table = ambiguousReadings[m.surface];
    var lemma = m.surface;
    var tailS = '';
    var tailB = '';
    if (table == null && m.inflecting && m.basic != '*' && m.basic != m.surface) {
      table = ambiguousReadings[m.basic];
      lemma = m.basic;
      var p = 0;
      while (p < m.surface.length && p < m.basic.length && m.surface[p] == m.basic[p]) {
        p++;
      }
      tailS = m.surface.substring(p);
      tailB = m.basic.substring(p);
      if (p == 0 || !isKana(tailB) || (tailS.isNotEmpty && !isKana(tailS))) table = null;
      if (tailS.isNotEmpty && !r.endsWith(toKatakana(tailS))) table = null;
    }
    if (table == null) continue;
    final out = <(String, String, String)>[];
    String? morphReading(String dictHira) {
      if (lemma == m.surface) return toKatakana(dictHira);
      if (!dictHira.endsWith(tailB)) return null;
      return toKatakana(dictHira.substring(0, dictHira.length - tailB.length)) + toKatakana(tailS);
    }

    for (final (hira, classes) in table) {
      if (!classes.contains(cls)) continue;
      final mr = morphReading(hira);
      if (mr == null) continue;
      // ゆく (行く) has no onbin form of its own: 行った/行って are read いっ-, never ゆっ-.
      if (lemma != m.surface && hira.endsWith('ゆく') && tailS.startsWith('っ')) continue;
      out.add((_marked(lemma, hira) != null && lemma == m.surface ? _marked(lemma, hira)! : mr, lemma, hira));
    }
    if (out.isEmpty) continue;
    // The analyzer's own reading is an IPADIC dictionary reading: keep it among the candidates.
    if (!out.any((o) => o.$1.replaceAll('|', '') == r)) {
      final own = lemma == m.surface ? toHiragana(r) : toHiragana(r.substring(0, r.length - tailS.length)) + tailB;
      out.add((_morphReading(m) ?? r, lemma, own));
    }
    if (out.length > 1) return (i, out);
  }
  return null;
}

String? _lemmaOf(_Group g) {
  final content = g.morphs.firstWhere((m) => m.pos != '接頭詞', orElse: () => g.head);
  final prefix = g.morphs.takeWhile((m) => m.pos == '接頭詞').map((m) => m.surface).join();
  if (content.basic == '*' || content.basic.isEmpty) return g.surface;
  if (g.morphs.length == 1 || content.inflecting) return '$prefix${content.basic}';
  return g.surface;
}

bool _isCounter(Morph m) => m.pos == '名詞' && (m.pos1 == '接尾' || m.surface == '月');

/// Numeral (or 何) + counter at the start of [g] -> (JMdict key, readings, morphemes used, rule)
/// from counter_readings.g.dart. 何 + a counter JMdict does not list reads like 三 + that counter
/// (さん -> なん: 三本 さんぼん / 何本 なんぼん, 三階 さんがい / 何階 なんがい), when 三's reading is certain.
(String, List<String>, int, String?)? _counterReading(_Group g) {
  final nan = g.head.surface == '何';
  var n = nan ? 1 : 0;
  if (!nan) {
    while (n < g.morphs.length && _isNumber(g.morphs[n])) {
      n++;
    }
  }
  if (n == 0 || n >= g.morphs.length) return null;
  var numeral = g.morphs.take(n).map((m) => _toAsciiWidth(m.surface)).join();
  if (RegExp(r'^\d+$').hasMatch(numeral)) {
    numeral = _intToKanji(int.parse(numeral)) ?? numeral;
  }
  if (!numeral.split('').every(_numeralChars.contains)) return null;
  if (nan && g.morphs[1].pos2 != '助数詞') return null;
  // Longest numeral + counter (+ suffix) spelling JMdict has: 一日中 before 一日.
  var end = n;
  while (end < g.morphs.length && _isCounter(g.morphs[end])) {
    end++;
  }
  for (var k = end; k > n; k--) {
    final key = numeral + g.morphs.sublist(n, k).map((m) => m.surface).join();
    final list = counterReadings[key];
    if (list != null) return (key, list, k, nan ? 'nan+counter' : null);
  }
  if (nan) {
    final c = g.morphs[1].surface;
    final san = counterReadings['三$c'];
    if (san != null && san.length == 1 && san.single.startsWith('さん')) {
      return ('何$c', ['なん${san.single.substring(2)}'], 2, 'nan+counter(三)');
    }
  }
  return null;
}

/// 何 + counter missing from JMdict: なん + the counter's reading. Certain only when the counter
/// cannot change its first sound after なん (rendaku/handakuten hits k-, s-, t-, h- rows:
/// 何本 なんぼん, 何杯 なんばい); otherwise the token is flagged uncertain instead of guessed.
CoreToken? _nanCounter(_Group g) {
  if (g.morphs.length != 2 || g.head.surface != '何') return null;
  final c = g.last;
  if (!_isCounter(c) || c.pos2 != '助数詞' || c.reading == null) return null;
  final cr = c.reading!;
  const changeable = 'カキクケコサシスセソタチツテトハヒフヘホ';
  if (changeable.contains(cr[0])) return CoreToken(g.surface, null, g.surface, true);
  final reading = 'ナン|$cr';
  final rom = readingToHepburn(reading);
  if (rom == null) return null;
  return CoreToken(g.surface, reading.replaceAll('|', ''), rom, false, rule: 'nan+counter');
}

/// Join token romaji into one line with natural spacing.
String joinRomaji(List<CoreToken> tokens) {
  final b = StringBuffer();
  String prev = '';
  for (final t in tokens) {
    final piece = t.uncertain ? '[${t.surface}?]' : t.romaji;
    if (piece.isEmpty) continue;
    if (t.kind == TokenKind.space) {
      if (piece == '\n') {
        b.write('\n');
        prev = '\n';
      }
      continue;
    }
    if (prev.isNotEmpty && needsSpace(prev, piece)) b.write(' ');
    b.write(piece);
    prev = piece;
  }
  return b.toString();
}

bool needsSpace(String a, String b) {
  if (a.isEmpty || b.isEmpty) return false;
  if (a.endsWith('\n')) return false;
  // Latin words with a hyphen stay joined (Wi-Fi, T-shirt), as they are written.
  if (b == '-' || a.endsWith('-')) return false;
  const noSpaceBefore = '.,!?;:)]」』、。！？…~·»>';
  if (noSpaceBefore.contains(b[0])) return false;
  if ('([「『«<'.contains(a[a.length - 1])) return false;
  return true;
}
