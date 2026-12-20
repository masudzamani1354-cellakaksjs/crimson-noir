# kanji_fa.json: Persian kanji meanings

`data/kanji_fa.json` maps each kanji to its **complete** list of Persian meanings: one Persian equivalent
for every English KANJIDIC2 sense, in KANJIDIC's order (most common meaning first). There is no cap on
the number of meanings (行 has 8: going, journey, carry out, conduct, act, line, row, bank).

## Coverage

- **Every graded or frequency-ranked kanji**: school grades 1–6, jōyō (8), jinmeiyō (9, 10), plus the
  2,500 newspaper-frequency kanji. That includes all 2,211 JLPT kanji (N5–N1) and the frequent non-JLPT
  kanji shown in the academy.
- CJK compatibility variants (e.g. U+FA45 海, grade 10) have no English in KANJIDIC2; `build_dict.py`
  gives them the English and Persian of the unified kanji they normalise to (NFKC).
- 禾 and 舛 have only "radical (no. N)" senses in KANJIDIC2; their Persian was written by hand from
  their Japanese readings (いね rice plant; まい / そむく dance, oppose).
- The ~10,000 rare kanji (no grade, no frequency rank) are **not** translated on purpose: they keep their
  English meanings. `gen_kanji_fa.py --all` can translate them later (about 80 calls at `--batch 90`).
- The build (`data/build_assets.sh`) fails if any graded or frequency-ranked kanji lacks Persian.

`data/build_dict.py` reads the file into the `kanji.meanings_fa` column of `dict.sqlite` (joined with `؛ `).
The app's kanji detail view shows every Persian meaning as a numbered list, with the full English list
below; grids, cards and headers show the first 2–3 with "…". Persian text is searchable in kanji search.

## How it was made

- Source: the English meanings of KANJIDIC2 (EDRDG, CC BY-SA 4.0). Readings are sent only as context
  to disambiguate a sense ("bank" of a river, "line" as a row); they are not translated.
- KANJIDIC "radical (no. N)" / "X radical variant" senses are **skipped**: they are metadata, not meanings.
  ("radical (chem)" is a real meaning and is kept.)
- Model: **gemini-3.1-flash-lite** (Gemini API), via `data/gen_kanji_fa.py`, 60 kanji per request.
  The prompt asks for exactly one Persian item per English sense, same order, nothing added or dropped.
  The JSON result is validated (every kanji back, item count equal to the sense count, ±1 for lists of
  4+), Arabic ي/ك are normalised to Persian ی/ک, and failed kanji are retried in a later batch.
- The script is resumable (kanji already in the file are kept; `--redo` re-requests entries with fewer
  Persian than English senses) and stops on a daily-quota 429. CI never calls Gemini: builds only read
  the committed JSON.
- History: v1 (2026-12-19) covered the 2,211 JLPT kanji with 1–4 merged meanings (38 calls). v2
  (2026-12-20) re-did all of them with complete meanings and added the other graded/frequent kanji
  (see the commit message for the call count).

## Quality check

- v2: spot-checked 40 random kanji plus all multi-sense ones (行 生 上 下 手 気 …) against the English;
  see the commit message for the fixes.
- Hand-fixed entries, never overwritten by the script (`HAND_FIXED`): **申 処 幅 半 電**.

These meanings are AI translations, not an edited dictionary. Treat them as a learner's aid; the English
KANJIDIC meanings stay visible below them.

License: derived from KANJIDIC2, so CC BY-SA 4.0 (same as the source).
