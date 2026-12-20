/// Kana -> Modified Hepburn with macrons.
///
/// Dart twin of `data/hepburn.py` (used at build time for the dictionary's romaji column).
/// Keep both in sync. Rules:
///  * sokuon doubling (っち -> tchi, っか -> kka)
///  * n' before vowels and y (きんようび -> kin'yōbi)
///  * long vowels: おう / おお -> ō, うう -> ū, katakana ー -> macron on the previous vowel.
///    aa / ii / ee / ei are not joined (場合 = baai, 先生 = sensei), per Modified Hepburn.
///  * a verb whose dictionary form ends in う keeps it (思う = omou): pass [verbFinalU].
///  * '|' marks a morpheme boundary (小売 = こ|うり = kouri, not kōri): a vowel right after it is never
///    merged into the previous syllable; sokuon and n' still work across it, and it is not written.
/// Particle rules (は→wa, へ→e, を→o) depend on part of speech and are applied by the engine.
library;

const Map<String, String> _base = {
  'ア': 'a',
  'イ': 'i',
  'ウ': 'u',
  'エ': 'e',
  'オ': 'o',
  'カ': 'ka',
  'キ': 'ki',
  'ク': 'ku',
  'ケ': 'ke',
  'コ': 'ko',
  'ガ': 'ga',
  'ギ': 'gi',
  'グ': 'gu',
  'ゲ': 'ge',
  'ゴ': 'go',
  'サ': 'sa',
  'シ': 'shi',
  'ス': 'su',
  'セ': 'se',
  'ソ': 'so',
  'ザ': 'za',
  'ジ': 'ji',
  'ズ': 'zu',
  'ゼ': 'ze',
  'ゾ': 'zo',
  'タ': 'ta',
  'チ': 'chi',
  'ツ': 'tsu',
  'テ': 'te',
  'ト': 'to',
  'ダ': 'da',
  'ヂ': 'ji',
  'ヅ': 'zu',
  'デ': 'de',
  'ド': 'do',
  'ナ': 'na',
  'ニ': 'ni',
  'ヌ': 'nu',
  'ネ': 'ne',
  'ノ': 'no',
  'ハ': 'ha',
  'ヒ': 'hi',
  'フ': 'fu',
  'ヘ': 'he',
  'ホ': 'ho',
  'バ': 'ba',
  'ビ': 'bi',
  'ブ': 'bu',
  'ベ': 'be',
  'ボ': 'bo',
  'パ': 'pa',
  'ピ': 'pi',
  'プ': 'pu',
  'ペ': 'pe',
  'ポ': 'po',
  'マ': 'ma',
  'ミ': 'mi',
  'ム': 'mu',
  'メ': 'me',
  'モ': 'mo',
  'ヤ': 'ya',
  'ユ': 'yu',
  'ヨ': 'yo',
  'ラ': 'ra',
  'リ': 'ri',
  'ル': 'ru',
  'レ': 're',
  'ロ': 'ro',
  'ワ': 'wa',
  'ヰ': 'i',
  'ヱ': 'e',
  'ヲ': 'o',
  'ン': 'n',
  'ヴ': 'vu',
  'ァ': 'a',
  'ィ': 'i',
  'ゥ': 'u',
  'ェ': 'e',
  'ォ': 'o',
  'ャ': 'ya',
  'ュ': 'yu',
  'ョ': 'yo',
  'ヮ': 'wa',
  'ヵ': 'ka',
  'ヶ': 'ke',
};

const Map<String, String> _digraph = {
  'キャ': 'kya',
  'キュ': 'kyu',
  'キョ': 'kyo',
  'ギャ': 'gya',
  'ギュ': 'gyu',
  'ギョ': 'gyo',
  'シャ': 'sha',
  'シュ': 'shu',
  'ショ': 'sho',
  'シェ': 'she',
  'ジャ': 'ja',
  'ジュ': 'ju',
  'ジョ': 'jo',
  'ジェ': 'je',
  'チャ': 'cha',
  'チュ': 'chu',
  'チョ': 'cho',
  'チェ': 'che',
  'ヂャ': 'ja',
  'ヂュ': 'ju',
  'ヂョ': 'jo',
  'ニャ': 'nya',
  'ニュ': 'nyu',
  'ニョ': 'nyo',
  'ヒャ': 'hya',
  'ヒュ': 'hyu',
  'ヒョ': 'hyo',
  'ビャ': 'bya',
  'ビュ': 'byu',
  'ビョ': 'byo',
  'ピャ': 'pya',
  'ピュ': 'pyu',
  'ピョ': 'pyo',
  'ミャ': 'mya',
  'ミュ': 'myu',
  'ミョ': 'myo',
  'リャ': 'rya',
  'リュ': 'ryu',
  'リョ': 'ryo',
  'ファ': 'fa',
  'フィ': 'fi',
  'フェ': 'fe',
  'フォ': 'fo',
  'フュ': 'fyu',
  'ティ': 'ti',
  'ディ': 'di',
  'トゥ': 'tu',
  'ドゥ': 'du',
  'テュ': 'tyu',
  'デュ': 'dyu',
  'ウィ': 'wi',
  'ウェ': 'we',
  'ウォ': 'wo',
  'ヴァ': 'va',
  'ヴィ': 'vi',
  'ヴェ': 've',
  'ヴォ': 'vo',
  'ヴュ': 'vyu',
  'ツァ': 'tsa',
  'ツィ': 'tsi',
  'ツェ': 'tse',
  'ツォ': 'tso',
  'イェ': 'ye',
  'クァ': 'kwa',
  'クィ': 'kwi',
  'クェ': 'kwe',
  'クォ': 'kwo',
  'グァ': 'gwa',
  'スィ': 'si',
  'ズィ': 'zi',
};

const Map<String, String> _macron = {'a': 'ā', 'i': 'ī', 'u': 'ū', 'e': 'ē', 'o': 'ō'};
const String _vowels = 'aeiouāīūēō';

/// Hiragana -> katakana (other characters unchanged).
String toKatakana(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if ((r >= 0x3041 && r <= 0x3096) || (r >= 0x309D && r <= 0x309E)) {
      b.writeCharCode(r + 0x60);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// Katakana -> hiragana (other characters unchanged).
String toHiragana(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if ((r >= 0x30A1 && r <= 0x30F6) || (r >= 0x30FD && r <= 0x30FE)) {
      b.writeCharCode(r - 0x60);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

bool isKanaChar(int r) =>
    (r >= 0x3041 && r <= 0x3096) ||
    (r >= 0x309D && r <= 0x309E) ||
    (r >= 0x30A1 && r <= 0x30FA) ||
    (r >= 0x30FC && r <= 0x30FE) ||
    r == 0x30FB;

/// True when every character is hiragana / katakana (incl. ー and ・).
bool isKana(String s) => s.isNotEmpty && s.runes.every(isKanaChar);

bool isKanji(int r) =>
    (r >= 0x4E00 && r <= 0x9FFF) ||
    (r >= 0x3400 && r <= 0x4DBF) ||
    r == 0x3005 ||
    (r >= 0xF900 && r <= 0xFAFF) ||
    (r >= 0x20000 && r <= 0x2FA1F);

class _Syl {
  _Syl(this.r, this.kana, {this.bare = false});
  String r;
  final String kana;
  final bool bare;
  bool lengthened = false;
}

/// Converts kana to Hepburn. Returns null when [kana] contains a character that is not kana.
String? kanaToHepburn(String kana, {bool verbFinalU = false}) {
  final k = toKatakana(kana);
  final chars = k.runes.map(String.fromCharCode).toList();
  final syl = <_Syl>[];
  var sokuon = false;
  var boundary = false;
  var i = 0;
  while (i < chars.length) {
    final ch = chars[i];
    if (ch == '|') {
      boundary = true;
      i++;
      continue;
    }
    if (ch == 'ッ') {
      sokuon = true;
      i++;
      continue;
    }
    if (ch == 'ー') {
      if (syl.isNotEmpty) {
        final p = syl.last;
        final last = p.r.isEmpty ? '' : p.r[p.r.length - 1];
        if (_macron.containsKey(last)) p.r = p.r.substring(0, p.r.length - 1) + _macron[last]!;
      }
      i++;
      continue;
    }
    if (ch == 'ヽ' || ch == 'ヾ') {
      if (syl.isNotEmpty) syl.add(_Syl(syl.last.r, syl.last.kana));
      i++;
      continue;
    }
    if (ch == '・') {
      syl.add(_Syl(' ', ch));
      i++;
      continue;
    }
    String r;
    if (i + 1 < chars.length && _digraph.containsKey(ch + chars[i + 1])) {
      r = _digraph[ch + chars[i + 1]]!;
      i += 2;
    } else if (_base.containsKey(ch)) {
      r = _base[ch]!;
      i++;
    } else {
      return null;
    }
    if (sokuon) {
      if (r.startsWith('ch')) {
        r = 't$r';
      } else if (!_vowels.contains(r[0]) && r[0] != 'n') {
        r = r[0] + r;
      }
      sokuon = false;
    }
    syl.add(_Syl(r, ch, bare: !boundary && r.length == 1 && 'アイウエオ'.contains(ch)));
    boundary = false;
  }
  // Long vowels (おう, おお, うう).
  final out = <_Syl>[];
  for (var idx = 0; idx < syl.length; idx++) {
    final s = syl[idx];
    if (s.bare && out.isNotEmpty && !out.last.lengthened) {
      final prev = out.last;
      final last = prev.r.isEmpty ? '' : prev.r[prev.r.length - 1];
      final protected = verbFinalU && idx == syl.length - 1 && s.kana == 'ウ';
      if (!protected && ((s.kana == 'ウ' && (last == 'o' || last == 'u')) || (s.kana == 'オ' && last == 'o'))) {
        prev.r = prev.r.substring(0, prev.r.length - 1) + _macron[last]!;
        prev.lengthened = true;
        continue;
      }
    }
    out.add(s);
  }
  final b = StringBuffer();
  for (var idx = 0; idx < out.length; idx++) {
    var r = out[idx].r;
    if (r == 'n' && out[idx].kana == 'ン' && idx + 1 < out.length) {
      final n = out[idx + 1].r;
      if (n.isNotEmpty && (_vowels.contains(n[0]) || n[0] == 'y')) r = "n'";
    }
    b.write(r);
  }
  return b.toString();
}

const Map<String, String> _special = {'コンニチハ': 'konnichiwa', 'コンバンハ': 'konbanwa'};

/// Reading (kana) -> Hepburn; [isGodanUVerb] protects the final う of verbs like 思う.
String? readingToHepburn(String reading, {bool isGodanUVerb = false}) {
  final k = toKatakana(reading);
  final sp = _special[k];
  if (sp != null) return sp;
  return kanaToHepburn(k, verbFinalU: isGodanUVerb && k.endsWith('ウ'));
}

/// Loose romaji search key: lowercase ASCII, macrons dropped, only letters/digits kept.
String foldRomaji(String s) {
  const m = {'ā': 'a', 'ī': 'i', 'ū': 'u', 'ē': 'e', 'ō': 'o', 'â': 'a', 'î': 'i', 'û': 'u', 'ê': 'e', 'ô': 'o'};
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final c = m[ch] ?? ch;
    if (RegExp(r'[a-z0-9]').hasMatch(c)) b.write(c);
  }
  return b.toString();
}

/// Romaji typed by the user (wāpuro or Hepburn) -> hiragana, for dictionary search.
/// Returns null when the input cannot be read as romaji.
String? romajiToHiragana(String input) {
  var s = input.toLowerCase().trim();
  const mac = {'ā': 'aa', 'ī': 'ii', 'ū': 'uu', 'ē': 'ee', 'ō': 'ou', 'â': 'aa', 'î': 'ii', 'û': 'uu', 'ê': 'ee', 'ô': 'ou'};
  mac.forEach((k, v) => s = s.replaceAll(k, v));
  s = s.replaceAll(RegExp(r"n['’]"), 'ŋ'); // explicit syllabic n (kin'youbi)
  s = s.replaceAll(RegExp(r"[\s'’\-]"), '');
  if (s.isEmpty || !RegExp(r'^[a-zŋ]+$').hasMatch(s)) return null;
  final b = StringBuffer();
  var i = 0;
  while (i < s.length) {
    if (s[i] == 'ŋ') {
      b.write('ん');
      i++;
      continue;
    }
    // sokuon: doubled consonant (not n)
    if (i + 1 < s.length && s[i] == s[i + 1] && !'aeioun'.contains(s[i])) {
      b.write('っ');
      i++;
      continue;
    }
    if (s.startsWith('nn', i) && (i + 2 == s.length || !'aeiouy'.contains(s[i + 2]))) {
      b.write('ん');
      i += 2;
      continue;
    }
    if (s.startsWith('tch', i)) {
      b.write('っ');
      i++;
      continue;
    }
    var matched = false;
    for (var len = 3; len >= 1; len--) {
      if (i + len > s.length) continue;
      final part = s.substring(i, i + len);
      final kana = _romajiKana[part];
      if (kana != null) {
        // "n" alone only when not followed by a vowel / y
        if (part == 'n' && i + 1 < s.length && 'aeiouy'.contains(s[i + 1])) continue;
        b.write(kana);
        i += len;
        matched = true;
        break;
      }
    }
    if (!matched) return null;
  }
  return b.toString();
}

final Map<String, String> _romajiKana = () {
  final m = <String, String>{};
  void add(String kata, String r) => m.putIfAbsent(r, () => toHiragana(kata));
  _digraph.forEach((k, v) => add(k, v));
  _base.forEach((k, v) {
    if ('ァィゥェォャュョヮヵヶヰヱヲヂヅ'.contains(k)) return;
    add(k, v);
  });
  // wāpuro / Kunrei alternatives
  const extra = {
    'si': 'し',
    'ti': 'ち',
    'tu': 'つ',
    'hu': 'ふ',
    'zi': 'じ',
    'di': 'ぢ',
    'du': 'づ',
    'sya': 'しゃ',
    'syu': 'しゅ',
    'syo': 'しょ',
    'tya': 'ちゃ',
    'tyu': 'ちゅ',
    'tyo': 'ちょ',
    'cya': 'ちゃ',
    'cyu': 'ちゅ',
    'cyo': 'ちょ',
    'zya': 'じゃ',
    'zyu': 'じゅ',
    'zyo': 'じょ',
    'jya': 'じゃ',
    'jyu': 'じゅ',
    'jyo': 'じょ',
    'wo': 'を',
    'xtu': 'っ',
    'ltu': 'っ',
  };
  m.addAll(extra);
  m['n'] = 'ん';
  return m;
}();
