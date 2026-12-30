Harvest scripts for the encyclopedia (run from a scratch dir; the Wikipedia page cache stays there):
1. `python3 harvest.py japan|iran` — langlinks for the English titles in topics_*.py, full fa (Japan side) / ja (Iran side) articles, images.
2. `python3 harvest2.py japan|iran` — the article in the other language; `python3 ii2.py` — image info for those.
3. `python3 build_ency.py` → ency_items.json + cats.json (both sides; reader article ≥ 450 chars).
4. `python3 tools/ency/merge_v2.py ency_items.json cats.json` (repo root) — merges new items + bodies, bumps the pack version.
Text: fa/ja Wikipedia, CC BY-SA 4.0, excerpted as written, one revision id per source.
