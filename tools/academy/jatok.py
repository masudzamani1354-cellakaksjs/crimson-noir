"""Authored Japanese example notation -> display text, kana, exact romaji, tokens; plus a reading validator.

Notation (one sentence): tokens separated by spaces. Inside a token every kanji run is followed by its reading in
braces: 学生{がくせい}. A token that is a particle in its grammatical role starts with ^ (^は -> wa, ^へ -> e,
^を -> o). A token ending in 〜 or punctuation is attached to the previous token in the romaji.
Example: "私{わたし} ^は 学生{がくせい} です 。"

Romaji: data/hepburn.py (the same rules as the app's lib/romaji/kana_hepburn.dart), token by token; a token whose
kanji is followed by う okurigana is read as a verb (思う omou, not omō).
Readings: every (kanji run, reading) pair must exist in JmdictFurigana (Doublevil, CC BY-SA 4.0, derived from
JMdict), either as one of its ruby/rt segments or as a whole entry; otherwise the build stops. Nothing is guessed.
"""
import json, os, re, sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', '..', 'data'))
from hepburn import kana_to_hepburn  # noqa: E402

KANJI = r'[\u3400-\u9fff\uf900-\ufaff々〆ヵヶ]'
PUNCT = set('。、！？「」『』（）・…ー〜!?,.　')
PART = {'は': 'wa', 'へ': 'e', 'を': 'o'}


def parse(sentence: str):
    toks = []
    for raw in sentence.split():
        part = raw.startswith('^')
        t = raw[1:] if part else raw
        hyph = t.startswith('-') and len(t) > 1
        if hyph:
            t = t[1:]
        long_u = t.endswith('=')
        if long_u:
            t = t[:-1]
        surface = re.sub(r'\{[^}]*\}', '', t)
        kana = re.sub(r'(' + KANJI + r'+)\{([^}]*)\}', r'\2', t)
        pairs = re.findall(r'(' + KANJI + r'+)\{([^}]*)\}', t)
        if re.search(KANJI, kana):
            raise ValueError(f'kanji without reading in {raw!r} ({sentence})')
        toks.append({'s': surface, 'k': kana, 'p': part, 'pairs': pairs, 'h': hyph, 'lu': long_u})
    return toks


def romaji_of(tok):
    k = tok['k']
    if all(ch in PUNCT for ch in k):
        return {'。': '.', '、': ',', '！': '!', '？': '?', '…': '...', '「': '"', '」': '"', '〜': '~'}.get(k, '') if len(k) == 1 else ''
    if tok['p'] and k in PART:
        return PART[k]
    verb_u = bool(tok['pairs']) and tok['s'].endswith('う') and not tok.get('lu') and not tok['k'].endswith(('ょう', 'ゅう'))
    body = k.rstrip('。、！？」』…')
    tail = k[len(body):]
    if body in ('こんにちは', 'こんばんは'):  # greeting: the final は is the old topic particle (wa)
        r = kana_to_hepburn(body[:-1], False) + 'wa'
    else:
        r = kana_to_hepburn(body, verb_u)
    if r is None:
        raise ValueError(f'no romaji for {k!r}')
    for ch in tail:
        r += {'。': '.', '、': ',', '！': '!', '？': '?', '」': '"', '』': '"', '…': '...'}.get(ch, '')
    return r


def render(sentence: str):
    toks = parse(sentence)
    ja = ''.join(t['s'] for t in toks)
    kana = ''.join(t['k'] for t in toks)
    words, pend = [], ''
    for t in toks:
        r = romaji_of(t)
        if not r:
            continue
        if t['k'] in ('「', '『', '（'):
            pend += r
            continue
        if words and (t.get('h')):
            words[-1] += '-' + r
        elif words and not pend and (all(ch in PUNCT for ch in t['k']) or r in '.,!?"...'):
            words[-1] += r
        else:
            words.append(pend + r)
        pend = ''
    romaji = ' '.join(words)
    romaji = romaji[:1].upper() + romaji[1:] if False else romaji
    return {'ja': ja, 'kana': kana, 'romaji': romaji,
            'tok': [[t['s'], romaji_of(t), t['k']] + ([1] if t['p'] else []) for t in toks], 'pairs': [p for t in toks for p in t['pairs']]}


class ReadingCheck:
    def __init__(self, path):
        self.seg, self.whole = set(), set()
        with open(path, encoding='utf-8-sig') as f:
            for e in json.load(f):
                self.whole.add((e['text'], e['reading']))
                for fu in e['furigana']:
                    if 'rt' in fu:
                        self.seg.add((fu['ruby'], fu['rt']))
        self.bad = []

    def ok(self, run, reading):
        if (run, reading) in self.seg or (run, reading) in self.whole:
            return True
        # a run of several kanji may be several segments: try every split into known segments
        def split(r, k):
            if not r:
                return not k
            for i in range(1, len(r) + 1):
                for j in range(1, len(k) + 1):
                    if (r[:i], k[:j]) in self.seg and split(r[i:], k[j:]):
                        return True
            return False
        return len(run) <= 6 and split(run, reading)

    def check(self, rendered, where):
        for run, reading in rendered['pairs']:
            if not self.ok(run, reading):
                self.bad.append(f'{where}: {run}{{{reading}}}')
