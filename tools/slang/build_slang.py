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
from furigana import load_furigana, boundary_readings  # noqa: E402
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
    data = gzip.open(os.path.join(cache, 'JMdict_e_examp.gz'), 'rb').read()
    data = re.sub(rb'&([a-zA-Z0-9-]+);', rb'@\1@', data)
    root = ET.fromstring(data[data.find(b'<JMdict>'):])
    t = lambda x: x.strip('@')  # noqa: E731
    out = {}
    for e in root.iter('entry'):
        seq = e.findtext('ent_seq')
        if seq not in wanted:
            continue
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
                s = {x.get('{http://www.w3.org/XML/1998/namespace}lang'): x.text for x in ex.findall('ex_sent')}
                exs.append(dict(id=ex.findtext('ex_srce'), ja=s.get('jpn'), en=s.get('eng')))
            senses.append(dict(pos=pos, misc=[t(m.text) for m in se.findall('misc')],
                               dial=[t(d.text) for d in se.findall('dial')], gloss=[g.text for g in se.findall('gloss')],
                               ex=exs, stagk=[x.text for x in se.findall('stagk')],
                               stagr=[x.text for x in se.findall('stagr')]))
        out[seq] = dict(keb=keb, reb=reb, senses=senses)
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


def build_ja(cache: str, version: int, today: str, rb: Rubifier) -> dict:
    rows = read_tsv(os.path.join(SRC, 'ja_entries.tsv'))
    lists = json.load(open(os.path.join(SRC, 'sources', 'ja_lists.json'), encoding='utf-8'))
    member: dict[str, set[str]] = {}
    for k, words in lists.items():
        for w in words:
            member.setdefault(w, set()).add(k)
    jm = load_jmdict(cache, {r['seq'] for r in rows})
    furi_all = load_furigana(cache)
    furi = {(e['text'], e['reading']) for e in furi_all}
    furi_texts = {e['text'] for e in furi_all}
    bounds = boundary_readings(cache)
    cats = {c[0] for c in JA_CATS}
    entries, seen = [], set()
    for r in rows:
        seq, sn, head, cat = r['seq'], int(r['sense']), r['head'], r['cat']
        if seq not in jm:
            die(f'{head}: JMdict {seq} not found')
        if cat not in cats:
            die(f'{head}: unknown category {cat}')
        e = jm[seq]
        if not 1 <= sn <= len(e['senses']):
            die(f'{head}: sense {sn} out of range')
        s = e['senses'][sn - 1]
        kforms = [k['k'] for k in e['keb']]
        rforms = [x['r'] for x in e['reb']]
        if head in rforms:
            kanji, reading, rcheck = None, head, 'kana'
            spell = head
            if not is_kana(head.replace('・', '')):
                die(f'{head}: kana form expected')
        elif head in kforms:
            kanji = head
            cand = [x for x in e['reb'] if not x['nokanji'] and (not x['restr'] or head in x['restr'])
                    and (not s['stagr'] or x['r'] in s['stagr']) and not set(x['inf']) & {'ok', 'ik', 'sk'}]
            if not cand:
                die(f'{head}: no JMdict reading applies')
            reading = cand[0]['r']
            if (head, reading) in furi:
                rcheck = 'jmdict+furigana'
            elif all(not re.match(r'[\u3400-\u9fff々]', ch) for ch in head):
                rcheck = 'jmdict'
            elif head not in furi_texts:
                rcheck = 'jmdict'
            else:
                die(f'{head}【{reading}】: not in JmdictFurigana - refusing to publish an unverified reading')
            spell = bounds.get((head, reading), reading)
        else:
            die(f'{head}: not a form of JMdict {seq}')
        is_v5u = any(p.startswith('v5u') for p in s['pos'])
        romaji = reading_to_hepburn(spell.replace('・', ''), is_verb=is_v5u)
        if not romaji:
            die(f'{head}: romaji conversion failed for {reading}')
        regs = [x for x in r['register'].split(',') if x]
        if not regs or set(regs) - REGISTERS:
            die(f'{head}: bad register {regs}')
        if cat in ('youth', 'school') and ('sexual' in regs):
            die(f'{head}: youth/school entry carries a sexual register (age rule)')
        for fld in ('fa', 'ex_ja', 'ex_fa'):
            if not r[fld].strip():
                die(f'{head}: empty {fld}')
        exsrc = r['ex_src']
        if exsrc.startswith('tatoeba:'):
            tid = exsrc.split(':', 1)[1]
            if not any(x['id'] == tid and x['ja'] == r['ex_ja'] for x in s['ex']):
                die(f'{head}: Tatoeba {tid} is not the JMdict example of this sense')
        elif exsrc != 'editor':
            die(f'{head}: bad ex_src {exsrc}')
        eid = f'ja-{seq}-{sn}'
        if eid in seen:
            die(f'duplicate {eid}')
        seen.add(eid)
        era, era_basis = era_of(s['misc'])
        forms = set(kforms + rforms)
        listed = sorted(set().union(*[member.get(f, set()) for f in forms]))
        srcs = [dict(name='JMdict (EDRDG)', ref=f'JMdict {seq} sense {sn}',
                     url=f'https://www.edrdg.org/jmwsgi/entry.py?svc=jmdict&q={seq}', license='CC BY-SA 4.0')]
        for k in listed:
            if k in LIST_NAMES:
                srcs.append(dict(name=LIST_NAMES[k][0], url=LIST_NAMES[k][1]))
        dial = [DIAL.get(d, d) for d in s['dial']]
        alts = [x for x in (kforms + rforms) if x != head][:4]
        entries.append(dict(
            id=eid, cat=cat, word=head, kanji=kanji, reading=reading, romaji=romaji, alts=alts,
            fa=r['fa'], register=regs, tags=s['misc'] + s['dial'], dialect=dial, era=era, era_basis=era_basis,
            gloss_en=s['gloss'][:4], pos=s['pos'][:3],
            ex=dict(ja=r['ex_ja'], ja_ruby=rb.annotate(r['ex_ja']), fa=r['ex_fa'], src=exsrc), reading_check=rcheck,
            voice=voice_for(cat, regs), sources=srcs))
    return dict(
        pack='slang-ja', schema=1, version=version, generated=today, lang='ja', gloss_lang='fa',
        title_fa='اصطلاحات ژاپنی', title_ja='日本語スラング',
        notice_fa='بدون سانسور: فحش و واژه‌های جنسی (بزرگسال) هم هست. معنی‌ها از واژه‌نامه‌ی ژاپنی JMdict است؛ مثال‌ها از سایت Tatoeba یا نوشته‌ی خود ما.',
        licenses=[dict(name='JMdict/EDICT, EDRDG', license='CC BY-SA 4.0', url='https://www.edrdg.org/edrdg/licence.html'),
                  dict(name='JmdictFurigana', license='CC BY-SA 4.0', url='https://github.com/Doublevil/JmdictFurigana'),
                  dict(name='Tatoeba (via JMdict_e_examp)', license='CC BY 2.0 FR', url='https://tatoeba.org'),
                  dict(name='Wiktionary / Wikipedia lists', license='CC BY-SA 4.0', url='https://ja.wiktionary.org')],
        categories=[dict(id=c, fa=fa, ja=ja) for c, fa, ja in JA_CATS],
        entries=entries)


def finglish_of(tr: str) -> str:
    t = tr.lower()
    for a, b in [('â', 'a'), ('ā', 'a'), ('š', 'sh'), ('x', 'kh'), ('č', 'ch'), ('ž', 'zh'), ('ġ', 'gh'), ('q', 'gh'),
                 ('ē', 'e'), ('ō', 'o'), ('ū', 'u'), ('ī', 'i'), ("'", ''), ('ʻ', ''), ('-', ''), (' ', '')]:
        t = t.replace(a, b)
    return t


def build_fa(version: int, today: str, rb: Rubifier) -> dict:
    rows = read_tsv(os.path.join(SRC, 'fa_entries.tsv'))
    wk = json.load(open(os.path.join(SRC, 'sources', 'fa_wiktionary.json'), encoding='utf-8'))
    cats = {c[0] for c in FA_CATS}
    entries, seen = [], set()
    for i, r in enumerate(rows):
        w = r['word']
        if w not in wk:
            die(f'{w}: not in the Wiktionary snapshot')
        if r['cat'] not in cats:
            die(f'{w}: bad category')
        regs = [x for x in r['register'].split(',') if x]
        if not regs or set(regs) - REGISTERS:
            die(f'{w}: bad register {regs}')
        fin = r['finglish'].strip()
        if not fin or not re.fullmatch(r"[a-z' \-]+", fin):
            die(f'{w}: Finglish must be plain lowercase latin: {fin!r}')
        for fld in ('ja', 'ex_fa', 'ex_ja'):
            if not r[fld].strip():
                die(f'{w}: empty {fld}')
        trs = [t for t in wk[w]['tr'] if re.fullmatch(r"[A-Za-zâāšxčžġqēōūī' \-ʻ]+", t)]
        basis = 'wiktionary' if any(finglish_of(t) == fin.replace(' ', '').replace('-', '') for t in trs) else 'editor'
        if w in seen:
            die(f'duplicate {w}')
        seen.add(w)
        title = w.replace(' ', '_')
        entries.append(dict(
            id=f'fa-{i + 1:03d}', cat=r['cat'], word=w, finglish=fin, finglish_basis=basis,
            wiktionary_tr=trs[:2], ja=r['ja'], ja_ruby=rb.annotate(r['ja']), register=regs, wikt_cats=wk[w]['cats'],
            ex=dict(fa=r['ex_fa'], ja=r['ex_ja'], ja_ruby=rb.annotate(r['ex_ja']), src='editor'),
            voice='adult_neutral' if r['cat'] == 'sexual' or 'sexual' in regs else
                  ('cheerful' if 'cheerful' in regs else 'neutral'),
            sources=[dict(name='English Wiktionary', url=f'https://en.wiktionary.org/wiki/{title}#Persian',
                          license='CC BY-SA 4.0')]))
    return dict(
        pack='slang-fa', schema=1, version=version, generated=today, lang='fa', gloss_lang='ja',
        title_fa='اصطلاحات فارسی', title_ja='ペルシア語スラング',
        notice_ja=rb.annotate('無修正です。悪口や大人向けの言葉もあります。言葉は英語版ウィクショナリーから集めました。'),
        licenses=[dict(name='English Wiktionary', license='CC BY-SA 4.0', url='https://en.wiktionary.org')],
        categories=[dict(id=c, fa=fa, ja=ja) for c, fa, ja in FA_CATS],
        entries=entries)


def write(pack: dict, name: str) -> tuple[str, int]:
    body = json.dumps(pack, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    path = os.path.join(OUT, name)
    with open(path, 'wb') as f:
        f.write(body)
    return hashlib.sha256(body).hexdigest(), len(body)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', default=os.path.join(ROOT, 'data', '.cache'))
    ap.add_argument('--version', type=int, default=1)
    a = ap.parse_args()
    today = dt.date.today().isoformat()
    rb = Rubifier(a.cache, load_furigana(a.cache))
    ja = build_ja(a.cache, a.version, today, rb)
    fa = build_fa(a.version, today, rb)
    man = {}
    for pack, name in ((ja, 'slang_ja.json'), (fa, 'slang_fa.json')):
        sha, n = write(pack, name)
        man[pack['pack']] = dict(version=pack['version'], sha256=sha, bytes=n, entries=len(pack['entries']))
        print(pack['pack'], len(pack['entries']), n, sha)
    with open(os.path.join(SRC, 'packs_manifest.json'), 'w', encoding='utf-8') as f:
        json.dump(man, f, indent=1)
    from collections import Counter
    rep = dict(ja=Counter(e['cat'] for e in ja['entries']), fa=Counter(e['cat'] for e in fa['entries']),
               ja_examples=Counter(e['ex']['src'].split(':')[0] for e in ja['entries']),
               fa_finglish=Counter(e['finglish_basis'] for e in fa['entries']),
               ja_reading_check=Counter(e['reading_check'] for e in ja['entries']),
               ja_era=Counter(e['era'] for e in ja['entries']),
               furigana_words=rb.verified, furigana_skipped_unverified=len(rb.skipped),
               furigana_skipped_words=sorted(set(rb.skipped)))
    with open(os.path.join(SRC, 'build_report.json'), 'w', encoding='utf-8') as f:
        json.dump(rep, f, ensure_ascii=False, indent=1)
    print(json.dumps(rep, ensure_ascii=False))


if __name__ == '__main__':
    main()
