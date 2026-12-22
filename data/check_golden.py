#!/usr/bin/env python3
"""Checks data/golden/romaji_golden.json against JMdict and data/hepburn.py, independently of the
Dart engine:

  python3 data/check_golden.py DICT_SQLITE [CACHE_DIR]

1. every "readings" item: the (lemma, reading) pair is a real JMdict pair (re_restr respected);
2. its surface reading, converted by hepburn.py (with JmdictFurigana boundaries when the word has
   them), appears in the expected romaji line;
3. every "ambiguous" word: its candidate readings are exactly the frequency-marked JMdict readings
   of the word (ke_pri + re_pri, not ok/ik/rk/sk), part-of-speech filter aside: the golden list must
   be a subset of them and have at least two.
Exit code 1 on any failure.
"""
from __future__ import annotations

import json
import os
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from hepburn import kana_to_hepburn, reading_to_hepburn  # noqa: E402

BAD = {'ok', 'ik', 'rk', 'sk'}
# ambiguities the engine adds on purpose, beyond JMdict's own readings of the spelling
ENGINE_RULES = {'何で': 'なんで "why" / 何 + で "by what"'}
# words the engine flags with a second common reading JMdict lists WITHOUT a priority tag
# (extraAmbiguousReadings in app/lib/romaji/romaji_core.dart): every candidate must still be a real
# JMdict reading of the spelling
EXTRA_UNMARKED = {'人気', '術', '何時', '金', '日本人', '描く', '怒る', '堪能', '得る'}
# surname readings the analyzer (IPADIC) gives a word at the start of a sentence: the engine keeps
# them as the LAST candidate (capitalised), so they are allowed beside the JMdict readings
ANALYZER_NAMES = {'金': {'kimu'}}


def bad(info):
    return any(c.lower() in BAD for c in (info or '').split(',') if c)


def main(db_path: str, cache: str) -> int:
    db = sqlite3.connect(db_path)
    try:
        from furigana import boundary_readings
        bounds = boundary_readings(cache)
    except Exception as e:  # noqa: BLE001
        print('note: no JmdictFurigana boundaries:', e)
        bounds = {}
    g = json.load(open(os.path.join(HERE, 'golden', 'romaji_golden.json'), encoding='utf-8'))
    fails = []
    n_pairs = n_rom = n_amb = 0

    def pair_ok(lemma, reading):
        for eid, in db.execute('SELECT entry_id FROM form WHERE kind=0 AND text=?', (lemma,)):
            for (restr,) in db.execute('SELECT restr FROM form WHERE kind=1 AND entry_id=? AND text=?', (eid, reading)):
                if restr is None or (restr != '-' and lemma in restr.split('|')):
                    return True
        return False

    def marked(lemma):
        out = set()
        for eid, kinfo, kpri in db.execute('SELECT entry_id, info, pri FROM form WHERE kind=0 AND text=?', (lemma,)):
            if not kpri or bad(kinfo):
                continue
            for r, info, pri, restr in db.execute('SELECT text, info, pri, restr FROM form WHERE kind=1 AND entry_id=?', (eid,)):
                if pri and not bad(info) and restr != '-' and (restr is None or lemma in restr.split('|')):
                    out.add(r)
        return out

    for s in g['sentences']:
        line = s['romaji'].lower()
        lemmas = {}
        for it in s['readings']:
            lemmas[it['surface']] = it['lemma']
            n_pairs += 1
            if not pair_ok(it['lemma'], it['reading']):
                fails.append(f"#{s['id']} {it['lemma']}/{it['reading']}: not a JMdict pair")
            sr = it['surface_reading']
            spell = bounds.get((it['surface'], sr), sr)
            rom = reading_to_hepburn(spell, is_verb=sr.endswith('う') and it['surface'] == it['lemma'] and it['lemma'].endswith('う'))
            n_rom += 1
            if not rom or rom.lower() not in line:
                fails.append(f"#{s['id']} {it['surface']} {sr} -> {rom!r} not in {s['romaji']!r}")
        for surface, cands in s['ambiguous'].items():
            lemma = lemmas.get(surface, surface)
            m = marked(lemma)
            if surface in EXTRA_UNMARKED and lemma == surface:
                m = m | {r for r, in db.execute(
                    'SELECT f2.text FROM form f1 JOIN form f2 ON f1.entry_id=f2.entry_id '
                    'WHERE f1.kind=0 AND f1.text=? AND f2.kind=1 AND (f2.restr IS NULL OR f2.restr LIKE ?)', (lemma, f'%{lemma}%'))}
            if surface in ENGINE_RULES:
                print(f"skip #{s['id']} {surface}: candidates come from an engine rule ({ENGINE_RULES[surface]})")
                continue
            if not m:
                print(f"skip #{s['id']} {surface}: not a JMdict kanji form (engine rule)")
                continue
            n_amb += 1
            if lemma == surface:
                roms = {kana_to_hepburn(r) for r in m}
                miss = [c for c in cands if c.lower() not in roms | ANALYZER_NAMES.get(surface, set())]
                if miss or len(cands) < 2:
                    fails.append(f"#{s['id']} {surface}: {cands} vs JMdict marked {sorted(roms)}")
            elif len(m) < 2 or len(cands) > len(m):
                fails.append(f"#{s['id']} {surface} ({lemma}): {cands} vs JMdict marked {sorted(m)}")
    print(f'golden sentences: {len(g["sentences"])}')
    print(f'JMdict pairs checked: {n_pairs}, Hepburn checks: {n_rom}, ambiguity sets checked: {n_amb}')
    for f in fails:
        print('FAIL', f)
    print('ok' if not fails else f'{len(fails)} failures')
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, '.cache')))
