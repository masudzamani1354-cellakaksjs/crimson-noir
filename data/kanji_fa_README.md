# kanji_fa.json — Persian kanji meanings

`data/kanji_fa.json` maps each kanji to 1–4 short Persian meanings, most central first.
It covers **2,211 kanji** (every kanji with a JLPT level, N5–N1). `data/build_dict.py` reads it into the
`kanji.meanings_fa` column of `dict.sqlite`; the app shows these meanings first, with the English below,
and Persian text is searchable in the kanji search.

## How it was made

- Source: the English meanings of KANJIDIC2 (EDRDG, CC BY-SA 4.0). Readings were sent only as context
  to disambiguate a sense; they are not translated.
- Model: **gemini-3.1-flash-lite** (Gemini API), via `data/gen_kanji_fa.py`, about 60 kanji per request,
  **38 calls** in total. Output is JSON, validated (every kanji back, 1–4 non-empty Persian strings),
  and Arabic ي/ك are normalized to Persian ی/ک.
- KANJIDIC "radical (no. N)" senses are **stripped** before translation: they are metadata, not meanings.
- The prompt forbids adding senses not present in the English list.
- CI never calls Gemini: builds only read the committed JSON. Re-running the script only fills kanji
  missing from the file.

## Quality check

- Spot-checked 30 random kanji plus all N5 kanji against their English meanings.
- Hand fixes after the check: **申 処 幅 半 電**.

These meanings are AI translations, not an edited dictionary. Treat them as a learner's aid; the English
KANJIDIC meanings stay visible beside them.

License: derived from KANJIDIC2, so CC BY-SA 4.0 (same as the source).
