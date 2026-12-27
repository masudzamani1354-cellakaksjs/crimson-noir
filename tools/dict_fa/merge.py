#!/usr/bin/env python3
"""Merge the previous Persian glosses with new shard outputs into one validated dict_fa.jsonl.gz.

    python3 tools/dict_fa/merge.py --entries entries.jsonl.gz --prev dict_fa.jsonl.gz \
        --shards shard-*.jsonl --out dict_fa.jsonl.gz --stats stats.json

Keeps only rows whose English hash matches the current entry and that pass validation (one non-empty Persian
line per sense, no stray Latin words). Newer rows win. Output is sorted by id and byte-stable for the same rows.
"""
import argparse
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from common import read_jsonl, validate, write_jsonl  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--entries', required=True)
    ap.add_argument('--prev', default='')
    ap.add_argument('--shards', nargs='*', default=[])
    ap.add_argument('--out', required=True)
    ap.add_argument('--stats', default='')
    args = ap.parse_args()

    entries = {e['id']: e for e in read_jsonl(args.entries)}
    rows: dict[int, dict] = {}
    dropped: dict[str, int] = {}
    sources = ([args.prev] if args.prev and os.path.exists(args.prev) else []) + [s for s in args.shards if os.path.exists(s)]
    for src in sources:
        for r in read_jsonl(src):
            e = entries.get(r.get('id'))
            if not e:
                dropped['not_selected'] = dropped.get('not_selected', 0) + 1
                continue
            if r.get('h') != e['h']:
                dropped['english_changed'] = dropped.get('english_changed', 0) + 1
                continue
            why = validate(e, r.get('fa'))
            if why:
                k = why.split(':')[0].split(' ')[0]
                dropped[k] = dropped.get(k, 0) + 1
                continue
            rows[r['id']] = {'id': r['id'], 'h': r['h'], 'fa': r['fa'], 'm': r.get('m', '?')}
    out = [rows[k] for k in sorted(rows)]
    write_jsonl(args.out, out)
    sha = hashlib.sha256(open(args.out, 'rb').read()).hexdigest()
    by_level = {}
    for lv in (5, 4, 3, 2, 1):
        ids = [i for i, e in entries.items() if e['jlpt'] == lv]
        by_level[f'N{lv}'] = f'{sum(1 for i in ids if i in rows)}/{len(ids)}'
    models = {}
    for r in out:
        models[r['m']] = models.get(r['m'], 0) + 1
    core_ids = [i for i, e in entries.items() if e.get('core', True)]
    stats = {'entries_selected': len(entries), 'translated': len(rows), 'pending': len(entries) - len(rows),
             'core_selected': len(core_ids), 'core_translated': sum(1 for i in core_ids if i in rows),
             'senses_translated': sum(len(r['fa']) for r in out), 'jlpt': by_level, 'models': models,
             'dropped': dropped, 'bytes': os.path.getsize(args.out), 'sha256': sha}
    if args.stats:
        with open(args.stats, 'w') as f:
            json.dump(stats, f, indent=1, ensure_ascii=False)
    print(json.dumps(stats, ensure_ascii=False))


if __name__ == '__main__':
    main()
