#!/usr/bin/env python3
"""Builds the cooking packs (Culture → «آشپزی ژاپنی» / 「イラン料理」) from data/cooking.

    python3 tools/cooking/build_cooking.py            # validate + write app/assets/content/cooking_{fa,ja}.json
    python3 tools/cooking/build_cooking.py --check    # validate only (CI)
    python3 tools/cooking/build_cooking.py --thumbs   # also (re)make app/assets/cooking/*.webp from data/cooking/photos

Sources (written by people, in their own words, from the recorded sources in each recipe):
  data/cooking/src/fa_*.txt   Persian side: Japanese sweets and dishes, explained in Persian.
  data/cooking/src/ja_*.txt   Japanese side: Iranian sweets and dishes, explained in plain Japanese. Furigana is added
                              here on the harder kanji with readings verified against JmdictFurigana (tools/slang/ruby.py);
                              a word without a verified reading gets none — nothing is guessed.
  data/cooking/photos.json    the photo chosen for each recipe (a Wikimedia Commons file a person looked at and
                              confirmed shows that exact dish), with author, licence and file page. A recipe with no
                              confirmed photo has none (the app shows a plain tile) — never a look-alike.
  data/cooking/sources.json   per-recipe source URLs (Wikipedia articles in the dish's own language and English, the
                              Japanese government MAFF「うちの郷土料理」page when the recipe follows it).

A file may start with `added: YYYY-MM-DD` (when its recipes were added; default 2026-12-29) → the «جدید / 新» badge.
Recipe block format (one block per recipe, '#' lines are comments):
  @ id | sweet|dish | native name | reading (kana for Japanese, Latin for Persian) | name in the reader's language |
      servings | total minutes | difficulty 1-3 | flags (veg, pork, alc)
  about: background (1-3 sentences)
  i: quantity|unit|ingredient (note)        quantity '-' = to taste; units: g ml pc tbsp tsp pinch bunch
  s: minutes|step                           minutes > 0 shows a timer in step mode
  t: tip / common mistake
  x: hard-to-find ingredient => substitute and how to adjust
  alc: note on alcohol + the alcohol-free way     (sets alc)
  halal: note on pork + the halal way            (sets pork)
  alg: wheat, egg, soy, sesame, nuts, peanut, dairy, fish, shellfish
  src: maff:<key> | wiki | <url>
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
DATA = os.path.join(ROOT, 'data', 'cooking')
OUT = os.path.join(ROOT, 'app', 'assets', 'content')
THUMBS = os.path.join(ROOT, 'app', 'assets', 'cooking')

UNITS = {'g', 'ml', 'pc', 'tbsp', 'tsp', 'pinch', 'bunch'}
ALLERGENS = {'wheat', 'egg', 'soy', 'sesame', 'nuts', 'peanut', 'dairy', 'fish', 'shellfish'}
FLAGS = {'veg', 'pork', 'alc'}
CATS = {'sweet', 'dish'}
PACK_VERSION = 3  # bump on every content change (LearnPacks server updates compare `version`); v2 2026-12-30: ~100 per category; v3 2026-12-31: ja sweets 100, +12 photos
NEW_DATE = '2026-12-29'  # first release of the section: everything is «جدید / 新» for kNewDays in the app

KANA = re.compile(r'^[\u3040-\u309f\u30a0-\u30ffー・]+$')
JA_CHAR = re.compile(r'[\u3040-\u30ff\u3400-\u9fff]')
FA_CHAR = re.compile(r'[\u0600-\u06ff]')


# ───────────────────────────── parse ─────────────────────────────

def parse_file(path):
    recs, cur, errs = [], None, []
    added = NEW_DATE  # a file may start with `added: YYYY-MM-DD` (date its recipes were added → «جدید / 新» badge)
    for n, raw in enumerate(open(path, encoding='utf-8'), 1):
        line = raw.rstrip('\n')
        if not line.strip() or line.startswith('#'):
            continue
        where = f'{os.path.basename(path)}:{n}'
        if line.startswith('@ '):
            parts = [p.strip() for p in line[2:].split('|')]
            if len(parts) < 8:
                errs.append(f'{where}: header needs 8-9 fields')
                continue
            parts += [''] * (9 - len(parts))
            rid, cat, native, reading, local, serves, mins, diff, flags = parts[:9]
            cur = dict(id=rid, cat=cat, native=native, reading=reading, local=local, where=where, added=added,
                       flags=set(flags.split()), about='', ing=[], steps=[], tips=[], subs=[], alc='', halal='',
                       alg=[], src=[])
            try:
                cur['serves'], cur['minutes'], cur['difficulty'] = int(serves), int(mins), int(diff)
            except ValueError:
                errs.append(f'{where}: servings/minutes/difficulty must be integers')
            recs.append(cur)
            continue
        if cur is None and line.startswith('added:'):
            added = line.partition(':')[2].strip()
            if not re.fullmatch(r'\d{4}-\d{2}-\d{2}', added):
                errs.append(f'{where}: added must be YYYY-MM-DD')
            continue
        if cur is None:
            errs.append(f'{where}: line before the first @ header')
            continue
        key, _, val = line.partition(':')
        val = val.strip()
        if key == 'about':
            cur['about'] = val
        elif key == 'i':
            p = [x.strip() for x in val.split('|')]
            if len(p) < 3:
                errs.append(f'{where}: ingredient needs quantity|unit|name')
                continue
            q, u, name = p[0], p[1], p[2]
            note = p[3] if len(p) > 3 else ''
            qty = None
            if q not in ('-', ''):
                try:
                    qty = float(q)
                except ValueError:
                    errs.append(f'{where}: quantity {q!r}')
            if u and u not in UNITS:
                errs.append(f'{where}: unit {u!r}')
            cur['ing'].append(dict(q=qty, u=u or None, n=name, note=note))
        elif key == 's':
            m, _, text = val.partition('|')
            try:
                cur['steps'].append(dict(min=int(m), t=text.strip()))
            except ValueError:
                errs.append(f'{where}: step minutes {m!r}')
        elif key == 't':
            cur['tips'].append(val)
        elif key == 'x':
            a, sep, b = val.partition('=>')
            if not sep:
                errs.append(f'{where}: substitute needs "a => b"')
            cur['subs'].append(dict(item=a.strip(), use=b.strip()))
        elif key == 'alc':
            cur['alc'] = val
        elif key == 'halal':
            cur['halal'] = val
        elif key == 'alg':
            cur['alg'] = [a.strip() for a in val.split(',') if a.strip()]
        elif key == 'src':
            cur['src'] = [a.strip() for a in val.split('|') if a.strip()]
        else:
            errs.append(f'{where}: unknown key {key!r}')
    return recs, errs


def validate(side, recs):
    errs, seen = [], set()
    for r in recs:
        w = f"{r['where']} {r['id']}"
        if r['id'] in seen:
            errs.append(f'{w}: duplicate id')
        seen.add(r['id'])
        if r['cat'] not in CATS:
            errs.append(f'{w}: cat {r["cat"]!r}')
        if not r['flags'] <= FLAGS:
            errs.append(f'{w}: flags {r["flags"] - FLAGS}')
        if not set(r['alg']) <= ALLERGENS:
            errs.append(f'{w}: allergens {set(r["alg"]) - ALLERGENS}')
        if not (1 <= r.get('difficulty', 0) <= 3):
            errs.append(f'{w}: difficulty 1-3')
        if not r['about'] or len(r['ing']) < 1 or len(r['steps']) < 2:
            errs.append(f'{w}: needs about, ingredients and at least 2 steps')
        if 'pork' in r['flags'] and not r['halal']:
            errs.append(f'{w}: pork dish without a halal note')
        if r['halal'] and 'veg' in r['flags'] and 'pork' in r['flags']:
            errs.append(f'{w}: veg and pork')
        if ('fish' in r['alg'] or 'shellfish' in r['alg']) and 'veg' in r['flags']:
            errs.append(f'{w}: veg with fish/shellfish')
        if 'alc' in r['flags'] and not r['alc']:
            errs.append(f'{w}: alc flag without an alcohol note')
        text = ' '.join([r['about']] + [s['t'] for s in r['steps']] + r['tips'])
        if side == 'fa' and re.search(r'[۰-۹]\.[۰-۹]', text):
            errs.append(f'{w}: Persian decimal must use «٫» (۱٫۵), not «.»')
        if side == 'fa':
            if not KANA.match(r['reading']):
                errs.append(f'{w}: reading must be kana')
            if FA_CHAR.search(r['native']) or not JA_CHAR.search(r['native']):
                errs.append(f'{w}: native name must be Japanese')
            if JA_CHAR.search(r['local'] or ''):
                errs.append(f'{w}: Persian name has Japanese characters')
            if not FA_CHAR.search(text):
                errs.append(f'{w}: Persian side text is not Persian')
        else:
            if not FA_CHAR.search(r['native']):
                errs.append(f'{w}: native name must be Persian')
            if not re.match(r"^[a-z][a-z\- ']*$", r['reading']):
                errs.append(f'{w}: Finglish reading must be lower-case Latin')
            if FA_CHAR.search(text):
                errs.append(f'{w}: Japanese side text contains Persian script')
    return errs


# ───────────────────────────── readings ─────────────────────────────

_ROMAJI = {
    'きゃ': 'kya', 'きゅ': 'kyu', 'きょ': 'kyo', 'しゃ': 'sha', 'しゅ': 'shu', 'しょ': 'sho', 'ちゃ': 'cha', 'ちゅ': 'chu',
    'ちょ': 'cho', 'にゃ': 'nya', 'にゅ': 'nyu', 'にょ': 'nyo', 'ひゃ': 'hya', 'ひゅ': 'hyu', 'ひょ': 'hyo', 'みゃ': 'mya',
    'みゅ': 'myu', 'みょ': 'myo', 'りゃ': 'rya', 'りゅ': 'ryu', 'りょ': 'ryo', 'ぎゃ': 'gya', 'ぎゅ': 'gyu', 'ぎょ': 'gyo',
    'じゃ': 'ja', 'じゅ': 'ju', 'じょ': 'jo', 'びゃ': 'bya', 'びゅ': 'byu', 'びょ': 'byo', 'ぴゃ': 'pya', 'ぴゅ': 'pyu',
    'ぴょ': 'pyo', 'ふぁ': 'fa', 'ふぃ': 'fi', 'ふぇ': 'fe', 'ふぉ': 'fo', 'てぃ': 'ti', 'でぃ': 'di', 'しぇ': 'she',
    'ちぇ': 'che', 'じぇ': 'je',
}
_MONO = dict(zip(
    'あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんがぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽぁぃぅぇぉ',
    ['a', 'i', 'u', 'e', 'o', 'ka', 'ki', 'ku', 'ke', 'ko', 'sa', 'shi', 'su', 'se', 'so', 'ta', 'chi', 'tsu', 'te', 'to',
     'na', 'ni', 'nu', 'ne', 'no', 'ha', 'hi', 'fu', 'he', 'ho', 'ma', 'mi', 'mu', 'me', 'mo', 'ya', 'yu', 'yo', 'ra', 'ri',
     'ru', 're', 'ro', 'wa', 'o', 'n', 'ga', 'gi', 'gu', 'ge', 'go', 'za', 'ji', 'zu', 'ze', 'zo', 'da', 'ji', 'zu', 'de',
     'do', 'ba', 'bi', 'bu', 'be', 'bo', 'pa', 'pi', 'pu', 'pe', 'po', 'a', 'i', 'u', 'e', 'o']))


def kata2hira(s):
    return ''.join(chr(ord(c) - 0x60) if 0x30A1 <= ord(c) <= 0x30F6 else c for c in s)


def romaji(kana: str) -> str:
    """Hepburn romaji from a verified kana reading (mechanical, no guessing). One consistent variant: traditional
    Hepburn — ん before b/m/p is m (てんぷら → tempura), n' before a vowel or y, macrons for long vowels."""
    s, out, i = kata2hira(kana), [], 0
    while i < len(s):
        two = s[i:i + 2]
        if two in _ROMAJI:
            out.append(_ROMAJI[two]); i += 2; continue
        c = s[i]
        if c == 'っ' and i + 1 < len(s):
            nxt = _ROMAJI.get(s[i + 1:i + 3]) or _MONO.get(s[i + 1], '')
            out.append('t' if nxt.startswith('ch') else nxt[:1]); i += 1; continue
        if c == 'ー':
            if out and out[-1][-1:] in 'aiueo':
                out[-1] = out[-1][:-1] + {'a': 'ā', 'i': 'ī', 'u': 'ū', 'e': 'ē', 'o': 'ō'}[out[-1][-1]]
            i += 1; continue
        if c == 'ん' and i + 1 < len(s) and s[i + 1] in 'あいうえおやゆよ':
            out.append("n'"); i += 1; continue
        if c == 'ん' and i + 1 < len(s) and s[i + 1] in 'ばびぶべぼぱぴぷぺぽまみむめも':
            out.append('m'); i += 1; continue  # traditional Hepburn: tempura, shimbashi, namban
        if c in '・ ':
            out.append(' '); i += 1; continue
        out.append(_MONO.get(c, c)); i += 1
    # Hepburn long vowels: おう/おお → ō, うう → ū (the dish names have no o+u word boundary)
    return ''.join(out).replace('ou', 'ō').replace('oo', 'ō').replace('uu', 'ū')


def _cache_dir():
    for d in (os.environ.get('CN_DATA_CACHE'), os.path.join(ROOT, 'data', '.cache'), os.path.join(ROOT, '..', 'data_cache')):
        if d and os.path.exists(os.path.join(d, 'kanji.json')):
            return d
    raise SystemExit('kanji.json / JmdictFurigana cache not found (set CN_DATA_CACHE)')


def _rubifier():
    sys.path.insert(0, os.path.join(ROOT, 'tools', 'slang'))
    from ruby import Rubifier  # noqa: E402
    import tarfile
    cache = _cache_dir()
    jf = os.path.join(cache, 'JmdictFurigana.json')
    if os.path.exists(jf):
        data = json.load(open(jf, encoding='utf-8-sig'))
    else:
        with tarfile.open(jf + '.tar.gz') as t:
            m = [x for x in t.getmembers() if x.name.endswith('.json')][0]
            data = json.load(t.extractfile(m))
    return CookingRubifier(cache, data)


def _cooking_rubifier_class():
    sys.path.insert(0, os.path.join(ROOT, 'tools', 'slang'))
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from ruby import Rubifier, KANJI, hira  # noqa: E402
    import furigana_ctx as F  # noqa: E402

    class _CookingRubifier(Rubifier):
        """ruby.Rubifier + the context check for one-kanji words (furigana_ctx.py): a one-kanji word gets furigana
        only from a reviewed reading or a context rule; otherwise none."""

        def __init__(self, *a, **k):
            super().__init__(*a, **k)
            self.dropped: list[str] = []
            self.fixed: list[tuple[str, str, str]] = []

        def annotate(self, text: str) -> str:
            out = []
            toks = list(self.tok.tokenize(text))
            skip_to = -1
            for n, m in enumerate(toks):
                if n < skip_to:
                    continue
                s = m.surface()
                merged = False
                for comp, rd in F.COMPOUNDS.items():
                    j, acc = n, ''
                    while j < len(toks) and len(acc) < len(comp) and comp.startswith(acc + toks[j].surface()):
                        acc += toks[j].surface()
                        j += 1
                    if acc == comp and j - n > 1:
                        segs = self.pairs.get((comp, rd))
                        assert segs, f'{comp}《{rd}》 is not a JmdictFurigana entry'
                        out.append(''.join(f"{x['ruby']}《{x['rt']}》" if x.get('rt') else x['ruby'] for x in segs))
                        self.verified += 1
                        self.fixed.append((comp, '', rd))
                        skip_to, merged = j, True
                        break
                if merged:
                    continue
                if not KANJI.search(s) or not self.hard(s):
                    out.append(s)
                    continue
                r = hira(m.reading_form())
                w = self._word(s, r)
                kan = [c for c in s if KANJI.match(c)]
                if w is not None and len(kan) == 1:
                    k = kan[0]
                    prev, nxt = text[:m.begin()], text[m.end():]
                    prev_pos = toks[n - 1].part_of_speech()[0] if n else ''
                    if s == k:
                        rd = F.decide_bare(k, prev, prev_pos, nxt)
                        w = None if rd is None else f'{k}《{rd}》'
                    elif s[0] == k and re.fullmatch(r'[\u3040-\u309f]+', s[1:]):
                        dflt = re.match(r'^.《([^》]*)》', w)
                        rd = F.decide_okuri(k, dflt.group(1) if dflt else None, s, prev, nxt)
                        w = None if rd is None else f'{k}《{rd}》{s[1:]}'
                    if w is None:
                        self.dropped.append(s)
                    elif w != self._word(s, r):
                        self.fixed.append((s, self._word(s, r), w))
                if w is None:
                    self.skipped.append(s)
                    out.append(s)
                else:
                    self.verified += 1
                    out.append(w)
            res = ''.join(out)
            assert re.sub(r'《[^》]*》', '', res) == text, (text, res)
            return res

    return _CookingRubifier


def CookingRubifier(cache, data):
    return _cooking_rubifier_class()(cache, data)


_KANJI_CH = re.compile(r'[\u3400-\u9fff\uf900-\ufaff々]')


def _name_index(rb):
    if not hasattr(rb, '_name_exact'):
        ex, seg = {}, set()
        for (text, r), segs in rb.pairs.items():
            ex.setdefault(text, []).append((kata2hira(r), segs))
        for (b, r) in rb.seg:
            seg.add((b, kata2hira(r)))
        rb._name_exact, rb._name_seg = ex, seg
    return rb._name_exact, rb._name_seg


def name_ruby(rb, native: str, reading: str):
    """Furigana on every kanji of a Japanese dish name, verified against JmdictFurigana — never guessed:
    1. the whole name is a JmdictFurigana entry with this reading → its own segmentation;
    2. otherwise the name is aligned piece by piece: kana must equal the reading, and every kanji run must split into
       (kanji, reading) segments that JmdictFurigana itself uses somewhere in the dictionary.
    Returns (ruby, error)."""
    exact, seg = _name_index(rb)
    want = kata2hira(reading)
    for r, segs in exact.get(native, []):
        if r == want:
            return ''.join(f"{x['ruby']}《{kata2hira(x['rt'])}》" if x.get('rt') else x['ruby'] for x in segs), None
    memo = {}

    def go(i, j):
        if (i, j) in memo:
            return memo[(i, j)]
        if i == len(native):
            res = '' if j == len(want) else None
        elif not _KANJI_CH.match(native[i]):
            c = kata2hira(native[i])
            res = None
            if j < len(want) and (want[j] == c or (c == 'ー' and want[j] in 'あいうえお')):
                rest = go(i + 1, j + 1)
                res = None if rest is None else native[i] + rest
        else:
            res = None
            k = i
            while k < len(native) and _KANJI_CH.match(native[k]):
                k += 1
            for e in range(k, i, -1):  # longest kanji piece first
                base = native[i:e]
                for t in range(len(want), j, -1):
                    if (base, want[j:t]) in seg:
                        rest = go(e, t)
                        if rest is not None:
                            res = f'{base}《{want[j:t]}》' + rest
                            break
                if res is not None:
                    break
        memo[(i, j)] = res
        return res

    out = go(0, 0)
    if out is not None:
        return out, None
    # 3. the whole name with this reading is a JMdict entry (kanji form + reading), or the Japanese government MAFF
    #    「うちの郷土料理」 index lists the dish under this reading (data/cooking/maff_readings.json): the one kanji run
    #    gets what is left of the reading after the kana around it.
    src = 'JMdict' if (native, want) in _jmdict_pairs() else ('MAFF' if want in _maff_readings().get(native, []) else None)
    m = re.fullmatch(r'([^\u3400-\u9fff々]*)([\u3400-\u9fff々]+)([^\u3400-\u9fff々]*)', native)
    if src and m:
        pre, kan, post = kata2hira(m[1]), m[2], kata2hira(m[3])
        if want.startswith(pre) and want.endswith(post) and len(want) > len(pre) + len(post):
            return f"{m[1]}{kan}《{want[len(pre):len(want) - len(post) if post else None]}》{m[3]}", None
    return None, f'reading {reading} cannot be verified (JmdictFurigana, JMdict, MAFF)'


_JM = None
_MAFF = None


def _jmdict_pairs():
    global _JM
    if _JM is None:
        import gzip
        _JM = set()
        kebs, rebs = [], []  # streamed line by line (the whole XML in memory is several hundred MB)
        for line in gzip.open(os.path.join(_cache_dir(), 'JMdict_e_examp.gz'), 'rt', encoding='utf-8'):
            if line.startswith('<keb>'):
                kebs.append(line[5:line.index('</keb>')])
            elif line.startswith('<reb>'):
                rebs.append(line[5:line.index('</reb>')])
            elif line.startswith('</entry>'):
                for r in rebs:
                    for k in kebs:
                        _JM.add((k, kata2hira(r)))
                kebs, rebs = [], []
    return _JM


def _maff_readings():
    global _MAFF
    if _MAFF is None:
        _MAFF = json.load(open(os.path.join(DATA, 'maff_readings.json'), encoding='utf-8'))
    return _MAFF


# ───────────────────────────── build ─────────────────────────────

def load_side(side):
    recs, errs = [], []
    d = os.path.join(DATA, 'src')
    for f in sorted(os.listdir(d)):
        if f.startswith(side + '_') and f.endswith('.txt'):
            r, e = parse_file(os.path.join(d, f))
            recs += r
            errs += e
    return recs, errs + validate(side, recs)


def build(side, recs, photos, sources, rb):
    ja = side == 'ja'
    R = (lambda s: rb.annotate(s) if s else s) if ja else (lambda s: s)
    items, errs = [], []
    for r in recs:
        photo = photos.get(r['id'])
        src = []
        for s in r['src']:
            if s == 'wiki':
                src += sources.get(r['id'], {}).get('wiki', [])
            elif s.startswith('maff:'):
                m = sources.get('_maff', {}).get(s[5:])
                if not m:
                    errs.append(f"{r['id']}: unknown MAFF page {s}")
                else:
                    src.append(m)
            elif s.startswith('http'):
                src.append({'title': s, 'url': s})
        if not src:
            errs.append(f"{r['id']}: no source")
        it = {
            'id': f"{'jp' if side == 'fa' else 'ir'}.{r['id']}",
            'cat': r['cat'],
            'serves': r['serves'],
            'minutes': r['minutes'],
            'difficulty': r['difficulty'],
            'veg': 'veg' in r['flags'],
            'pork': 'pork' in r['flags'] or bool(r['halal']),
            'alcohol': 'alc' in r['flags'] or bool(r['alc']),
            'allergens': r['alg'],
            'about': R(r['about']),
            'ingredients': [{'q': i['q'], 'u': i['u'], 'n': R(i['n']), **({'note': R(i['note'])} if i['note'] else {})} for i in r['ing']],
            'steps': [{'t': R(s['t']), **({'min': s['min']} if s['min'] > 0 else {})} for s in r['steps']],
            'tips': [R(t) for t in r['tips']],
            'subs': [{'item': R(s['item']), 'use': R(s['use'])} for s in r['subs']],
            'sources': src,
            'added': r['added'],
        }
        if r['alc']:
            it['alcohol_note'] = R(r['alc'])
        if r['halal']:
            it['halal_note'] = R(r['halal'])
        if side == 'fa':
            ruby, err = name_ruby(rb, r['native'], r['reading'])
            if err:
                errs.append(f"{r['id']} {r['native']}: {err}")
                ruby = r['native']
            it.update(name_ja=ruby, reading=r['reading'], romaji=romaji(r['reading']), name_fa=r['local'])
        else:
            it.update(name_fa=r['native'], finglish=r['reading'], name_ja=R(r['local']))
        if photo:
            it['photo'] = {k: photo[k] for k in ('thumb', 'full', 'page', 'author', 'license', 'license_url', 'file') if k in photo}
        items.append(it)
    return items, errs


def pack(side, items):
    ja = side == 'ja'
    body = json.dumps(items, ensure_ascii=False, sort_keys=True)
    return {
        'version': PACK_VERSION,
        'side': side,
        'cuisine': 'jp' if side == 'fa' else 'ir',
        'updated': max(i['added'] for i in items),
        'src_sha256': hashlib.sha256(body.encode()).hexdigest(),
        'title': 'イラン料理《りょうり》' if ja else 'آشپزی ژاپنی',
        'cats': [
            {'id': 'sweet', 'title': 'お菓子《かし》・デザート' if ja else 'شیرینی و دسر'},
            {'id': 'dish', 'title': '料理《りょうり》' if ja else 'غذا'},
        ],
        'entries': items,
    }


def make_thumbs(photos):
    from PIL import Image  # maintenance-only dependency
    os.makedirs(THUMBS, exist_ok=True)
    raw = os.environ.get('CN_COOKING_PHOTOS') or os.path.join(DATA, 'photos')  # downloaded originals, not committed
    for rid, p in photos.items():
        src = os.path.join(raw, f'{rid}.jpg')
        if not os.path.exists(src):
            continue
        im = Image.open(src).convert('RGB')
        w, h = im.size
        tw, th = 360, 270
        s = max(tw / w, th / h)
        im = im.resize((max(tw, round(w * s)), max(th, round(h * s))), Image.LANCZOS)
        w, h = im.size
        cx, cy = p.get('cx', 0.5), p.get('cy', 0.5)
        left = min(max(0, round(w * cx - tw / 2)), w - tw)
        top = min(max(0, round(h * cy - th / 2)), h - th)
        im.crop((left, top, left + tw, top + th)).save(os.path.join(THUMBS, f'{rid}.webp'), 'WEBP', quality=58, method=6)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--check', action='store_true')
    ap.add_argument('--thumbs', action='store_true')
    a = ap.parse_args()
    photos = json.load(open(os.path.join(DATA, 'photos.json'), encoding='utf-8'))
    sources = json.load(open(os.path.join(DATA, 'sources.json'), encoding='utf-8'))
    if a.thumbs:
        make_thumbs(photos)
    rb = _rubifier()
    all_errs, report = [], {}
    for side in ('fa', 'ja'):
        recs, errs = load_side(side)
        items, e2 = build(side, recs, photos, sources, rb)
        all_errs += errs + e2
        for it in items:
            if 'photo' in it and not os.path.exists(os.path.join(THUMBS, it['photo']['thumb'].split('/')[-1])):
                all_errs.append(f"{it['id']}: thumbnail file missing")
        report[side] = {c: sum(1 for i in items if i['cat'] == c) for c in CATS}
        report[side]['photos'] = sum(1 for i in items if 'photo' in i)
        if not a.check:
            json.dump(pack(side, items), open(os.path.join(OUT, f'cooking_{side}.json'), 'w', encoding='utf-8'),
                      ensure_ascii=False, separators=(',', ':'))
    for e in all_errs:
        print('ERROR', e)
    print(json.dumps(report), f'furigana: {rb.verified} verified, {len(set(rb.skipped))} words left without (no verified reading)')
    print(f'one-kanji context check: {len(rb.fixed)} readings changed by context, {len(rb.dropped)} left without '
          f'(not reviewed / context undecided): {sorted(set(rb.dropped))}')
    for side in ('fa', 'ja'):
        for c in CATS:
            if report[side][c] < 50:
                all_errs.append(f'{side}: only {report[side][c]} {c}')
                print('ERROR', all_errs[-1])
    sys.exit(1 if all_errs else 0)


if __name__ == '__main__':
    main()
