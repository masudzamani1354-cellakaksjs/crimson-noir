#!/usr/bin/env python3
"""Adds the currently unreviewed lone-kanji pairs to data/course/single_kanji_reviewed.json after they were read in
context (run kanji_review.py first and read every line it prints). Pairs in kanji_review.NEVER are never added."""
import json, sys
import kanji_review as K
done = json.loads(K.LIST.read_text(encoding='utf-8'))
have = {(a, b) for a, b, *_ in done}
add = [[a, b, c + ' [reviewed in context 2026-12-29]'] for (a, b), c in K.pairs().items() if (a, b) not in have and (a, b) not in K.NEVER]
done += add
K.LIST.write_text(json.dumps(done, ensure_ascii=False, indent=0), encoding='utf-8')
print('added', len(add))
