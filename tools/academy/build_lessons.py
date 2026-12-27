#!/usr/bin/env python3
"""Builds the Academy lesson packs from tools/academy/src/*.py into app/assets/content/*.json:
renders every example (display text, kana, exact romaji, tokens; jatok.py) and checks every kanji reading against
JmdictFurigana. Usage: build_lessons.py <JmdictFurigana.json> [pack ...]   (CI: data/.cache)"""
import importlib, json, pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from jatok import render, ReadingCheck  # noqa
ROOT = pathlib.Path(__file__).resolve().parents[2]
OUTDIR = ROOT / 'app/assets/content'
DATE = '2026-12-27'


def ex(chk, pair, where):
    j, fa = pair[0], pair[1]
    r = render(j)
    chk.check(r, where)
    out = {k: r[k] for k in ('ja', 'kana', 'romaji', 'tok')}
    out['fa'] = fa
    return out


def particles(chk):
    m = importlib.import_module('src.particles')
    items = []
    for p in m.P:
        items.append({
            'id': p['id'], 'p': p['p'], 'r': p['r'], 'kind': p['kind'], 'level': p['level'], 'title': p['title'],
            'summary': p['summary'], 'tips': p.get('tips', []), 'updated': p.get('updated', DATE),
            'uses': [{'fa': u[0], 'ex': [ex(chk, e, p['id']) for e in u[1]]} for u in p['uses']],
        })
    return {'version': 1, 'updated': DATE, 'sources': m.SOURCES, 'items': items,
            'contrasts': [dict(c, ex=[ex(chk, e, c['title']) for e in c['ex']], updated=DATE) for c in m.CONTRASTS],
            'mistakes': [{'title': a, 'text': b} for a, b in m.MISTAKES]}


def verbs(chk):
    m = importlib.import_module('src.verbs')
    return {'version': 1, 'updated': DATE, 'sources': m.SOURCES,
            'items': [{'id': l['id'], 'title': l['title'], 'glyph': l['glyph'], 'text': l['text'], 'updated': l.get('updated', DATE),
                       'ex': [ex(chk, e, l['id']) for e in l['ex']]} for l in m.L]}


PACKS = {'particles': particles, 'verbs': verbs}

if __name__ == '__main__':
    chk = ReadingCheck(sys.argv[1])
    names = sys.argv[2:] or list(PACKS)
    for n in names:
        data = PACKS[n](chk)
        if chk.bad:
            raise SystemExit('unverified readings:\n' + '\n'.join(chk.bad))
        (OUTDIR / f'{n}.json').write_text(json.dumps(data, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
        print(n, 'ok', (OUTDIR / f'{n}.json').stat().st_size)
