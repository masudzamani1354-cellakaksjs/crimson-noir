#!/usr/bin/env python3
"""proverbs-5: Japanese ⇄ Persian equivalents taken from en.wiktionary translation tables.

When an English proverb/idiom page lists both a Japanese and a Persian translation (snapshot:
data/slang/sources/enwikt_translations.json, with revision ids), the two are recorded there as translations of the same
saying. This script fills ONLY empty equivalents with such pairs (never replaces an equivalent we already wrote, never
overrides a «-» = we said there is none):
  * kinaye_ja / proverb_ja: equiv = the Persian text of the table (attested by the snapshot, src enwikt-tr).
  * kinaye_fa / proverb_fa: equiv = jm:<seq> of the Japanese text (a JMdict idiom/proverb entry; build checks it).
Pairs an editor judged to be word-for-word calques or loose matches are skipped (REJECT below); Arabic sayings skipped.
    python3 tools/slang/equiv_enwikt.py --cache <dir with JMdict_e_examp.gz>
"""
from __future__ import annotations

import argparse
import csv
import gzip
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.abspath(os.path.join(HERE, '..', '..', 'data', 'slang'))
sys.path.insert(0, HERE)
from build_sections import fa_norm  # noqa: E402

REJECT = {  # (Japanese, Persian) pairs that are calques or do not mean the same thing
    ('賽は投げられた', 'تاس‌ها پرتاب شده‌اند'), ('光陰矢の如し', 'زمان زود می گذرد'),
    ('転ばぬ先の杖', 'دیر آیَد دُرُسْت آیَد'), ('転ばぬ先の杖', 'دیر آیَد و شیر آیَد'),
    ('果報は寝て待て', 'عجله کار شیطان است'), ('蒔かぬ種は生えぬ', 'املای نانوشته غلط ندارد'),
    ('枯れ木に花咲く', 'وقت گل نی'), ('弘法筆を選ばず', 'پهلوان که باخت میگه نیرو من تنگ بود'),
}
COLS_JA = None


def read(p):
    with open(p, encoding='utf-8', newline='') as f:
        r = csv.DictReader(f, delimiter='\t', quoting=csv.QUOTE_NONE, escapechar='\\')
        return r.fieldnames, list(r)


def write(p, cols, rows):
    with open(p, 'w', encoding='utf-8', newline='') as f:
        w = csv.DictWriter(f, fieldnames=cols, delimiter='\t', quoting=csv.QUOTE_NONE, escapechar='\\', lineterminator='\n')
        w.writeheader()
        for r in rows:
            w.writerow({c: r.get(c, '') or '' for c in cols})


def jmdict_seqs(cache: str, texts: set[str]) -> dict[str, str]:
    out, seq = {}, None
    with gzip.open(os.path.join(cache, 'JMdict_e_examp.gz'), 'rt', encoding='utf-8') as f:
        for line in f:
            m = re.search(r'<ent_seq>(\d+)</ent_seq>', line)
            if m:
                seq = m.group(1)
                continue
            m = re.search(r'<(keb|reb)>([^<]+)</\1>', line)
            if m and m.group(2) in texts and m.group(2) not in out:
                out[m.group(2)] = seq
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', required=True)
    a = ap.parse_args()
    tr = json.load(open(os.path.join(SRC, 'sources', 'enwikt_translations.json'), encoding='utf-8'))['pages']
    pairs = []
    for page, v in tr.items():
        for j in v['ja']:
            jj = re.sub(r'[（(].*?[)）]', '', j).strip()
            for f in v['fa']:
                if (jj, f) in REJECT or re.search(r'(^|\s)(لا|ال\S+)(\s|$)', f):
                    continue
                pairs.append((jj, f, page))
    n_ja = n_fa = 0
    for kind in ('kinaye', 'proverb'):
        p = os.path.join(SRC, f'{kind}_ja.tsv')
        cols, rows = read(p)
        for r in rows:
            if r['equiv'].strip():
                continue
            hit = next(((f, pg) for j, f, pg in pairs if j == r['head']), None)
            if hit:
                r['equiv'] = hit[0]
                n_ja += 1
        write(p, cols, rows)
    jtexts = {j for j, _, _ in pairs}
    seqs = jmdict_seqs(a.cache, jtexts)
    for kind in ('kinaye', 'proverb'):
        p = os.path.join(SRC, f'{kind}_fa.tsv')
        cols, rows = read(p)
        for r in rows:
            if r['equiv'].strip():
                continue
            k = fa_norm(r['word'])
            hit = next(((j, pg) for j, f, pg in pairs if fa_norm(f) == k and j in seqs), None)
            if hit:
                r['equiv'] = f'jm:{seqs[hit[0]]}/{hit[0]}'
                n_fa += 1
        write(p, cols, rows)
    print(f'filled: Japanese rows {n_ja}, Persian rows {n_fa}')


if __name__ == '__main__':
    main()
