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
  // お茶, ご飯; but the prefix 本 "this, the present" before a whole noun is a word of its own
  // (本日本人 hon nihonjin, never honnihonjin; 本研究 hon kenkyū).
  if (prev.pos == '接頭詞') return !(prev.surface == '本' && m.pos == '名詞' && m.surface.length >= 2);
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
      // あいつ頭いい, いつ金返す: after a pronoun 頭/金 are the nouns あたま/かね, not the suffixes とう/きん.
      // 教師たる者, 色といい形といい, 声 after あまり: a "suffix" after a non-noun is the noun itself (もの, かたち).
      if (m.pos1 == '接尾') {
        if (!_suffixAsNoun.containsKey(m.surface)) return true;
        return prev.pos == '名詞' && prev.pos1 != '代名詞' || prev.pos == '接頭詞';
      }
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
  _fixAnalyzerSplits(out);
  _applyMultiWordReadings(out);
  applyContextRules(out);
  return out;
}

/// Spans the analyzer cannot read as one word, with every reading offered as a candidate (first
/// = the usual one). Korean leaders' names: Japanese media read them the Korean way (キム・ジョンウン),
/// the Japanese on'yomi (きん しょうおん) is the other candidate. 本日本人: hon nihonjin (this Japanese
/// person) or the other parse 本日 本人 honjitsu honnin (today, the person himself).
const Map<String, List<(String, String)>> multiWordReadings = {
  '金正恩': [('キムジョンウン', "Kimu Jon'un"), ('キンショウオン', 'Kin Shōon')],
  '金正日': [('キムジョンイル', "Kimu Jon'iru"), ('キンショウニチ', 'Kin Shōnichi')],
  '金日成': [('キムイルソン', 'Kimu Iruson'), ('キンニッセイ', 'Kin Nissei')],
  '金与正': [('キムヨジョン', 'Kimu Yojon'), ('キンヨショウ', 'Kin Yoshō')],
  '本日本人': [('ホンニホンジン', 'hon nihonjin'), ('ホンニッポンジン', 'hon nipponjin'), ('ホンジツホンニン', 'honjitsu honnin')],
};

/// Title / honorific the analyzer glues onto the last part of a name (恩氏) -> its romaji.
const Map<String, (String, String)> _nameSuffixes = {
  '氏': ('シ', 'shi'),
  'さん': ('サン', 'san'),
  '委員長': ('イインチョウ', 'iinchō'),
  '総書記': ('ソウショキ', 'sōshoki'),
  '主席': ('シュセキ', 'shuseki'),
};

void _applyMultiWordReadings(List<CoreToken> t) {
  for (var i = 0; i < t.length; i++) {
    if (t[i].kind != TokenKind.word) continue;
    for (final e in multiWordReadings.entries) {
      final name = e.key;
      if (!name.startsWith(t[i].surface) && !t[i].surface.startsWith(name)) continue;
      var j = i;
      var joined = '';
      while (j < t.length && t[j].kind == TokenKind.word && joined.length < name.length) {
        joined += t[j].surface;
        j++;
      }
      if (!joined.startsWith(name)) continue;
      final rest = joined.substring(name.length);
      final suffix = rest.isEmpty ? null : _nameSuffixes[rest];
      if (rest.isNotEmpty && suffix == null) continue;
      final isName = name != '本日本人';
      final cands = [
        for (final (kana, rom) in e.value)
          ReadingCand(kana + (suffix?.$1 ?? ''), suffix == null ? rom : '$rom-${suffix.$2}', name, toHiragana(kana)),
      ];
      final tok = CoreToken(
        joined,
        cands.first.reading,
        cands.map((c) => c.romaji).join('/'),
        false,
        lemma: name,
        pos: '名詞',
        cands: cands,
        rule: isName ? 'korean-name' : 'two-parses',
      );
      t.replaceRange(i, j, [tok]);
      break;
    }
  }
}

/// Places one attends (school, work…): «`<place>`に通う» = かよう.
const List<String> kAttendPlaces = ['学校', '高校', '大学', '中学', '小学校', '塾', '会社', '病院', 'ジム', '教室', '幼稚園', '保育園', '職場', '予備校', '大学院', '道場', '歯医者', '教会', 'モスク'];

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
    // 学校に通って / 高校に通ってて: 通 after "<school/work place> に" is 通う (かよう, to attend), never 通る (とおる).
    // IPADIC often parses 通っ as 通る; only this certain frame is corrected, anything else is left as it was.
    if (t.surface.startsWith('通') && (t.reading ?? '').startsWith('トオ') && !t.ambiguous) {
      final ni = word(i - 1);
      final place = word(i - 2);
      if (ni != null && ni.surface == 'に' && place != null && kAttendPlaces.any(place.surface.endsWith)) {
        final r = 'カヨ${t.reading!.substring(2)}';
        t.reading = r;
        t.romaji = readingToHepburn(r) ?? t.romaji;
        t.rule = 'kayou-after-place-ni';
        continue;
      }
    }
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
  // A name is capitalised only in its name reading: 金がない read かね/きん is the noun (kane), only キム is Kim.
  final headReading = readings.isEmpty ? null : readings.first?.replaceAll('|', '');
  if (g.head.pos1 == '固有名詞' && g.head.known && rom.isNotEmpty && (g.head.pos2 != '人名' || headReading == null || headReading == g.head.reading)) {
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
  if (g.morphs.length == 1 && g.head.pos1 == '接尾' && _suffixAsNoun.containsKey(g.surface)) {
    final rd = _suffixAsNoun[g.surface]!;
    return [CoreToken(g.surface, rd, readingToHepburn(rd) ?? g.surface, false, rule: 'noun-not-suffix')];
  }
  // 三回薬を飲む, 三日間雨が降った: a noun right after a number + counter is a word of its own (くすり,
  // あめ), not the suffix IPADIC makes of it (風邪薬 やく, 雷雨 う).
  final ki = g.morphs.length - 1;
  final own = _nounAfterCounter[g.last.surface];
  if (own != null && ki > 1 && g.morphs.take(ki).any(_isNumber) && (g.morphs[ki - 1].pos2 == '助数詞' || _isCounter(g.morphs[ki - 1]))) {
    final sub = _Group(g.morphs.first);
    for (final m in g.morphs.sublist(1, ki)) {
      sub.morphs.add(m);
    }
    return [..._groupToTokens(sub), CoreToken(g.last.surface, own, readingToHepburn(own) ?? g.last.surface, false, rule: 'counter+noun')];
  }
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
  final comp = extraCompoundReadings[g.surface] ??
      (g.pairKey != null
          ? compoundPairReadings[g.pairKey]
          : (g.morphs.length > 1 || g.head.reading == null ? compoundReadings[g.surface] : null));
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
  // Every ambiguous morpheme of the group gets its candidates (not only the first): the token's
  // candidates are the combinations, most frequent first, capped at 8.
  final ambs = <(int, List<(String, String, String)>)>[];
  for (var from = 0; from < g.morphs.length;) {
    final a = _ambiguity(g, from: from);
    if (a == null) break;
    ambs.add(a);
    from = a.$1 + 1;
  }
  if (ambs.isNotEmpty) {
    var combos = <(List<String?>, String, String)>[(List<String?>.of(base), '', '')];
    for (final (idx, options) in ambs) {
      final next = <(List<String?>, String, String)>[];
      for (final c in combos) {
        for (final o in options) {
          next.add(([...c.$1]..[idx] = o.$1, c.$2.isEmpty ? o.$2 : c.$2, c.$3.isEmpty ? o.$3 : c.$3));
          if (next.length >= 8) break;
        }
        if (next.length >= 8) break;
      }
      combos = next;
    }
    final cands = <ReadingCand>[];
    for (final (rs, lemma, dict) in combos) {
      final r = _render(g, rs);
      if (r.uncertain || cands.any((c) => c.romaji == r.romaji)) continue;
      cands.add(ReadingCand(r.reading, r.romaji, lemma, dict));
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
(int, List<(String, String, String)>)? _ambiguity(_Group g, {int from = 0}) {
  for (var i = from; i < g.morphs.length; i++) {
    final m = g.morphs[i];
    final r = m.reading;
    if (r == null || !m.surface.runes.any(isKanji) || _isNumber(m)) continue;
    final cls = _posClass(m);
    // 行っ: only when IPADIC took it for 行う (its 行く reading いっ is the common one and stays certain)
    var table = ambiguousReadings[m.surface] ?? (m.surface == '行っ' && m.basic != '行う' ? null : extraAmbiguousReadings[m.surface]);
    var lemma = m.surface;
    var tailS = '';
    var tailB = '';
    if (table == null && m.inflecting && m.basic != '*' && m.basic != m.surface) {
      table = ambiguousReadings[m.basic] ?? extraAmbiguousReadings[m.basic];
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
    if (out.length > 1) {
      // A surname reading the analyzer guessed (金 キム at the start of a sentence) is the last
      // candidate, unless a name suffix follows (金さん Kimu-san).
      if (m.pos1 == '固有名詞' && m.pos2 == '人名') {
        final ownIdx = out.indexWhere((o) => o.$1.replaceAll('|', '') == r);
        if (ownIdx >= 0) {
          final o = out.removeAt(ownIdx);
          g.hyphenSuffix ? out.insert(0, o) : out.add(o);
        }
      }
      // The everyday reading first where the generated order puts a rare one ahead (字 じ, not あざ).
      final pref = _preferredReading[lemma];
      if (pref != null) {
        final k = out.indexWhere((o) => o.$3 == pref);
        if (k > 0) out.insert(0, out.removeAt(k));
      }
      return (i, out);
    }
  }
  return null;
}

/// Lemma -> its everyday reading, put first among the candidates (the rest stay, as rarer options).
const Map<String, String> _preferredReading = {'字': 'じ'};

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
  // Clock hours and minutes (２時 niji, 十五分 jūgofun, 五分 gofun before gobu): computed from the
  // number, since JMdict lists rarer senses first (二時 ふたとき) or not at all (十五分).
  if (!nan) {
    final c = g.morphs[n].surface;
    final hasHan = n + 1 < g.morphs.length && g.morphs[n + 1].surface == '半';
    if ((c == '時' || c == '分') && !hasHan || c == '時' && hasHan) {
      final timed = _clockReading(numeral, c);
      if (timed != null) {
        final key = numeral + c;
        final jm = counterReadings[key] ?? const <String>[];
        final list = <String>[timed];
        // 一時 いちじ/ひととき and 五分 ごふん/ごぶ (half, 50%): the other JMdict senses stay candidates.
        if (c == '分' && numeral.length == 1) list.addAll(jm.where((r) => r.endsWith('ぶ') && r != timed));
        if (c == '時' && numeral == '一') list.addAll(jm.where((r) => r != timed));
        return (key, list, n + 1, 'number+$c');
      }
    }
  }
  // h/k/s-row counters follow the sound-change module even where JMdict lists one rarer form (八本 はっぽん).
  if (!nan) {
    final c = g.morphs[n].surface;
    final jm = counterReadings[numeral + c];
    final nk = _numeralKana(numeral);
    // A JMdict reading that is not built from the number at all (二十歳 はたち) wins over the module.
    final special = jm != null && nk != null && jm.any((r) => !r.startsWith(nk.substring(0, 1)));
    if (!special && (_hRow.containsKey(c) || _kRow.containsKey(c) || _sRow.containsKey(c))) {
      final gen = _numberCounter(numeral, c);
      if (gen != null) return (numeral + c, gen, n + 1, 'number+counter');
    }
  }
  for (var k = end; k > n; k--) {
    final key = numeral + g.morphs.sublist(n, k).map((m) => m.surface).join();
    final list = counterReadings[key];
    if (list != null) return (key, list, k, nan ? 'nan+counter' : null);
  }
  // A longer number + counter JMdict does not list (八千円 はっせんえん, 二十三本 にじゅうさんぼん,
  // 二十四日 にじゅうよっか, 二〇二六年 is positional and stays out): the head of the number with its own
  // sound changes, then the last digit (or 十) + counter as JMdict reads it (三本 さんぼん, 十本 じゅっぽん).
  if (!nan) {
    // Years, prices and other Arabic numbers of 1000+ stay digits (2026 nen, 8000 en).
    final digits = RegExp(r'^\d+$').hasMatch(g.morphs.take(n).map((m) => _toAsciiWidth(m.surface)).join());
    for (var k = end; k > n && !(digits && numeral.contains(RegExp('[千万]'))); k--) {
      final c = g.morphs.sublist(n, k).map((m) => m.surface).join();
      final gen = _numberCounter(numeral, c);
      if (gen != null) return (numeral + c, gen, k, 'number+counter');
    }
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

/// Nouns IPADIC glues to a preceding number + counter as a suffix (三回薬 → さんかいやく, 三日間雨 →
/// みっかかんう); there they are words of their own.
const Map<String, String> _nounAfterCounter = {'薬': 'クスリ', '雨': 'アメ', '水': 'ミズ', '酒': 'サケ'};

/// Words with a second common reading the generated table leaves out (JMdict lists it without a
/// priority tag): context decides, so both stay candidates (人気のない ひとけ, 人気歌手 にんき).
const Map<String, List<(String, String)>> extraAmbiguousReadings = {
  '人気': [('にんき', 'N'), ('ひとけ', 'N')],
  '術': [('じゅつ', 'N'), ('すべ', 'N')],
  '何時': [('なんじ', 'N'), ('いつ', 'N')],
  '金': [('かね', 'N'), ('きん', 'N')],
  '日本人': [('にほんじん', 'N'), ('にっぽんじん', 'N')],
  '描く': [('かく', 'V'), ('えがく', 'V')],
  '怒る': [('おこる', 'V'), ('いかる', 'V')],
  // inflected surfaces IPADIC files under one verb only (行っ = 行う, 降り = 降りる, 通っ = 通る)
  '行っ': [('いっ', 'V'), ('おこなっ', 'V')],
  '降り': [('ふり', 'V'), ('おり', 'V')],
  '降ろ': [('ふろ', 'V'), ('おろ', 'V')],
  '通っ': [('かよっ', 'V'), ('とおっ', 'V')],
  '下り': [('おり', 'V'), ('くだり', 'V')],
  '怒り': [('いかり', 'N'), ('おこり', 'N')],
  '堪能': [('たんのう', 'N'), ('かんのう', 'N')],
  '得る': [('える', 'V'), ('うる', 'V')],
};

/// Compounds the generated table misses (入り口 いりぐち, not いりくち).
const Map<String, List<String>> extraCompoundReadings = {
  '入り口': ['いりぐち'],
  '入口': ['いりぐち'],
  '私共': ['わたくしども'],
  '役立たず': ['やくたたず'],
  'お使い': ['おつかい'],
  'いつも通り': ['いつもどおり'],
  '奴': ['やつ'],
};

const Map<String, String> _suffixAsNoun = {'頭': 'アタマ', '金': 'カネ', '者': 'モノ', '形': 'カタチ', '水': 'ミズ', '時': 'トキ', '声': 'コエ', '中': 'ナカ', '奴': 'ヤツ'};

/// Verbs the analyzer splits into a lone kanji + kana (謝|ろう, 敵|わ|ない): kanji -> its kun stem.
const Map<String, String> _splitVerbStems = {'謝': 'アヤマ', '敵': 'カナ'};
const Map<String, String> _splitVerbNext = {'謝': 'らりるれろ', '敵': 'わいうえ'};

/// Whole tokens IPADIC reads wrongly (colloquial contractions and odd splits).
const Map<String, String> _tokenReadings = {
  '汚ねえ': 'キタネエ', '高え': 'タケエ', '手洗え': 'テアラエ', '飯食い': 'メシクイ', 'ぶっ殺す': 'ブッコロス', 'ぶっ殺し': 'ブッコロシ',
};

/// Post-fixes on the token line for analyzer misparses:
///  * 謝ろう / 敵わない — a lone kanji plus kana: one verb, read with its kun stem;
///  * 来られる / 来させる / 来よう — 来 read きた (来る きたる) before られ/させ/よう is こ;
///  * 愛でない / 愛でなくて — the verb 愛でる or 愛 + で + ない: both stay candidates.
void _fixAnalyzerSplits(List<CoreToken> t) {
  for (var i = 0; i < t.length; i++) {
    final stem = _splitVerbStems[t[i].surface];
    if (stem != null && i + 1 < t.length && t[i + 1].kind == TokenKind.word && isKana(t[i + 1].surface) &&
        _splitVerbNext[t[i].surface]!.contains(t[i + 1].surface[0])) {
      var j = i + 1;
      final b = StringBuffer(t[i].surface);
      final r = StringBuffer(stem);
      // the verb ending, plus a directly following negative/polite auxiliary (ない ねえ ず ません)
      while (j < t.length && t[j].kind == TokenKind.word && isKana(t[j].surface) &&
          (j == i + 1 || const {'ない', 'ねえ', 'ず', 'ません', 'なかった', 'ねえよ'}.contains(t[j].surface))) {
        b.write(t[j].surface);
        r.write(toKatakana(t[j].surface));
        j++;
      }
      final rd = r.toString();
      t.replaceRange(i, j, [CoreToken(b.toString(), rd, readingToHepburn(rd) ?? b.toString(), false, rule: 'split-verb')]);
      continue;
    }
    final w = t[i];
    final fixed = _tokenReadings[w.surface];
    if (fixed != null) {
      w.reading = fixed;
      w.romaji = readingToHepburn(fixed) ?? w.romaji;
      w.cands = null;
      w.uncertain = false;
      w.rule = 'token-fix';
      continue;
    }
    if (w.surface.startsWith('癒や') && w.reading != null && w.reading!.startsWith('ヤ')) {
      w.reading = 'イ${w.reading}';
      w.romaji = readingToHepburn(w.reading!) ?? w.romaji;
    }
    if (w.surface.startsWith('来') && w.reading != null && w.reading!.startsWith('キ') &&
        RegExp(r'^来(られ|させ|よう|ない|なかっ|なけれ|ず)').hasMatch(w.surface)) {
      final rd = 'コ${w.reading!.substring(w.reading!.startsWith('キタ') ? 2 : 1)}';
      w.reading = rd;
      w.romaji = readingToHepburn(rd) ?? w.romaji;
      w.rule = 'ko-before-rare';
      w.cands = null;
    }
    if (w.surface.startsWith('愛でな') && w.reading != null && w.reading!.startsWith('メデ') && w.cands == null) {
      final rest = w.reading!.substring(2);
      final verb = readingToHepburn(w.reading!) ?? w.romaji;
      final noun = 'ai de ${readingToHepburn(rest) ?? ''}';
      w.cands = [ReadingCand(w.reading!, verb, '愛でる', 'めでる'), ReadingCand('アイデ$rest', noun, '愛', 'あい')];
      w.romaji = '$verb/$noun';
    }
  }
}

const _digitKana = {'一': 'いち', '二': 'に', '三': 'さん', '四': 'よん', '五': 'ご', '六': 'ろく', '七': 'なな', '八': 'はち', '九': 'きゅう'};
const _digitVal = {'一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, '七': 7, '八': 8, '九': 9};
const _lastYo = {'四': 'よ'};

/// Kanji numeral (units 十百千万, up to 9999万9999) -> hiragana with the standard sound changes
/// (三百 さんびゃく, 六百 ろっぴゃく, 八百 はっぴゃく, 三千 さんぜん, 八千 はっせん). [last] overrides the
/// reading of a final ones digit (四 よ before 円/時). Positional numerals (二〇二六) return null.
String? _numeralKana(String s, {Map<String, String> last = const {}}) {
  if (s.isEmpty || s.contains('〇') || s.contains('何')) return null;
  final mi = s.indexOf('万');
  if (mi >= 0) {
    if (s.indexOf('万', mi + 1) >= 0) return null;
    final hi = s.substring(0, mi);
    final hk = hi.isEmpty ? 'いち' : _numeralKana(hi);
    if (hk == null) return null;
    final lo = s.substring(mi + 1);
    if (lo.isEmpty) return '$hkまん';
    final lk = _numeralKana(lo, last: last);
    return lk == null ? null : '$hkまん$lk';
  }
  final b = StringBuffer();
  var i = 0;
  String? pending;
  var lastUnit = 10000;
  while (i < s.length) {
    final ch = s[i];
    if (_digitVal.containsKey(ch)) {
      if (pending != null) return null; // two digits in a row: positional
      pending = ch;
      i++;
      continue;
    }
    const units = {'千': 1000, '百': 100, '十': 10};
    final u = units[ch];
    if (u == null || u >= lastUnit) return null;
    lastUnit = u;
    final d = pending;
    pending = null;
    if (u == 1000) {
      b.write(d == null ? 'せん' : d == '三' ? 'さんぜん' : d == '八' ? 'はっせん' : '${_digitKana[d]}せん');
    } else if (u == 100) {
      b.write(d == null ? 'ひゃく' : d == '三' ? 'さんびゃく' : d == '六' ? 'ろっぴゃく' : d == '八' ? 'はっぴゃく' : '${_digitKana[d]}ひゃく');
    } else {
      b.write(d == null ? 'じゅう' : '${_digitKana[d]}じゅう');
    }
    i++;
  }
  if (pending != null) b.write(last[pending] ?? _digitKana[pending]);
  final out = b.toString();
  return out.isEmpty ? null : out;
}

/// Number + 時 (hour: 四時 よじ, 七時 しちじ, 九時 くじ) or + 分 (minutes: 一分 いっぷん, 三分 さんぷん,
/// 十五分 じゅうごふん, 三十分 さんじゅっぷん). Null when the number is not a plain kanji numeral.
String? _clockReading(String numeral, String counter) {
  if (counter == '時') {
    final k = _numeralKana(numeral, last: const {'四': 'よ', '七': 'しち', '九': 'く'});
    return k == null ? null : '$kじ';
  }
  final lastCh = numeral[numeral.length - 1];
  final head = numeral.substring(0, numeral.length - 1);
  final hk = head.isEmpty ? '' : _numeralKana(head);
  if (hk == null) return null;
  const minute = {'一': 'いっぷん', '二': 'にふん', '三': 'さんぷん', '四': 'よんぷん', '五': 'ごふん', '六': 'ろっぷん', '七': 'ななふん', '八': 'はっぷん', '九': 'きゅうふん'};
  if (minute.containsKey(lastCh)) {
    // 十五 = head 十 + 五; but 二十 ends in a unit, handled below.
    return '$hk${minute[lastCh]}';
  }
  final whole = _numeralKana(numeral);
  if (whole == null) return null;
  if (whole.endsWith('じゅう')) return '${whole.substring(0, whole.length - 1)}っぷん';
  if (whole.endsWith('ひゃく')) return '${whole.substring(0, whole.length - 1)}っぷん';
  return '$wholeぷん';
}

/// Sound changes of the common counters after the last digit (or 十), as one module:
/// h-row (本 匹 杯 泊 発 編 歩): 1 3 6 8 10 change (いっぽん さんぼん ろっぽん はっぽん じゅっぽん);
/// k-row (回 個 階 軒 曲 課 か月 ヶ月): 1 6 8 10 take っ, 階/軒 voice after 3 (さんがい);
/// s/t-row (冊 足 歳 才 着 通 頭 点 センチ): 1 8 10 take っ, 足 voices after 3 (さんぞく);
/// plain (枚 年 人 円 時 秒 度 台 番 名 週 倍 ページ): 四 よ before 年/人/円/時, 七 しち before 時, 九 く before 時.
const _hRow = {'本': 'ほん', '匹': 'ひき', '杯': 'はい', '泊': 'はく', '発': 'はつ', '編': 'へん', '歩': 'ほ'};
const _kRow = {'回': 'かい', '個': 'こ', '階': 'かい', '軒': 'けん', '曲': 'きょく', '課': 'か', 'ヶ月': 'かげつ', 'か月': 'かげつ', 'カ月': 'かげつ', 'ヵ月': 'かげつ', '箇月': 'かげつ'};
const _sRow = {'冊': 'さつ', '足': 'そく', '歳': 'さい', '才': 'さい', '着': 'ちゃく', '通': 'つう', '頭': 'とう', '点': 'てん', '週間': 'しゅうかん', '世紀': 'せいき'};
const _plain = {'枚': 'まい', '年': 'ねん', '人': 'にん', '円': 'えん', '時': 'じ', '秒': 'びょう', '度': 'ど', '台': 'だい', '番': 'ばん', '名': 'めい', '週': 'しゅう', '倍': 'ばい', '年間': 'ねんかん', '時間': 'じかん', '秒間': 'びょうかん', '日目': 'にちめ', '番目': 'ばんめ', '回目': 'かいめ', '人目': 'にんめ'};
const _digitKana2 = {'一': 'いち', '二': 'に', '三': 'さん', '四': 'よん', '五': 'ご', '六': 'ろく', '七': 'なな', '八': 'はち', '九': 'きゅう', '十': 'じゅう'};
const _sokuon = {'一': 'いっ', '六': 'ろっ', '八': 'はっ', '十': 'じゅっ'};
const _toDaku = {'か': 'が', 'き': 'ぎ', 'く': 'ぐ', 'け': 'げ', 'こ': 'ご', 'さ': 'ざ', 'し': 'じ', 'す': 'ず', 'せ': 'ぜ', 'そ': 'ぞ', 'は': 'ば', 'ひ': 'び', 'ふ': 'ぶ', 'へ': 'べ', 'ほ': 'ぼ'};
const _toHan = {'は': 'ぱ', 'ひ': 'ぴ', 'ふ': 'ぷ', 'へ': 'ぺ', 'ほ': 'ぽ'};

/// Reading of one digit (or 十) + counter by the module's rules, or null for a counter it does not know.
String? counterTailKana(String d, String counter) {
  final dk = _digitKana2[d];
  if (dk == null) return null;
  final h = _hRow[counter];
  if (h != null) {
    final so = _sokuon[d];
    if (so != null) return '$so${_toHan[h[0]]}${h.substring(1)}';
    if (d == '三') return 'さん${_toDaku[h[0]]}${h.substring(1)}';
    return '$dk$h';
  }
  final k = _kRow[counter] ?? _sRow[counter];
  if (k != null) {
    final kRow = _kRow.containsKey(counter);
    final so = _sokuon[d];
    if (so != null && (d != '六' || kRow)) return '$so$k';
    if (d == '三' && (counter == '階' || counter == '軒' || counter == '足')) return 'さん${_toDaku[k[0]]}${k.substring(1)}';
    if (counter == '歳' || counter == '才') return '$dk$k';
    return '$dk$k';
  }
  final p = _plain[counter];
  if (p != null) {
    if (d == '四' && (p.startsWith('ねん') || p.startsWith('にん') || p == 'えん' || p.startsWith('じ'))) return 'よ$p';
    if (d == '七' && p.startsWith('じ')) return 'しち$p';
    if (d == '九' && p.startsWith('じ')) return 'く$p';
    return '$dk$p';
  }
  return null;
}

/// Number + counter for numbers JMdict does not list whole (see [_counterReading]).
List<String>? _numberCounter(String numeral, String counter) {
  if (numeral.isEmpty) return null;
  if (counter == '円') {
    final nk = _numeralKana(numeral, last: _lastYo);
    return nk == null ? null : ['$nkえん'];
  }
  // 三日間 みっかかん, 二十日間 はつかかん: the 日 reading, then かん (一日間 いちにちかん).
  if (counter == '分間') {
    final m = _clockReading(numeral, '分');
    return m == null ? null : ['$mかん'];
  }
  if (counter == '日間') {
    if (numeral == '一') return ['いちにちかん'];
    final d = counterReadings['$numeral日'] ?? _numberCounter(numeral, '日');
    if (d == null) return null;
    return [for (final r in d.where((r) => r != 'ついたち')) '$rかん'];
  }
  final tail = numeral[numeral.length - 1];
  final head = numeral.substring(0, numeral.length - 1);
  if (tail == '百' || tail == '千' || tail == '万') {
    // 三百人 さんびゃくにん, 千円: plain counters only.
    final p = _plain[counter];
    final nk = _numeralKana(numeral);
    return p == null || nk == null ? null : ['$nk$p'];
  }
  if (tail == '十' && head.isNotEmpty && !_digitVal.containsKey(head[head.length - 1])) return null;
  final hk = head.isEmpty ? '' : _numeralKana(head);
  if (hk == null) return null;
  final mod = counterTailKana(tail, counter);
  if (mod != null) {
    return ['$hk$mod']; // single digits reach here only when JMdict lacks them (一人 ひとり is listed)
  }
  if (head.isEmpty) return null;
  // Inside a longer number 一日/二日 are regular (二十一日 にじゅういちにち); 四日 よっか stays.
  const regular = {'一日': 'いちにち', '二日': 'ににち'};
  final tk = regular['$tail$counter'];
  final tl = tk != null ? [tk] : counterReadings['$tail$counter'];
  if (tl == null || tl.isEmpty) return null;
  return [for (final r in tl) '$hk$r'];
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
