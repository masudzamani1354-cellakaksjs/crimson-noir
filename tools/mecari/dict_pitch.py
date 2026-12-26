#!/usr/bin/env python3
"""Adds Google Mecari pitch accent for the kanji example words to the offline dictionary (dict.sqlite).

    python3 tools/mecari/dict_pitch.py path/to/dict.sqlite      (data/build_assets.sh runs it when pymecari is installed)

For every word listed under a kanji (table kanji_word) the headword is analyzed followed by the particle が
(a bare word is ambiguous: 橋 and 箸 both come out はꜜし alone, but 橋が / 箸が give はしꜜが / はꜜしが) with
mecari_readings_pitch.bin (models-20261223, pinned in precompute.py). A row is written ONLY when Mecari's reading
equals the word's first JMdict reading and the word is one accent phrase with a known accent; otherwise nothing
is stored and the app shows no pitch (never a guess).
    mecari_pitch(entry_id INTEGER PRIMARY KEY, headword TEXT, kana TEXT, nucleus INTEGER)
      nucleus: 0 = flat (heiban), n = the pitch falls after mora n
"""
from __future__ import annotations

import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import precompute  # noqa: E402  (model pins + download)


def hira(s: str) -> str:
    return "".join(chr(ord(c) - 0x60) if 0x30A1 <= ord(c) <= 0x30F6 else c for c in s)


def main(db_path: str) -> None:
    import pymecari

    db = sqlite3.connect(db_path)
    rows = db.execute(
        """SELECT e.id,
                  (SELECT text FROM form WHERE entry_id = e.id AND kind = 0 ORDER BY ord LIMIT 1),
                  (SELECT text FROM form WHERE entry_id = e.id AND kind = 1 ORDER BY ord LIMIT 1)
           FROM entry e WHERE e.id IN (SELECT DISTINCT entry_id FROM kanji_word)"""
    ).fetchall()
    rows = [(i, h, k) for i, h, k in rows if h and k]
    an = pymecari.Analyzer(model_path=str(precompute.model_path("readings_pitch")))
    results = an.analyze_batch([h + "が" for _, h, _ in rows])
    out = []
    for (eid, head, kana), r in zip(rows, results):
        parts = [p for t in r.tokens for p in t.pron_parts if not p.is_special and p.pron]
        # the particle must be its own last part, inside the word's phrase; then it is dropped
        if len(parts) < 2 or parts[-1].pron != "が" or parts[-1].phrase_start or r.tokens[-1].surface != "が":
            continue
        parts = parts[:-1]
        if not parts or "".join(p.pron for p in parts) != hira(kana):
            continue
        if any(p.phrase_start for p in parts[1:]) or any(not p.has_accent or p.accent_type is None for p in parts):
            continue
        nucleus, moras = 0, 0
        for p in parts:
            if p.accent_type > 0 and nucleus == 0:
                nucleus = moras + p.accent_type
            moras += len(p.moras)
        out.append((eid, head, kana, nucleus))
    db.execute("DROP TABLE IF EXISTS mecari_pitch")
    db.execute("CREATE TABLE mecari_pitch(entry_id INTEGER PRIMARY KEY, headword TEXT NOT NULL, kana TEXT NOT NULL, nucleus INTEGER NOT NULL)")
    db.executemany("INSERT INTO mecari_pitch VALUES(?,?,?,?)", out)
    db.commit()
    print(f"mecari  pitch for {len(out)} of {len(rows)} kanji example words (others: reading differs or not one phrase)")


if __name__ == "__main__":
    main(sys.argv[1])
