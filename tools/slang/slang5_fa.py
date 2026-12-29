#!/usr/bin/env python3
"""slang-5 (2026-12-29): more Persian rows for the Japanese side — maintenance helper, run once.

    python3 tools/slang/slang5_fa.py --raw <proverbs5 raw dir> --pages <fawikt_new_pages.json>

Adds, with every headword and every Persian meaning taken from a recorded source (nothing typed by hand, nothing
translated; new rows have meaning_src = none, so the app shows the source's Persian text and the labelled AI button):
  * kinaye-fa: Dehkhoda «امثال و حکم» headwords shaped like a کنایه (infinitive-ending phrases, «مثل …» similes) that
    proverbs-5 left out because Dehkhoda prints no prose explanation for them (only verse / cross references);
  * slang-fa and kinaye-fa: fa.wiktionary pages whose definition carries the label {{گفتگو}} (colloquial),
    {{عامیانه}} (slang), {{توهین‌آمیز}} / {{دشنام}} (insult) or, for multi-word phrases, {{مجاز}} (figurative);
    the Persian meaning is that definition line (wiki markup removed). The lines and their revision ids are added to
    data/slang/sources/fa_fawikt_lines.json; Dehkhoda headwords to data/slang/sources/fa_dehkhoda_amsal.json.
Ethnic / religious slurs stay out (proverbs5.SLUR_WORDS); non-Persian pages (Cyrillic, Latin) are skipped.
"""
from __future__ import annotations

import argparse
import csv
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import proverbs5 as P  # noqa: E402
from build_sections import fa_norm  # noqa: E402

SRC = P.SRC
LAB = re.compile(r'\{\{\s*(گفتگو|عامیانه|توهین‌آمیز|دشنام|مجاز)\s*(?:\|[^}]*)?\}\}'
                 r'|\(\s*(?:\[\[)?(گفتگو|عامیانه|توهین‌آمیز|دشنام|مجاز|زشت)(?:\]\])?\s*\)')
# As in slang-3, fa.wiktionary pages (CC BY-SA 4.0) are cited as fa.wiktionary; pages whose sources name Najafi's
# «فرهنگ فارسی عامیانه» (copyrighted, never used in this project) or Dehkhoda's Loghatnameh are skipped.
NOT_FREE = re.compile(r'نجفی|فرهنگ فارسی عامیانه|دهخدا|لغت‌نامه|لغتنامه')
COLS_FA = ['word', 'finglish', 'cat', 'register', 'ja', 'ex_fa', 'ex_ja', 'src', 'meaning_src', 'fa_meaning', 'fa_meaning_src']


def clean_line(l: str) -> str:
    s = re.sub(r'^#+\s*', '', l)
    s = LAB.sub('', s)
    s = P.clean_wiki(s)
    s = re.sub(r'←', ' ', s)
    s = s.lstrip(':： ').strip()
    s = re.sub(r'\s+', ' ', s)
    return s.strip()


def read(p):
    with open(p, encoding='utf-8', newline='') as f:
        return list(csv.DictReader(f, delimiter='\t', quoting=csv.QUOTE_NONE, escapechar='\\'))


def write(p, rows, cols):
    with open(p, 'w', encoding='utf-8', newline='') as f:
        w = csv.DictWriter(f, fieldnames=cols, delimiter='\t', quoting=csv.QUOTE_NONE, escapechar='\\',
                           lineterminator='\n', extrasaction='ignore')
        w.writeheader()
        for r in rows:
            w.writerow({c: (r.get(c) or '').replace('\t', ' ').replace('\n', ' ') for c in cols})


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--raw', required=True)
    ap.add_argument('--pages', required=True, nargs='+')
    a = ap.parse_args()
    sl = read(os.path.join(SRC, 'fa_entries.tsv'))
    kin = read(os.path.join(SRC, 'kinaye_fa.tsv'))
    prov = read(os.path.join(SRC, 'proverb_fa.tsv'))
    seen = {fa_norm(r['word']) for rows in (sl, kin, prov) for r in rows}
    rep = dict(slang_fawikt=0, kinaye_fawikt=0, kinaye_dk=0)

    # ---- fa.wiktionary pages ----
    pages = {}
    for fn in a.pages:
        pages.update(json.load(open(fn, encoding='utf-8')))
    rep['skipped_not_free'] = 0
    fawl_p = os.path.join(SRC, 'sources', 'fa_fawikt_lines.json')
    fawl = json.load(open(fawl_p, encoding='utf-8'))
    for title in sorted(pages):
        v = pages[title]
        if len(fa_norm(title)) < 3 or not re.fullmatch(r'[\u0600-\u06ff\u200c ]+', title) or fa_norm(title) in seen or P.has_any(title, P.SLUR_WORDS):
            continue
        refs = v['text'].split('منابع', 1)[1] if 'منابع' in v['text'] else ''
        if NOT_FREE.search(refs) or re.search(r'<ref[^>]*>[^<]*(نجفی|دهخدا)', v['text']):
            rep['skipped_not_free'] += 1
            continue
        defs = [l for l in v['text'].split('\n') if re.match(r'#[^:*]', l)]
        hit = None
        for l in defs:
            m = LAB.search(l)
            # the label must open the definition (a label further along belongs to a later sense of the line)
            if m and m.start() <= len(re.match(r'#+\s*', l).group(0)):
                hit = (l, m.group(1) or m.group(2))
                break
        if not hit:
            continue
        line, lab = hit
        meaning = clean_line(line)
        if len(fa_norm(meaning)) < 3 or not re.search('[\u0600-\u06ff]', meaning):
            continue
        multi = ' ' in title.strip() or '\u200c' in title
        rude = lab in ('توهین‌آمیز', 'دشنام', 'زشت') or P.has_any(title, P.VULGAR)
        if lab == 'مجاز' and not multi:
            continue
        seen.add(fa_norm(title))
        fawl[title] = dict(revid=v['revid'], lines=[line])
        if multi and (lab == 'مجاز' or P.is_kinaye(title) or len(title.split()) >= 2) and not (lab in ('عامیانه',) and len(title.split()) <= 2 and not P.is_kinaye(title)):
            cat = 'rude' if rude else ('body' if P.has_any(title, P.BODY) else 'situation')
            kin.append(dict(word=title, finglish='', cat=cat, register='rude' if rude else 'neutral', literal='', meaning='',
                            ex_fa='', ex_ja='', src=f'fawikt:{title}', equiv='', meaning_src='none',
                            fa_meaning=meaning, fa_meaning_src=f'fawikt:{title}'))
            rep['kinaye_fawikt'] += 1
        else:
            cat = 'insult' if rude else 'colloquial'
            sl.append(dict(word=title, finglish='', cat=cat, register='insult,rude' if rude else 'casual', ja='', ex_fa='',
                           ex_ja='', src=f'fawikt:{title}', meaning_src='none', fa_meaning=meaning,
                           fa_meaning_src=f'fawikt:{title}'))
            rep['slang_fawikt'] += 1
    json.dump(fawl, open(fawl_p, 'w', encoding='utf-8'), ensure_ascii=False, indent=0, sort_keys=True)

    # ---- Dehkhoda کنایه without a prose explanation ----
    dk = P.load_dehkhoda(a.raw)
    snap_p = os.path.join(SRC, 'sources', 'fa_dehkhoda_amsal.json')
    snap = json.load(open(snap_p, encoding='utf-8'))
    have = {(e['vol'], e['page'], e['h']) for e in snap['entries']}
    for e in dk:
        h = e['h']
        k = fa_norm(h)
        if len(k) < 5 or k in seen or not P.is_persian(h) or P.has_any(h, P.SLUR_WORDS) or e['page'] is None:
            continue
        simile = h.startswith(('مثل ', 'چون ')) and len(h.split()) <= 8
        if not (P.is_kinaye(h, e['def_']) or simile):
            continue
        seen.add(k)
        rude = P.has_any(h, P.VULGAR)
        cat = 'rude' if rude else ('body' if P.has_any(h, P.BODY) else ('people' if simile else 'situation'))
        fam = e['def_']
        kin.append(dict(word=h, finglish='', cat=cat, register='rude' if rude else 'neutral', literal='', meaning='',
                        ex_fa='', ex_ja='', src=f'dk:{e["vol"]}:{e["page"]}', equiv='', meaning_src='none',
                        fa_meaning=fam, fa_meaning_src=f'dk:{e["vol"]}:{e["page"]}' if fam else ''))
        if (e['vol'], e['page'], e['h']) not in have:
            snap['entries'].append({'h': e['h'], 'def': e['def_'], 'vol': e['vol'], 'page': e['page'], 'url': e['url']})
            have.add((e['vol'], e['page'], e['h']))
        rep['kinaye_dk'] += 1
    snap['entries'].sort(key=lambda x: (x['vol'], x['page'] or 0, x['h']))
    json.dump(snap, open(snap_p, 'w', encoding='utf-8'), ensure_ascii=False, indent=0)

    write(os.path.join(SRC, 'fa_entries.tsv'), sl, COLS_FA)
    write(os.path.join(SRC, 'kinaye_fa.tsv'), kin, P.COLS)
    rep.update(slang_total=len(sl), kinaye_total=len(kin))
    print(json.dumps(rep, ensure_ascii=False, indent=1))


if __name__ == '__main__':
    main()
