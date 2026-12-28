#!/usr/bin/env python3
"""List JMdict candidates for the slang / kinaye / proverb packs (maintenance helper, not run by CI).

    python3 tools/slang/select_candidates.py --cache data/.cache --out <dir>

Streams the whole JMdict_e_examp once and writes <dir>/cand_{slang,kinaye,proverb}.tsv with one row per
(entry, sense) that JMdict tags for that section (or that a ja/en Wiktionary list in data/slang/sources/ja_lists.json
names), whose headword reading passes the same check as the build (JMdict reading that applies to the form, and a
JmdictFurigana alignment for kanji forms). Rows already in the committed TSVs are skipped. Columns:
    seq sense head reading tags listed pri n_ex gloss
The Persian meanings are then written by hand from the gloss column (never machine-translated).
"""
from __future__ import annotations

import argparse
import csv
import gzip
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_slang as B  # noqa: E402

SLANG_TAGS = {'sl', 'net-sl', 'm-sl', 'col', 'vulg', 'X', 'derog', 'joc'}
KINAYE_TAGS = {'id', 'euph'}
PROVERB_TAGS = {'proverb', 'yoji'}
SLANG_LISTS = {'jawikt_zokugo', 'jawikt_netslang', 'jawikt_2ch', 'jawikt_higo', 'jawp_zokugo_cat', 'jawp_netslang_cat',
               'enwikt_ja_slang', 'enwikt_ja_netslang', 'enwikt_Japanese vulgarities', 'enwikt_Japanese derogatory terms',
               'enwikt_Japanese offensive terms', 'enwikt_Japanese colloquialisms', 'jawp_art_若者言葉', 'jawp_art_ギャル語'}
KINAYE_LISTS = {'jawikt_kanyouku', 'jawikt_enkyoku', 'enwikt_ja_idioms', 'enwikt_ja_euph'}
PROVERB_LISTS = {'jawikt_kotowaza', 'enwikt_ja_proverbs', 'enwikt_ja_yoji'}
# ethnic / religious / caste slurs stay out (README); matched on the English gloss
SLUR = re.compile(r'\b(burakumin|eta\b|hinin|koreans?\b|chinese\b|chink|jap\b|nigger|negro|foreigner.*derog|gaijin|'
                  r'christian|jew|ainu|caste)', re.I)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', default=os.path.join(B.ROOT, 'data', '.cache'))
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    furi_all = B.load_furigana(a.cache)
    furi = {(e['text'], e['reading']) for e in furi_all}
    furi_texts = {e['text'] for e in furi_all}
    lists = json.load(open(os.path.join(B.SRC, 'sources', 'ja_lists.json'), encoding='utf-8'))
    member: dict[str, set[str]] = {}
    for k, words in lists.items():
        for w in words:
            member.setdefault(w, set()).add(k)
    have = set()
    for name in ('ja_entries', 'kinaye_ja', 'proverb_ja'):
        for r in B.read_tsv(os.path.join(B.SRC, f'{name}.tsv')):
            have.add((r['seq'], r['sense']))
            have.add(r['seq'])
    t = lambda x: x.strip('@')  # noqa: E731
    out = {k: [] for k in ('slang', 'kinaye', 'proverb')}
    parser = ET.XMLPullParser(events=('end',))
    ent = re.compile(rb'&([a-zA-Z0-9-]+);')
    started = False
    with gzip.open(os.path.join(a.cache, 'JMdict_e_examp.gz'), 'rb') as f:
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
                if seq in have:
                    e.clear()
                    continue
                keb = [(k.findtext('keb'), [t(p.text) for p in k.findall('ke_inf')], [p.text for p in k.findall('ke_pri')])
                       for k in e.findall('k_ele')]
                reb = [dict(r=r.findtext('reb'), inf=[t(p.text) for p in r.findall('re_inf')],
                            restr=[x.text for x in r.findall('re_restr')], nokanji=r.find('re_nokanji') is not None,
                            pri=[p.text for p in r.findall('re_pri')]) for r in e.findall('r_ele')]
                forms = [k[0] for k in keb] + [x['r'] for x in reb]
                listed = set().union(*[member.get(w, set()) for w in forms]) if forms else set()
                pri = bool(any(k[2] for k in keb) or any(x['pri'] for x in reb))
                senses = e.findall('sense')
                for sn, se in enumerate(senses, 1):
                    misc = [t(m.text) for m in se.findall('misc')]
                    gl = [g.text for g in se.findall('gloss')]
                    stagr = [x.text for x in se.findall('stagr')]
                    stagk = [x.text for x in se.findall('stagk')]
                    nex = len(se.findall('example'))
                    tags = set(misc)
                    sec = None
                    if tags & PROVERB_TAGS or (sn == 1 and listed & PROVERB_LISTS and not tags & SLANG_TAGS):
                        sec = 'proverb'
                    elif tags & KINAYE_TAGS or (sn == 1 and listed & KINAYE_LISTS and not tags & SLANG_TAGS):
                        sec = 'kinaye'
                    elif tags & SLANG_TAGS or (sn == 1 and listed & SLANG_LISTS):
                        sec = 'slang'
                    if not sec or SLUR.search(' '.join(gl)):
                        continue
                    # headword: first kanji form usable for this sense (not irregular/rare/search-only), else kana
                    head = reading = None
                    kforms = [k for k in keb if not set(k[1]) & {'iK', 'oK', 'rK', 'sK', 'ateji'} and (not stagk or k[0] in stagk)]
                    usekana = 'uk' in misc or not kforms
                    if not usekana:
                        h = kforms[0][0]
                        cand = [x for x in reb if not x['nokanji'] and (not x['restr'] or h in x['restr'])
                                and (not stagr or x['r'] in stagr) and not set(x['inf']) & {'ok', 'ik', 'sk'}]
                        if cand:
                            r = cand[0]['r']
                            if (h, r) in furi:
                                head, reading = h, r
                            elif h not in furi_texts and not re.search(r'[\u3400-\u9fff々]', h):
                                head, reading = h, r
                    if head is None:
                        kr = [x for x in reb if (not stagr or x['r'] in stagr) and not set(x['inf']) & {'ok', 'ik', 'sk'}]
                        if not kr:
                            continue
                        head = reading = kr[0]['r']
                    out[sec].append([seq, str(sn), head, reading, ','.join(misc), ','.join(sorted(listed)),
                                     '1' if pri else '0', str(nex), '; '.join(gl[:4])])
                e.clear()
    os.makedirs(a.out, exist_ok=True)
    for sec, rows in out.items():
        with open(os.path.join(a.out, f'cand_{sec}.tsv'), 'w', encoding='utf-8', newline='') as f:
            w = csv.writer(f, delimiter='\t', lineterminator='\n')
            w.writerow(['seq', 'sense', 'head', 'reading', 'tags', 'listed', 'pri', 'n_ex', 'gloss'])
            w.writerows(rows)
        print(sec, len(rows))


if __name__ == '__main__':
    main()
