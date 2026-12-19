// Synchronous romaji analysis: morphemes (from the kuromoji IPADIC analyzer) -> word tokens with
// dictionary readings -> Modified Hepburn. Pure Dart; runs inside the engine's worker isolate.
import 'counter_readings.g.dart';
import 'kana_hepburn.dart';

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

/// A word-level token produced by the engine (plain data so it can cross isolates).
class CoreToken {
  CoreToken(this.surface, this.reading, this.romaji, this.uncertain, {this.kind = TokenKind.word, this.lemma, this.pos});
  final String surface;
  final String? lemma; // dictionary form of the word's head morpheme (食べ -> 食べる)
  final String? pos; // IPADIC part of speech of the head morpheme
  final String? reading; // katakana
  String romaji;
  bool uncertain;
  final TokenKind kind;

  List<Object?> toWire() => [surface, reading, romaji, uncertain, kind.index, lemma, pos];
  static CoreToken fromWire(List<Object?> w) => CoreToken(
    w[0] as String,
    w[1] as String?,
    w[2] as String,
    w[3] as bool,
    kind: TokenKind.values[w[4] as int],
    lemma: w[5] as String?,
    pos: w[6] as String?,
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

/// Readings IPADIC gets wrong for modern standard usage, corrected to JMdict's primary reading.
const Map<String, String> readingOverrides = {
  '日本': 'ニホン', // IPADIC: ニッポン; JMdict lists にほん first (both valid)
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
  return [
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
              )
            : t,
  ];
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
  // Numeral + counter compound with a JMdict reading (一人 = hitori, 3日 = mikka).
  final counter = _counterReading(g);
  if (counter != null) {
    final rom = readingToHepburn(counter.$1)!;
    return [CoreToken(g.surface, toKatakana(counter.$1), rom, !counter.$2)];
  }

  // Build the word's romaji morph by morph, keeping digits/latin verbatim.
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
    String? r = readingOverrides[m.surface] ?? m.reading;
    final ascii = _toAsciiWidth(m.surface);
    if (r == null && isKana(m.surface)) r = toKatakana(m.surface); // kana spells its own reading
    if (r == null && RegExp(r'^[\x21-\x7E]+$').hasMatch(ascii)) {
      flushKana();
      pieces.add(ascii);
      reading.write(ascii);
      continue;
    }
    if (r == null || !isKana(r)) {
      uncertain = true;
      hasReading = false;
      continue;
    }
    reading.write(r);
    kanaRun.write(r);
  }
  final last = g.last;
  flushKana(verbFinal: last.pos == '動詞' && last.cform == '基本形');

  if (uncertain || pieces.isEmpty) {
    // No dictionary reading: show the original text flagged, never a guess.
    return [CoreToken(g.surface, hasReading ? reading.toString() : null, g.surface, true)];
  }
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
  }
  if (g.hyphenSuffix && g.morphs.length >= 2) {
    // 田中さん -> Tanaka-san
    final suffixStart = g.morphs.indexWhere((m) => m.pos1 == '接尾' && m.pos2 == '人名');
    if (suffixStart > 0) {
      final a = readingToHepburn(g.morphs.take(suffixStart).map((m) => m.reading ?? toKatakana(m.surface)).join());
      final b = readingToHepburn(g.morphs.skip(suffixStart).map((m) => m.reading ?? toKatakana(m.surface)).join());
      if (a != null && b != null) rom = '$a-$b';
    }
  }
  if (g.head.pos1 == '固有名詞' && g.head.known && rom.isNotEmpty) {
    rom = rom[0].toUpperCase() + rom.substring(1);
  }
  return [CoreToken(g.surface, reading.toString(), rom, false)];
}

String? _lemmaOf(_Group g) {
  final content = g.morphs.firstWhere((m) => m.pos != '接頭詞', orElse: () => g.head);
  final prefix = g.morphs.takeWhile((m) => m.pos == '接頭詞').map((m) => m.surface).join();
  if (content.basic == '*' || content.basic.isEmpty) return g.surface;
  if (g.morphs.length == 1 || content.inflecting) return '$prefix${content.basic}';
  return g.surface;
}

(String, bool)? _counterReading(_Group g) {
  if (g.morphs.length < 2) return null;
  final counter = g.last;
  if (!(counter.pos == '名詞' && counter.pos1 == '接尾')) return null;
  final nums = g.morphs.sublist(0, g.morphs.length - 1);
  if (!nums.every(_isNumber)) return null;
  var numeral = nums.map((m) => _toAsciiWidth(m.surface)).join();
  if (RegExp(r'^\d+$').hasMatch(numeral)) {
    numeral = _intToKanji(int.parse(numeral)) ?? numeral;
  }
  if (!numeral.split('').every(_numeralChars.contains)) return null;
  return counterReadings['$numeral${counter.surface}'];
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
  const noSpaceBefore = '.,!?;:)]」』、。！？…~·»>';
  if (noSpaceBefore.contains(b[0])) return false;
  if ('([「『«<'.contains(a[a.length - 1])) return false;
  return true;
}
