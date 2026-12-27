#!/usr/bin/env python3
"""Pick the JMdict entries whose English glosses get a Persian translation, and write entries.jsonl.gz.

    python3 tools/dict_fa/select_entries.py --cache data/.cache --out entries.jsonl.gz

Selected: every entry with a common/priority tag on any form (news1, ichi1, spec1, spec2, gai1, nf01-nf24) plus
every JLPT N5-N1 word (data/build_assets.sh's lists, by JMdict sequence number). Ordered by usefulness (JLPT N5
first ... N1, then the rest by frequency rank) so a quota-limited run translates the most-used words first.
"""
import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'data'))
from common import PRIORITY_CODES, senses_hash, write_jsonl  # noqa: E402
from build_dict import load_jlpt_vocab, parse_jmdict, rank_of  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', default=os.path.join(HERE, '..', '..', 'data', '.cache'))
    ap.add_argument('--out', required=True)
    args = ap.parse_args()

    _, entries = parse_jmdict(os.path.join(args.cache, 'JMdict_e_examp.gz'))
    jlpt = load_jlpt_vocab(args.cache)
    rows = []
    n_pri = n_jlpt_only = 0
    for e in entries:
        pris = [p for k in e['kanji'] for p in k['pri']] + [p for r in e['kana'] for p in r['pri']]
        pri = any(p in PRIORITY_CODES for p in pris)
        lv = jlpt.get(e['seq'])
        if not pri and not lv:
            continue
        n_pri += pri
        n_jlpt_only += (not pri)
        _, rank = rank_of(pris)
        senses = [{'pos': s['pos'], 'misc': s['misc'] + s['field'] + s['dial'], 'gloss': s['gloss']}
                  for s in e['senses']]
        if not senses or any(not s['gloss'] for s in senses):
            continue  # sense i must stay sense.ord i in dict.sqlite; a gloss-less sense would break that
        w = e['kanji'][0]['text'] if e['kanji'] else e['kana'][0]['text']
        rows.append({'id': e['seq'], 'w': w, 'r': e['kana'][0]['text'], 'h': senses_hash(senses),
                     'jlpt': lv, 'rank': rank, 's': senses})
    rows.sort(key=lambda r: (-(r['jlpt'] or 0), r['rank'], r['id']))
    write_jsonl(args.out, rows)
    print(f'selected {len(rows)} entries (priority-tagged {n_pri}, JLPT-only {n_jlpt_only}), '
          f'{sum(len(r["s"]) for r in rows)} senses, {sum(1 for r in rows if r["jlpt"])} JLPT')


if __name__ == '__main__':
    main()
