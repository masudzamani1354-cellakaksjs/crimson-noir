#!/usr/bin/env python3
"""Build the «اصطلاحات» (slang) packs: app/assets/content/slang_ja.json and slang_fa.json.

Maintenance script run by a developer (like data/gen_kanji_fa.py); CI only validates the committed packs.

    python3 tools/slang/build_slang.py --cache <dir with JMdict_e_examp.gz + JmdictFurigana.json.tar.gz + kanjidic2.xml.gz>
           [--version N]

Inputs (all committed):
  data/slang/ja_entries.tsv   one row per Japanese entry: JMdict seq + sense number, headword, category, the Persian
                              meaning/register/example written for Crimson Noir, example source (tatoeba:<id> = the
                              sentence JMdict_e_examp links to that sense, or "editor" = written for the app).
  data/slang/fa_entries.tsv   one row per Persian entry (headword = an en.wiktionary page title in a Persian slang,
                              vulgar, derogatory, offensive, colloquial or informal category).
  data/slang/sources/         snapshots of the public lists used as sources (ja/en Wiktionary categories,
                              ja.wikipedia articles/categories) and the Wiktionary extracts of every Persian headword.

Nothing is guessed:
  * every Japanese headword must be a form of its JMdict entry; the reading is the JMdict reading that applies to that
    form (re_restr / stagr honoured) and, for kanji headwords, must also exist as a JmdictFurigana (text, reading)
    alignment; kana headwords are their own reading.
  * romaji comes from data/hepburn.py exactly as the dictionary's romaji column (JmdictFurigana morpheme boundaries,
    v5u final-u rule), so the pack and the dictionary never disagree.
  * every Persian headword must be in the Wiktionary snapshot; Finglish is compared with the page's own
    transliteration (finglish_basis = "wiktionary" when it agrees, "editor" = Tehrani spoken form otherwise).
The script fails (exit 1) on any violation.
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import gzip
import hashlib
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'data'))
from hepburn import is_kana, reading_to_hepburn  # noqa: E402
import functools  # noqa: E402
import furigana as _furigana  # noqa: E402
# JmdictFurigana is large: load it once and share it (Rubifier, readings check, romaji boundaries)


class _Seg:
    """A JmdictFurigana segment ({"ruby", "rt"}) in a slot object: the build must fit next to other jobs."""
    __slots__ = ('ruby', 'rt')

    def __init__(self, ruby, rt):
        self.ruby, self.rt = ruby, rt

    def __getitem__(self, k):
        return getattr(self, k)

    def get(self, k, d=None):
        v = getattr(self, k, None)
        return d if v is None else v


class _Furi(_Seg):
    __slots__ = ('text', 'reading', 'furigana')

    def __init__(self, text, reading, furigana):
        self.text, self.reading, self.furigana = text, reading, furigana
        self.ruby = self.rt = None


def _slim(d: dict):
    if 'text' in d:
        return _Furi(sys.intern(d['text']), sys.intern(d['reading']), tuple(d.get('furigana') or ()))
    if 'ruby' in d:
        return _Seg(sys.intern(d['ruby']), sys.intern(d['rt']) if d.get('rt') else None)
    return d


@functools.lru_cache(maxsize=None)
def _load_furigana_slim(cache: str):
    import tarfile
    p = os.path.join(cache, 'JmdictFurigana.json')
    if os.path.exists(p):
        with open(p, encoding='utf-8-sig') as f:
            return json.load(f, object_hook=_slim)
    with tarfile.open(os.path.join(cache, 'JmdictFurigana.json.tar.gz'), 'r:gz') as t:
        m = next(x for x in t.getmembers() if x.name.endswith('JmdictFurigana.json'))
        return json.load(t.extractfile(m), object_hook=_slim)


load_furigana = _furigana.load_furigana = _load_furigana_slim
boundary_readings = _furigana.boundary_readings
sys.path.insert(0, HERE)
from ruby import Rubifier  # noqa: E402

SRC = os.path.join(ROOT, 'data', 'slang')
OUT = os.path.join(ROOT, 'app', 'assets', 'content')

JA_CATS = [
    ('youth', 'اصطلاحات جوانان', '若者言葉'),
    ('school', 'مدرسه و دانشگاه', '学校・学生言葉'),
    ('net', 'اینترنت و گیم', 'ネットスラング'),
    ('colloq', 'شکسته و محاوره‌ای', '口語・縮約形'),
    ('regional', 'لهجه‌ها (کانسای و…)', '方言'),
    ('insult', 'فحش و توهین', '罵倒語'),
    ('sexual', 'جنسی (بزرگسال)', '性的・卑語（成人）'),
]
FA_CATS = [
    ('youth', 'جوونانه و اینترنتی', '若者・ネット'),
    ('street', 'خیابانی', 'ストリート'),
    ('colloquial', 'عامیانه و محاوره', '口語'),
    ('insult', 'فحش و توهین', '罵倒語'),
    ('sexual', 'جنسی (بزرگسال)', '性的・卑語（成人）'),
]
REGISTERS = {'casual', 'cheerful', 'playful', 'flirty', 'rude', 'vulgar', 'sexual', 'insult', 'offensive',
             'neutral', 'angry', 'sad'}
DIAL = {'ksb': 'کانسای', 'osb': 'اوساکا', 'kyb': 'کیوتو', 'hob': 'هوکایدو', 'thb': 'توهوکو', 'kyu': 'کیوشو',
        'ktb': 'کانتو', 'rkb': 'ریوکیو', 'tsb': 'توسا', 'nab': 'ناگانو', 'tsug': 'تسوگارو'}
LIST_NAMES = {
    'jawikt_zokugo': ('ja.wiktionary カテゴリ:日本語 俗語', 'https://ja.wiktionary.org/wiki/カテゴリ:日本語_俗語'),
    'jawikt_netslang': ('ja.wiktionary カテゴリ:日本語 インターネットスラング',
                        'https://ja.wiktionary.org/wiki/カテゴリ:日本語_インターネットスラング'),
    'jawikt_2ch': ('ja.wiktionary カテゴリ:日本語 2ちゃんねるのスラング',
                   'https://ja.wiktionary.org/wiki/カテゴリ:日本語_2ちゃんねるのスラング'),
    'jawikt_higo': ('ja.wiktionary カテゴリ:日本語 卑語', 'https://ja.wiktionary.org/wiki/カテゴリ:日本語_卑語'),
    'jawp_zokugo_cat': ('ja.wikipedia Category:日本の俗語', 'https://ja.wikipedia.org/wiki/Category:日本の俗語'),
    'jawp_netslang_cat': ('ja.wikipedia Category:インターネットスラング',
                          'https://ja.wikipedia.org/wiki/Category:インターネットスラング'),
    'enwikt_ja_slang': ('en.wiktionary Category:Japanese slang', 'https://en.wiktionary.org/wiki/Category:Japanese_slang'),
    'enwikt_ja_netslang': ('en.wiktionary Category:Japanese internet slang',
                           'https://en.wiktionary.org/wiki/Category:Japanese_internet_slang'),
    'enwikt_Japanese vulgarities': ('en.wiktionary Category:Japanese vulgarities',
                                    'https://en.wiktionary.org/wiki/Category:Japanese_vulgarities'),
    'enwikt_Japanese derogatory terms': ('en.wiktionary Category:Japanese derogatory terms',
                                         'https://en.wiktionary.org/wiki/Category:Japanese_derogatory_terms'),
    'enwikt_Japanese offensive terms': ('en.wiktionary Category:Japanese offensive terms',
                                        'https://en.wiktionary.org/wiki/Category:Japanese_offensive_terms'),
    'enwikt_Japanese colloquialisms': ('en.wiktionary Category:Japanese colloquialisms',
                                       'https://en.wiktionary.org/wiki/Category:Japanese_colloquialisms'),
    'jawp_art_若者言葉': ('ja.wikipedia 若者言葉', 'https://ja.wikipedia.org/wiki/若者言葉'),
    'jawp_art_ギャル語': ('ja.wikipedia ギャル語', 'https://ja.wikipedia.org/wiki/ギャル語'),
}


def die(msg: str) -> None:
    print('ERROR', msg, file=sys.stderr)
    sys.exit(1)


def read_tsv(path: str) -> list[dict]:
    with open(path, encoding='utf-8', newline='') as f:
        return list(csv.DictReader(f, delimiter='\t', quoting=csv.QUOTE_NONE, escapechar='\\'))


def load_jmdict(cache: str, wanted: set[str]) -> dict[str, dict]:
    """The JMdict entries named in wanted. Streamed line by line (entities kept as @name@), so the whole file is
    never held in memory - the build has to run next to other jobs on a small machine."""
    t = lambda x: x.strip('@')  # noqa: E731
    out = {}
    parser = ET.XMLPullParser(events=('end',))
    started = False
    ent = re.compile(rb'&([a-zA-Z0-9-]+);')
    with gzip.open(os.path.join(cache, 'JMdict_e_examp.gz'), 'rb') as f:
        for line in f:
            if not started:
                if not line.startswith(b'<JMdict>'):
                    continue
                started = True
            parser.feed(ent.sub(rb'@\1@', line))
            for _, e in parser.read_events():
                if e.tag != 'entry':
                    continue
                seq = e.findtext('ent_seq')
                if seq in wanted:
                    keb = [dict(k=k.findtext('keb'), inf=[t(p.text) for p in k.findall('ke_inf')]) for k in e.findall('k_ele')]
                    reb = [dict(r=r.findtext('reb'), inf=[t(p.text) for p in r.findall('re_inf')],
                                restr=[x.text for x in r.findall('re_restr')], nokanji=r.find('re_nokanji') is not None)
                           for r in e.findall('r_ele')]
                    senses, lastpos = [], []
                    for se in e.findall('sense'):
                        pos = [t(p.text) for p in se.findall('pos')] or lastpos
                        lastpos = pos
                        exs = []
                        for ex in se.findall('example'):
                            sx = {x.get('{http://www.w3.org/XML/1998/namespace}lang'): x.text for x in ex.findall('ex_sent')}
                            exs.append(dict(id=ex.findtext('ex_srce'), ja=sx.get('jpn'), en=sx.get('eng')))
                        senses.append(dict(pos=pos, misc=[t(m.text) for m in se.findall('misc')],
                                           dial=[t(d.text) for d in se.findall('dial')], gloss=[g.text for g in se.findall('gloss')],
                                           ex=exs, stagk=[x.text for x in se.findall('stagk')],
                                           stagr=[x.text for x in se.findall('stagr')]))
                    out[seq] = dict(keb=keb, reb=reb, senses=senses)
                e.clear()
    parser.close()
    return out


def era_of(misc: list[str]) -> tuple[str, str]:
    if 'arch' in misc or 'obs' in misc:
        return 'obsolete', 'jmdict-tag'
    if 'dated' in misc:
        return 'dated', 'jmdict-tag'
    return 'current', 'jmdict-untagged'


def voice_for(cat: str, regs: list[str]) -> str:
    # Age rule: youth/school entries never get a seductive style; sexual entries only neutral adult voices.
    if cat == 'sexual' or 'sexual' in regs:
        return 'adult_neutral'
    if cat in ('youth', 'school'):
        return 'cheerful'
    if 'angry' in regs or cat == 'insult':
        return 'neutral'
    return 'cheerful' if 'cheerful' in regs else 'neutral'


JA_LICENSES = [dict(name='JMdict/EDICT, EDRDG', license='CC BY-SA 4.0', url='https://www.edrdg.org/edrdg/licence.html'),
               dict(name='JmdictFurigana', license='CC BY-SA 4.0', url='https://github.com/Doublevil/JmdictFurigana'),
               dict(name='Tatoeba (via JMdict_e_examp)', license='CC BY 2.0 FR', url='https://tatoeba.org'),
               dict(name='Wiktionary / Wikipedia lists', license='CC BY-SA 4.0', url='https://ja.wiktionary.org')]
IDIOM_LISTS = {'jawikt_kotowaza', 'jawikt_kanyouku', 'jawikt_enkyoku', 'enwikt_ja_idioms', 'enwikt_ja_proverbs',
               'enwikt_ja_yoji', 'enwikt_ja_euph'}


class Ctx:
    """Shared state of one build: JMdict (only the entries the TSVs name), JmdictFurigana, lists, furigana."""
    SRC = SRC
    REGISTERS = REGISTERS
    JA_LICENSES = JA_LICENSES
    die = staticmethod(die)
    read_tsv = staticmethod(read_tsv)

    def __init__(self, cache: str, rb: Rubifier):
        from build_sections import FaSources
        self.rb = rb
        wanted = set()
        for name in ('ja_entries', 'kinaye_ja', 'proverb_ja'):
            f = os.path.join(SRC, f'{name}.tsv')
            if os.path.exists(f):
                wanted |= {r['seq'] for r in read_tsv(f)}
        for name in ('kinaye_fa', 'proverb_fa'):
            f = os.path.join(SRC, f'{name}.tsv')
            if os.path.exists(f):
                wanted |= {m.group(1) for r in read_tsv(f) for m in [re.match(r'jm:(\d+)', r.get('equiv', '') or '')] if m}
        self.jm = load_jmdict(cache, wanted)
        furi_all = load_furigana(cache)
        self.furi = {(e['text'], e['reading']) for e in furi_all}
        self.furi_texts = {e['text'] for e in furi_all}
        self.bounds = boundary_readings(cache)
        lists = json.load(open(os.path.join(SRC, 'sources', 'ja_lists.json'), encoding='utf-8'))
        self.member: dict[str, set[str]] = {}
        for k, words in lists.items():
            for w in words:
                self.member.setdefault(w, set()).add(k)
        self.fa_sources = FaSources(os.path.join(SRC, 'sources'))

    def reading_of(self, e: dict, s: dict, head: str) -> tuple[str | None, str, str, str]:
        """(kanji, reading, reading_check, spelling for romaji) of a headword that is a form of JMdict entry e."""
        kforms = [k['k'] for k in e['keb']]
        rforms = [x['r'] for x in e['reb']]
        if head in rforms:
            if not is_kana(head.replace('・', '').replace('、', '')):
                die(f'{head}: kana form expected')
            return None, head, 'kana', head
        if head not in kforms:
            die(f'{head}: not a form of this JMdict entry')
        cand = [x for x in e['reb'] if not x['nokanji'] and (not x['restr'] or head in x['restr'])
                and (not s['stagr'] or x['r'] in s['stagr']) and not set(x['inf']) & {'ok', 'ik', 'sk'}]
        if not cand:
            die(f'{head}: no JMdict reading applies')
        reading = cand[0]['r']
        if (head, reading) in self.furi:
            rcheck = 'jmdict+furigana'
        elif all(not re.match(r'[\u3400-\u9fff々]', ch) for ch in head) or head not in self.furi_texts:
            rcheck = 'jmdict'
        else:
            die(f'{head}【{reading}】: not in JmdictFurigana - refusing to publish an unverified reading')
        return head, reading, rcheck, self.bounds.get((head, reading), reading)

    def ja_headword(self, r: dict, cats: set[str], section: str = 'slang') -> dict:
        """Everything a Japanese entry carries that does not depend on the section: JMdict form, verified reading,
        romaji, register, example (Tatoeba-checked), era, sources."""
        seq, sn, head, cat = r['seq'], int(r['sense']), r['head'], r['cat']
        if seq not in self.jm:
            die(f'{head}: JMdict {seq} not found')
        if cat not in cats:
            die(f'{head}: unknown category {cat}')
        e = self.jm[seq]
        if not 1 <= sn <= len(e['senses']):
            die(f'{head}: sense {sn} out of range')
        s = e['senses'][sn - 1]
        kforms = [k['k'] for k in e['keb']]
        rforms = [x['r'] for x in e['reb']]
        kanji, reading, rcheck, spell = self.reading_of(e, s, head)
        is_v5u = any(p.startswith('v5u') for p in s['pos'])
        parts = [reading_to_hepburn(x, is_verb=is_v5u) for x in spell.replace('・', '').split('、')]
        romaji = ' '.join(parts) if all(parts) else ''
        if not romaji:
            die(f'{head}: romaji conversion failed for {reading}')
        regs = [x for x in r['register'].split(',') if x]
        if not regs or set(regs) - REGISTERS:
            die(f'{head}: bad register {regs}')
        if cat in ('youth', 'school') and ('sexual' in regs):
            die(f'{head}: youth/school entry carries a sexual register (age rule)')
        # Example: optional (slang-3 rows carry none unless JMdict links a Tatoeba sentence to the sense). An editor
        # example needs both languages; a Tatoeba one needs the exact JMdict-linked Japanese (translation optional).
        exsrc = (r.get('ex_src') or '').strip()
        if exsrc.startswith('tatoeba:'):
            tid = exsrc.split(':', 1)[1]
            if not any(x['id'] == tid and x['ja'] == r['ex_ja'] for x in s['ex']):
                die(f'{head}: Tatoeba {tid} is not the JMdict example of this sense')
        elif exsrc == 'editor':
            for fld in ('ex_ja', 'ex_fa'):
                if not r[fld].strip():
                    die(f'{head}: empty {fld}')
        elif exsrc or r.get('ex_ja', '').strip() or r.get('ex_fa', '').strip():
            die(f'{head}: example without a valid source ({exsrc!r})')
        msrc = (r.get('meaning_src') or 'editor').strip()
        if msrc not in ('editor', 'jmdict-gloss'):
            die(f'{head}: bad meaning_src {msrc}')
        era, era_basis = era_of(s['misc'])
        forms = set(kforms + rforms)
        listed = sorted(set().union(*[self.member.get(f, set()) for f in forms]))
        srcs = [dict(name='JMdict (EDRDG)', ref=f'JMdict {seq} sense {sn}',
                     url=f'https://www.edrdg.org/jmwsgi/entry.py?svc=jmdict&q={seq}', license='CC BY-SA 4.0')]
        for k in listed:
            if k in LIST_NAMES:
                srcs.append(dict(name=LIST_NAMES[k][0], url=LIST_NAMES[k][1]))
        if section != 'slang':
            tags = set(s['misc'])
            if not (tags & {'id', 'proverb', 'yoji', 'euph', 'sl', 'col', 'vulg'} or set(listed) & IDIOM_LISTS):
                die(f'{head}: JMdict {seq}/{sn} is neither tagged as an idiom/proverb/euphemism nor listed in an idiom/proverb category')
        dial = [DIAL.get(d, d) for d in s['dial']]
        alts = [x for x in (kforms + rforms) if x != head][:4]
        pfx = '' if section == 'slang' else f'{section}-'
        return dict(
            id=f'{pfx}ja-{seq}-{sn}', cat=cat, word=head, kanji=kanji, reading=reading, romaji=romaji, alts=alts,
            register=regs, tags=s['misc'] + s['dial'], dialect=dial, era=era, era_basis=era_basis,
            gloss_en=s['gloss'][:4], pos=s['pos'][:3],
            ex=dict(ja=r['ex_ja'], ja_ruby=self.rb.annotate(r['ex_ja']), fa=r['ex_fa'], src=exsrc) if exsrc else None,
            reading_check=rcheck, meaning_src=msrc, sources=srcs)

    def ja_equiv(self, seq: str, form: str | None, word: str) -> dict:
        """A Japanese idiom/proverb named as the equivalent of a Persian one: must be a JMdict entry tagged as an
        idiom/proverb/yojijukugo (or listed in an idiom/proverb category); text + verified reading from JMdict."""
        if seq not in self.jm:
            die(f'{word}: equivalent JMdict {seq} not found')
        e = self.jm[seq]
        tags = {t for s in e['senses'] for t in s['misc']}
        forms = [k['k'] for k in e['keb']] + [x['r'] for x in e['reb']]
        listed = set().union(*[self.member.get(f, set()) for f in forms])
        if not (tags & {'id', 'proverb', 'yoji'} or listed & IDIOM_LISTS):
            die(f'{word}: equivalent JMdict {seq} is not an idiom/proverb')
        head = form or (e['keb'][0]['k'] if e['keb'] else e['reb'][0]['r'])
        kanji, reading, rcheck, spell = self.reading_of(e, e['senses'][0], head)
        gloss = next((s['gloss'][:2] for s in e['senses'] if set(s['misc']) & {'id', 'proverb', 'yoji'}), e['senses'][0]['gloss'][:2])
        return dict(text=head, reading=reading, reading_check=rcheck, src=f'JMdict {seq}', gloss_en=gloss,
                    url=f'https://www.edrdg.org/jmwsgi/entry.py?svc=jmdict&q={seq}')


def build_ja(ctx: Ctx, version: int, today: str) -> dict:
    rows = read_tsv(os.path.join(SRC, 'ja_entries.tsv'))
    cats = {c[0] for c in JA_CATS}
    entries, seen = [], set()
    for r in rows:
        base = ctx.ja_headword(r, cats)
        if base['id'] in seen:
            die(f'duplicate {base["id"]}')
        seen.add(base['id'])
        for fld in ('fa',):
            if not r[fld].strip():
                die(f'{r["head"]}: empty {fld}')
        regs = base['register']
        e = dict(base)
        e['fa'] = r['fa']
        e['voice'] = voice_for(r['cat'], regs)
        # keep the key order of schema 1 packs
        order = ['id', 'cat', 'word', 'kanji', 'reading', 'romaji', 'alts', 'fa', 'register', 'tags', 'dialect', 'era',
                 'era_basis', 'gloss_en', 'pos', 'ex', 'reading_check', 'meaning_src', 'voice', 'sources']
        entries.append({k: e[k] for k in order})
    return dict(
        pack='slang-ja', schema=2, version=version, generated=today, lang='ja', gloss_lang='fa',
        title_fa='اصطلاحات ژاپنی', title_ja='日本語スラング',
        notice_fa='بدون سانسور: فحش و واژه‌های جنسی (بزرگسال) هم هست. معنی‌ها را از روی تعریف واژه‌نامه‌ی ژاپنی JMdict به فارسی ساده نوشته‌ایم (ترجمه‌ی ماشینی نیست)؛ مثال‌ها از سایت Tatoeba یا نوشته‌ی خود ما.',
        licenses=JA_LICENSES,
        categories=[dict(id=c, fa=fa, ja=ja) for c, fa, ja in JA_CATS],
        entries=entries)


def finglish_of(tr: str) -> str:
    t = tr.lower()
    for a, b in [('â', 'a'), ('ā', 'a'), ('š', 'sh'), ('x', 'kh'), ('č', 'ch'), ('ž', 'zh'), ('ġ', 'gh'), ('q', 'gh'),
                 ('ē', 'e'), ('ō', 'o'), ('ū', 'u'), ('ī', 'i'), ("'", ''), ('ʻ', ''), ('-', ''), (' ', '')]:
        t = t.replace(a, b)
    return t


def build_fa(version: int, today: str, rb: Rubifier, fas=None) -> dict:
    rows = read_tsv(os.path.join(SRC, 'fa_entries.tsv'))
    wk = json.load(open(os.path.join(SRC, 'sources', 'fa_wiktionary.json'), encoding='utf-8'))
    fwk = json.load(open(os.path.join(SRC, 'sources', 'fa_fawiktionary.json'), encoding='utf-8'))
    cats = {c[0] for c in FA_CATS}
    entries, seen = [], set()
    for i, r in enumerate(rows):
        w = r['word']
        src = (r.get('src') or 'wikt').strip()
        fsrc = None
        if src == 'wikt':
            if w not in wk and w not in fwk:
                die(f'{w}: not in the Wiktionary snapshots (en.wiktionary / fa.wiktionary)')
        elif src == 'enwikt':
            if w not in wk:
                die(f'{w}: not in the en.wiktionary snapshot')
        elif src.startswith(('fawikt:', 'fawp:')):
            fsrc = fas.source(w, src)
            if not fsrc:
                die(f'{w}: not found in its fa.wiktionary page {src}')
        else:
            die(f'{w}: bad src {src}')
        if r['cat'] not in cats:
            die(f'{w}: bad category')
        regs = [x for x in r['register'].split(',') if x]
        if not regs or set(regs) - REGISTERS:
            die(f'{w}: bad register {regs}')
        fin = r['finglish'].strip()
        if fin and not re.fullmatch(r"[a-z' \-]+", fin):
            die(f'{w}: Finglish must be plain lowercase latin: {fin!r}')
        if not fin and (r.get('meaning_src') or 'editor') == 'editor':
            die(f'{w}: editor rows need Finglish')
        msrc = (r.get('meaning_src') or 'editor').strip()
        if msrc not in ('editor', 'source-def', 'none'):
            die(f'{w}: bad meaning_src {msrc}')
        if msrc == 'none':
            if r['ja'].strip() or r['ex_fa'].strip() or r['ex_ja'].strip():
                die(f'{w}: a row without a Japanese meaning (none) carries no Japanese text or example')
        elif not r['ja'].strip():
            die(f'{w}: empty ja')
        fam, fams = (r.get('fa_meaning') or '').strip(), (r.get('fa_meaning_src') or '').strip()
        fa_src = None
        if fam:
            fa_src = fas.fa_meaning_ok(w, fam, fams)
            if not fa_src:
                die(f'{w}: Persian meaning not found as the explanation in its source {fams}')
        has_ex = bool(r['ex_fa'].strip() or r['ex_ja'].strip())
        if has_ex and not (r['ex_fa'].strip() and r['ex_ja'].strip()):
            die(f'{w}: example needs both languages')
        trs = [t for t in (wk[w]['tr'] if w in wk else []) if re.fullmatch(r"[A-Za-zâāšxčžġqēōūī' \-ʻ]+", t)]
        basis = ('wiktionary' if any(finglish_of(t) == fin.replace(' ', '').replace('-', '') for t in trs) else 'editor') if fin else ''
        from build_sections import fa_norm
        if fa_norm(w) in seen:
            die(f'duplicate {w}')
        seen.add(fa_norm(w))
        title = w.replace(' ', '_')
        entries.append(dict(
            id=f'fa-{i + 1:03d}', cat=r['cat'], word=w, finglish=fin, finglish_basis=basis,
            wiktionary_tr=trs[:2], ja=r['ja'], ja_ruby=rb.annotate(r['ja']) if r['ja'] else '', register=regs,
            **({'fa_meaning': fam, 'fa_meaning_src': fa_src} if fam else {}),
            wikt_cats=wk[w]['cats'] if w in wk else (fwk[w]['cats'] if w in fwk else []),
            meaning_src=msrc,
            ex=dict(fa=r['ex_fa'], ja=r['ex_ja'], ja_ruby=rb.annotate(r['ex_ja']), src='editor') if has_ex else None,
            voice='adult_neutral' if r['cat'] == 'sexual' or 'sexual' in regs else
                  ('cheerful' if 'cheerful' in regs else 'neutral'),
            sources=[fsrc] if fsrc else
                    [dict(name='English Wiktionary', url=f'https://en.wiktionary.org/wiki/{title}#Persian',
                          license='CC BY-SA 4.0') if w in wk else
                     dict(name='ویکی‌واژه (fa.wiktionary)', url=f'https://fa.wiktionary.org/wiki/{title}', license='CC BY-SA 4.0')]))
    return dict(
        pack='slang-fa', schema=3, version=version, generated=today, lang='fa', gloss_lang='ja',
        title_fa='اصطلاحات فارسی', title_ja='ペルシア語スラング',
        notice_ja=rb.annotate('無修正です。悪口や大人向けの言葉もあります。言葉と意味はウィクショナリー（英語版・ペルシア語版）の説明をもとに、やさしい日本語で書きました。機械翻訳ではありません。日本語の意味がない言葉は、出典のペルシア語の説明と「AIで意味を見る」（AIの説明はまちがうことがあります）で読めます。'),
        licenses=[dict(name='English Wiktionary', license='CC BY-SA 4.0', url='https://en.wiktionary.org'),
                  dict(name='ویکی‌واژه (fa.wiktionary)', license='CC BY-SA 4.0', url='https://fa.wiktionary.org')],
        categories=[dict(id=c, fa=fa, ja=ja) for c, fa, ja in FA_CATS],
        entries=entries)


def write(pack: dict, name: str) -> tuple[str, int]:
    body = json.dumps(pack, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    path = os.path.join(OUT, name)
    with open(path, 'wb') as f:
        f.write(body)
    return hashlib.sha256(body).hexdigest(), len(body)


def equiv_counts(p: dict) -> dict:
    from collections import Counter
    return dict(Counter('none' if (e.get('equiv') or {}).get('none') else ('given' if e.get('equiv') else 'not given')
                        for e in p['entries']))


def age_of(pack: dict, e: dict) -> int:
    """Age tag (the app hides entries above the user's age group, AgeGroup.maxAge 0/14/18): explicit sexual slang 18,
    every slang entry and every rude / vulgar / insulting idiom or proverb 14, other idioms and proverbs 0."""
    regs = set(e.get('register') or [])
    if e.get('cat') in ('sexual', 'adult') or 'sexual' in regs or e.get('voice') == 'adult_neutral':
        return 18
    if pack.get('section', 'slang') == 'slang':
        return 14
    if e.get('cat') in ('rude', 'insult') or regs & {'rude', 'vulgar', 'insult', 'offensive'}:
        return 14
    return 0


def with_age_and_added(pack: dict, added: dict) -> dict:
    """Adds `age` to every entry and `added` (date) to entries listed in data/slang/added.json for this pack; the pack
    gets `new_since` = the newest date, so the app badges those entries «جدید / 新»."""
    ents = []
    for e in pack['entries']:
        e = dict(e, age=age_of(pack, e))
        d = added.get(e['word'])
        if d:
            e['added'] = d
        ents.append(e)
    out = dict(pack, entries=ents)
    if added:
        out['new_since'] = max(added.values())
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', default=os.path.join(ROOT, 'data', '.cache'))
    ap.add_argument('--version', type=int, default=None, help='pack version (default: from packs_manifest.json, +1 when the content changed)')
    a = ap.parse_args()
    from build_sections import build_ja_section, build_fa_section
    today = dt.date.today().isoformat()
    rb = Rubifier(a.cache, load_furigana(a.cache))
    ctx = Ctx(a.cache, rb)
    man_path = os.path.join(SRC, 'packs_manifest.json')
    old = json.load(open(man_path, encoding='utf-8')) if os.path.exists(man_path) else {}
    builders = [
        ('slang_ja.json', lambda v: build_ja(ctx, v, today)),
        ('slang_fa.json', lambda v: build_fa(v, today, rb, ctx.fa_sources)),
        ('kinaye_ja.json', lambda v: build_ja_section(ctx, 'kinaye', v, today)),
        ('proverb_ja.json', lambda v: build_ja_section(ctx, 'proverb', v, today)),
        ('kinaye_fa.json', lambda v: build_fa_section(ctx, 'kinaye', v, today)),
        ('proverb_fa.json', lambda v: build_fa_section(ctx, 'proverb', v, today)),
    ]
    added_p = os.path.join(SRC, 'added.json')
    added = json.load(open(added_p, encoding='utf-8')) if os.path.exists(added_p) else {}
    man, packs = {}, []
    for name, fn in builders:
        probe = fn(1)
        pname = probe['pack']
        probe = with_age_and_added(probe, added.get(pname, {}))
        prev = old.get(pname, {})
        # content fingerprint without version/date: the version goes up only when the content changed
        fp = hashlib.sha256(json.dumps({k: v for k, v in probe.items() if k not in ('version', 'generated')},
                                       ensure_ascii=False, sort_keys=True).encode()).hexdigest()
        if a.version is not None:
            ver = a.version
        elif prev.get('content') == fp:
            ver = prev['version']
        else:
            ver = prev.get('version', 0) + 1
        pack = dict(probe, version=ver, generated=prev.get('generated', today) if prev.get('content') == fp else today)
        sha, n = write(pack, name)
        man[pname] = dict(version=ver, sha256=sha, bytes=n, entries=len(pack['entries']), content=fp, generated=pack['generated'])
        packs.append(pack)
        print(pname, len(pack['entries']), n, sha)
    with open(man_path, 'w', encoding='utf-8') as f:
        json.dump(man, f, indent=1)
    from collections import Counter
    rep = {p['pack']: dict(Counter(e['cat'] for e in p['entries'])) for p in packs}
    ja, fa = packs[0], packs[1]
    rep.update(ja_examples=Counter((e['ex'] or {}).get('src', 'none').split(':')[0] for p in packs if p['lang'] == 'ja' for e in p['entries']),
               meaning_src={p['pack']: dict(Counter(e.get('meaning_src', 'editor') for e in p['entries'])) for p in packs},
               fa_finglish=Counter(e['finglish_basis'] or 'none' for e in fa['entries']),
               ja_reading_check=Counter(e['reading_check'] for p in packs if p['lang'] == 'ja' for e in p['entries']),
               ja_era=Counter(e['era'] for e in ja['entries']),
               equivalents={p['pack']: equiv_counts(p) for p in packs if p.get('section') in ('kinaye', 'proverb')},
               furigana_words=rb.verified, furigana_skipped_unverified=len(rb.skipped),
               furigana_skipped_words=sorted(set(rb.skipped)))
    with open(os.path.join(SRC, 'build_report.json'), 'w', encoding='utf-8') as f:
        json.dump(rep, f, ensure_ascii=False, indent=1)
    print(json.dumps({k: v for k, v in rep.items() if k != 'furigana_skipped_words'}, ensure_ascii=False))


if __name__ == '__main__':
    main()
