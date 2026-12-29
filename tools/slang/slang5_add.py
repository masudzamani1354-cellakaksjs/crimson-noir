#!/usr/bin/env python3
"""slang-5 (2026-12-29): append more hand-written Japanese rows (slang / kinaye / proverb) — maintenance helper, run once.

    python3 tools/slang/slang5_add.py --work <dir with sel_*.tsv and out/*.tsv> [--cache data/.cache]

Same rules as add_handwritten.py (slang-3): candidates are JMdict senses listed by select_candidates.py (tags
sl/net-sl/m-sl/col/vulg/X/derog/joc, id/euph, proverb/yoji); each Persian meaning in out/*.tsv was written by hand in
plain Persian from the JMdict English gloss of that entry + sense (meaning_src = jmdict-gloss). Nothing is machine
translated. Example = the Tatoeba sentence JMdict links to that sense (Japanese only), else none. Rows marked '-' were
skipped on purpose: plain words that are not slang/idioms, ethnic / national / religious slurs, and anything sexual
that involves minors or is non-consensual.
"""
from __future__ import annotations

import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from add_handwritten import (KIN_CODES, SLANG_CODES, SRC, ROOT, read_tsv, write_tsv, out_rows, jm_examples,  # noqa: E402
                             ja_register)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--work', required=True)
    ap.add_argument('--cache', default=os.path.join(ROOT, 'data', '.cache'))
    a = ap.parse_args()
    W = a.work
    plan = [('kinaye', 'kinaye_ja.tsv', ['kinaye'], KIN_CODES),
            ('proverb', 'proverb_ja.tsv', ['kotowaza', 'yoji'], None),
            ('slang', 'ja_entries.tsv', ['slang'], SLANG_CODES)]
    new, wanted, report = {}, set(), {}
    for sec, tsv, prefixes, codes in plan:
        rows = []
        for pre in prefixes:
            sel = read_tsv(os.path.join(W, f'sel_{pre}.tsv'))
            for p in out_rows(W, pre):
                idx, code, meaning = int(p[0]), p[1].strip(), p[2].strip()
                if code == '-' or meaning == '-':
                    continue
                s = sel[idx]
                if sec == 'proverb':
                    cat, reg = ('yoji' if pre == 'yoji' else 'kotowaza'), ('sexual' if code == 'ys' else '')
                else:
                    cat, reg = codes.get(code, code), ''
                rows.append(dict(seq=s['seq'], sense=s['sense'], head=s['head'], cat=cat, tags=s['tags'],
                                 meaning=meaning, reg=reg))
                wanted.add((s['seq'], s['sense']))
        new[sec] = rows
    exs = jm_examples(a.cache, wanted)
    for sec, tsv, prefixes, codes in plan:
        path = os.path.join(SRC, tsv)
        old = read_tsv(path)
        cols = list(old[0].keys())
        have = {(r['seq'], r['sense']) for r in old} | {r['head'] for r in old}
        added = 0
        for r in new[sec]:
            if (r['seq'], r['sense']) in have or r['head'] in have:
                continue
            have.add((r['seq'], r['sense']))
            have.add(r['head'])
            ex = exs.get((r['seq'], r['sense']))
            row = dict(seq=r['seq'], sense=r['sense'], head=r['head'], cat=r['cat'],
                       register=ja_register(r['tags'], r['cat'], r['reg']),
                       ex_ja=ex[1] if ex else '', ex_fa='', ex_src=f'tatoeba:{ex[0]}' if ex else '',
                       meaning_src='jmdict-gloss')
            if sec == 'slang':
                row['fa'] = r['meaning']
            else:
                row.update(literal='', meaning=r['meaning'], equiv='')
            if row['cat'] in ('youth', 'school') and 'sexual' in row['register']:
                row['register'] = 'casual'
            old.append(row)
            added += 1
        write_tsv(path, old, cols)
        report[tsv] = dict(added=added, total=len(old))
    print(json.dumps(report, ensure_ascii=False, indent=1))


if __name__ == '__main__':
    main()
