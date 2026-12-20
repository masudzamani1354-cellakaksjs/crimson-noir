"""Kana -> Modified Hepburn (with macrons).

This is the Python twin of app/lib/romaji/kana_hepburn.dart and must stay in sync with it.
Both implement the same rules:
  * sokuon doubling (っち -> tchi, っか -> kka)
  * n' before vowels and y (きんよう -> kin'yō)
  * long vowels: おう/おお -> ō, うう -> ū, katakana ー -> macron on the previous vowel.
    aa / ii / ee / ei are NOT joined (they often straddle a morpheme boundary: 場合 = baai,
    先生 = sensei), which is the Modified Hepburn convention.
  * a verb whose reading ends in う keeps that う (思う = omou, not omō): pass verb_final_u=True.
  * '|' marks a morpheme boundary (小売 = こ|うり = kouri, not kōri): a vowel right after it is
    never merged into the previous syllable. Sokuon and n' work across it; it is not written.
    The boundaries come from JmdictFurigana (see data/furigana.py).
Particle rules (は→wa, へ→e, を→o) depend on part of speech and are applied by the caller.
"""
from __future__ import annotations

_BASE = {
    'ア': 'a', 'イ': 'i', 'ウ': 'u', 'エ': 'e', 'オ': 'o',
    'カ': 'ka', 'キ': 'ki', 'ク': 'ku', 'ケ': 'ke', 'コ': 'ko',
    'ガ': 'ga', 'ギ': 'gi', 'グ': 'gu', 'ゲ': 'ge', 'ゴ': 'go',
    'サ': 'sa', 'シ': 'shi', 'ス': 'su', 'セ': 'se', 'ソ': 'so',
    'ザ': 'za', 'ジ': 'ji', 'ズ': 'zu', 'ゼ': 'ze', 'ゾ': 'zo',
    'タ': 'ta', 'チ': 'chi', 'ツ': 'tsu', 'テ': 'te', 'ト': 'to',
    'ダ': 'da', 'ヂ': 'ji', 'ヅ': 'zu', 'デ': 'de', 'ド': 'do',
    'ナ': 'na', 'ニ': 'ni', 'ヌ': 'nu', 'ネ': 'ne', 'ノ': 'no',
    'ハ': 'ha', 'ヒ': 'hi', 'フ': 'fu', 'ヘ': 'he', 'ホ': 'ho',
    'バ': 'ba', 'ビ': 'bi', 'ブ': 'bu', 'ベ': 'be', 'ボ': 'bo',
    'パ': 'pa', 'ピ': 'pi', 'プ': 'pu', 'ペ': 'pe', 'ポ': 'po',
    'マ': 'ma', 'ミ': 'mi', 'ム': 'mu', 'メ': 'me', 'モ': 'mo',
    'ヤ': 'ya', 'ユ': 'yu', 'ヨ': 'yo',
    'ラ': 'ra', 'リ': 'ri', 'ル': 'ru', 'レ': 're', 'ロ': 'ro',
    'ワ': 'wa', 'ヰ': 'i', 'ヱ': 'e', 'ヲ': 'o', 'ン': 'n',
    'ヴ': 'vu',
    'ァ': 'a', 'ィ': 'i', 'ゥ': 'u', 'ェ': 'e', 'ォ': 'o',
    'ャ': 'ya', 'ュ': 'yu', 'ョ': 'yo', 'ヮ': 'wa', 'ヵ': 'ka', 'ヶ': 'ke',
}

_DIGRAPH = {
    'キャ': 'kya', 'キュ': 'kyu', 'キョ': 'kyo',
    'ギャ': 'gya', 'ギュ': 'gyu', 'ギョ': 'gyo',
    'シャ': 'sha', 'シュ': 'shu', 'ショ': 'sho', 'シェ': 'she',
    'ジャ': 'ja', 'ジュ': 'ju', 'ジョ': 'jo', 'ジェ': 'je',
    'チャ': 'cha', 'チュ': 'chu', 'チョ': 'cho', 'チェ': 'che',
    'ヂャ': 'ja', 'ヂュ': 'ju', 'ヂョ': 'jo',
    'ニャ': 'nya', 'ニュ': 'nyu', 'ニョ': 'nyo',
    'ヒャ': 'hya', 'ヒュ': 'hyu', 'ヒョ': 'hyo',
    'ビャ': 'bya', 'ビュ': 'byu', 'ビョ': 'byo',
    'ピャ': 'pya', 'ピュ': 'pyu', 'ピョ': 'pyo',
    'ミャ': 'mya', 'ミュ': 'myu', 'ミョ': 'myo',
    'リャ': 'rya', 'リュ': 'ryu', 'リョ': 'ryo',
    'ファ': 'fa', 'フィ': 'fi', 'フェ': 'fe', 'フォ': 'fo', 'フュ': 'fyu',
    'ティ': 'ti', 'ディ': 'di', 'トゥ': 'tu', 'ドゥ': 'du', 'テュ': 'tyu', 'デュ': 'dyu',
    'ウィ': 'wi', 'ウェ': 'we', 'ウォ': 'wo',
    'ヴァ': 'va', 'ヴィ': 'vi', 'ヴェ': 've', 'ヴォ': 'vo', 'ヴュ': 'vyu',
    'ツァ': 'tsa', 'ツィ': 'tsi', 'ツェ': 'tse', 'ツォ': 'tso',
    'イェ': 'ye', 'クァ': 'kwa', 'クィ': 'kwi', 'クェ': 'kwe', 'クォ': 'kwo', 'グァ': 'gwa',
    'スィ': 'si', 'ズィ': 'zi',
}

_MACRON = {'a': 'ā', 'i': 'ī', 'u': 'ū', 'e': 'ē', 'o': 'ō'}
_VOWELS = set('aeiou')


def to_katakana(s: str) -> str:
    out = []
    for ch in s:
        c = ord(ch)
        if 0x3041 <= c <= 0x3096 or 0x309D <= c <= 0x309E:
            out.append(chr(c + 0x60))
        else:
            out.append(ch)
    return ''.join(out)


def is_kana(s: str) -> bool:
    if not s:
        return False
    for ch in s:
        c = ord(ch)
        if not (0x3041 <= c <= 0x3096 or 0x30A1 <= c <= 0x30FA or ch in 'ーゝゞヽヾ・'):
            return False
    return True


def kana_to_hepburn(kana: str, verb_final_u: bool = False) -> str | None:
    """Return Hepburn for a kana string, or None if it contains non-kana characters."""
    k = to_katakana(kana)
    # syllables: list of [romaji, is_bare_vowel_kana]
    syl: list[list] = []
    i = 0
    n = len(k)
    pending_sokuon = False
    boundary = False
    while i < n:
        ch = k[i]
        if ch == '|':
            boundary = True
            i += 1
            continue
        if ch == 'ッ':
            pending_sokuon = True
            i += 1
            continue
        if ch == 'ー':
            if syl and syl[-1][0] and syl[-1][0][-1] in _MACRON:
                syl[-1][0] = syl[-1][0][:-1] + _MACRON[syl[-1][0][-1]]
            elif syl and syl[-1][0] and syl[-1][0][-1] in 'āīūēō':
                pass
            i += 1
            continue
        if ch in 'ヽヾ':  # iteration marks
            if syl:
                prev = syl[-1][0]
                syl.append([prev if ch == 'ヽ' else prev, False])
            i += 1
            continue
        if ch == '・':
            syl.append([' ', False])
            i += 1
            continue
        pair = k[i:i + 2]
        if len(pair) == 2 and pair in _DIGRAPH:
            r = _DIGRAPH[pair]
            i += 2
        elif ch in _BASE:
            r = _BASE[ch]
            i += 1
        else:
            return None
        if pending_sokuon:
            if r.startswith('ch'):
                r = 't' + r
            elif r[0] not in _VOWELS and r[0] != 'n':
                r = r[0] + r
            pending_sokuon = False
        is_bare = ch in 'アイウエオ' and len(r) == 1 and not boundary
        syl.append([r, is_bare, ch])
        boundary = False
        # n' before vowel / y
    # long vowels
    out: list[list] = []
    last_index = len(syl) - 1
    for idx, s in enumerate(syl):
        r = s[0]
        if len(s) > 2 and s[1] and out:
            prev = out[-1][0]
            protected = verb_final_u and idx == last_index and s[2] == 'ウ'
            if prev and not protected and out[-1][1] is not True:
                last = prev[-1]
                if (s[2] == 'ウ' and last in 'ou') or (s[2] == 'オ' and last == 'o'):
                    out[-1][0] = prev[:-1] + _MACRON[last]
                    out[-1][1] = True  # already lengthened: do not lengthen twice
                    continue
        out.append([r, False])
    res = []
    for idx, (r, _) in enumerate(out):
        if r == 'n' and idx + 1 < len(out):
            nxt = out[idx + 1][0]
            if nxt and (nxt[0] in _VOWELS or nxt[0] in 'āīūēō' or nxt[0] == 'y'):
                r = "n'"
        res.append(r)
    return ''.join(res)


_SPECIAL = {'コンニチハ': 'konnichiwa', 'コンバンハ': 'konbanwa'}


def reading_to_hepburn(reading: str, is_verb: bool = False) -> str | None:
    k = to_katakana(reading)
    if k in _SPECIAL:
        return _SPECIAL[k]
    return kana_to_hepburn(k, verb_final_u=is_verb and k.endswith('ウ'))


def fold_romaji(s: str) -> str:
    """Loose search key: lowercase ascii, macrons dropped, no apostrophes/spaces/hyphens."""
    tbl = str.maketrans({'ā': 'a', 'ī': 'i', 'ū': 'u', 'ē': 'e', 'ō': 'o', 'â': 'a', 'î': 'i',
                         'û': 'u', 'ê': 'e', 'ô': 'o'})
    s = s.lower().translate(tbl)
    return ''.join(c for c in s if c.isalnum())


if __name__ == '__main__':
    tests = {
        ('きょう', False): 'kyō', ('とうきょう', False): 'tōkyō', ('がっこう', False): 'gakkō',
        ('ひとり', False): 'hitori', ('おとな', False): 'otona', ('きのう', False): 'kinō',
        ('ちょっと', False): 'chotto', ('まって', False): 'matte', ('きんようび', False): "kin'yōbi",
        ('おもう', True): 'omou', ('おおさか', False): 'ōsaka', ('せんせい', False): 'sensei',
        ('ばあい', False): 'baai', ('コーヒー', False): 'kōhī', ('マッチ', False): 'matchi',
        ('しんよう', False): "shin'yō", ('こんにちは', False): 'konnichiwa', ('ぐうたら', False): 'gūtara',
        ('ほんや', False): "hon'ya", ('さんぽ', False): 'sanpo', ('ファイル', False): 'fairu',
        ('こ|うり', False): 'kouri', ('こうり', False): 'kōri', ('かっ|こう', False): 'kakkō',
        ('ほん|や', False): "hon'ya", ('みず|うみ', False): 'mizuumi', ('さと|おや', False): 'satooya',
        ('ほう|おう', False): 'hōō', ('おもう', True): 'omou', ('く|う', False): 'kuu', ('くう', False): 'kū',
    }
    bad = 0
    for (k, v), want in tests.items():
        got = reading_to_hepburn(k, v)
        if got != want:
            bad += 1
            print('FAIL', k, got, want)
    print('ok' if not bad else f'{bad} failures')
