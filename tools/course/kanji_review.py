#!/usr/bin/env python3
"""Single-kanji reading review for the course sources (tools/course/content/*.py).

JmdictFurigana accepts any dictionary reading of a kanji standing alone (米 べい / こめ, 柄 がら / え, 日 ひ / にち …),
so the build's reading check cannot tell a right reading from a wrong one for a lone kanji. Every lone kanji with a
hand-written reading (a kanji{reading} with no kanji right before or after it, e.g. 米{こめ}、 or 好{す}き) must be in
data/course/single_kanji_reviewed.json (or a data/course/single_kanji_reviewed_<topic>.json beside it), a list of [kanji, reading, example] pairs a person checked in context.
A new pair stops the check until it is reviewed and added (or the furigana dropped).

    python3 tools/course/kanji_review.py            → ok / the unreviewed pairs with their context
    python3 tools/course/kanji_review.py --update   → print the JSON for the current pairs (to review by hand)
"""
import json, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / 'tools/course/content'
LIST = ROOT / 'data/course/single_kanji_reviewed.json'
K = '\u3400-\u9fff\uf900-\ufaff々'
LONE = re.compile(rf'(?<![{K}}}])([{K}])\{{([^}}]*)\}}(?![{K}])')
# Lone-kanji readings that are wrong in running text whatever JmdictFurigana says (never accepted).
NEVER = {('米', 'べい'), ('柄', 'がら'), ('日', 'にち'), ('月', 'げつ'), ('人', 'にん '), ('今日', 'こんにち'), ('言', 'ゆ'), ('角', 'かく')}


def pairs():
    out = {}
    for f in sorted(SRC.glob('*.py')) + sorted((SRC / 'conv').glob('*.ann.json')):
        t = f.read_text(encoding='utf-8')
        for m in LONE.finditer(t):
            k = (m.group(1), m.group(2))
            out.setdefault(k, f'{f.name}: …{t[max(0, m.start() - 12):m.end() + 6]}…'.replace('\n', ' '))
    return out


def check():
    done = set()
    for f in sorted(LIST.parent.glob(LIST.stem + '*.json')):  # the main list + per-branch lists (…_<topic>.json)
        done |= {(a, b) for a, b, *_ in json.loads(f.read_text(encoding='utf-8'))}
    bad = []
    for k, ctx in pairs().items():
        if k == ('月', 'げつ') and re.search(r'[かヶケ]\s*月\{げつ\}', ctx):  # 一か月 いっかげつ: the counter reading
            continue
        if k in NEVER:
            bad.append(f'never right standing alone: {k[0]}{{{k[1]}}}  {ctx}')
        elif k not in done:
            bad.append(f'not reviewed: {k[0]}{{{k[1]}}}  {ctx}')
    return bad


if __name__ == '__main__':
    if '--update' in sys.argv:
        print(json.dumps([[a, b, c] for (a, b), c in sorted(pairs().items())], ensure_ascii=False, indent=0))
        sys.exit(0)
    b = check()
    print('\n'.join(b) if b else f'single-kanji readings: {len(pairs())} pairs, all reviewed')
    sys.exit(1 if b else 0)
