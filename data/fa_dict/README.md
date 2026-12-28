# data/fa_dict — Persian-headword dictionary for the Japanese-speaker side

Look a Persian word up → its Japanese meanings (twin of the Persian side's JMdict dictionary). Built by
`tools/dict_fa/build_fa_headwords.py` into `app/assets/content/fa_dict.json.gz`; the app decodes and indexes it on a
background isolate (`app/lib/features/fa_dict/fa_dict.dart`).

| File | What | Source / licence |
|---|---|---|
| `wikt_fa.jsonl.gz` | 14,930 Persian lemmas of English Wiktionary: word, vowelled spelling, part of speech, English meanings, Iranian reading | kaikki.org Wiktextract dump 2026-10-30, CC BY-SA 4.0 (`tools/dict_fa/extract_wikt_fa.py`) |
| `wikt_en_fa_ja.jsonl.gz` | 10,941 English Wiktionary sense boxes that list both a Persian and a Japanese translation (with Wiktionary's kana) | same dump (English edition), streamed and filtered |

Meanings, each labelled in the app:
- **wt** — the Persian word and the Japanese word are in the same English sense box of Wiktionary (human-edited).
- **jm** — a JMdict word (EDRDG, CC BY-SA 4.0) whose Persian gloss in this app is this word. Those glosses are machine
  translations (`tools/dict_fa`, release asset in `data/dict_fa.lock.json`) and the app says so («機械翻訳»).

Readings: only Wiktionary's Iranian (formal) IPA, written in the app's Latin style. Wiktionary's headword
romanizations are often Classical Persian (kitāb for کتاب), so they are not used; a word without Iranian IPA shows no
reading. Rebuild (needs the dict_fa release asset and the JMdict entry list `dictfa_entries.jsonl.gz` from
`tools/dict_fa/select_entries.py`):

    python3 tools/dict_fa/build_fa_headwords.py --wikt-fa data/fa_dict/wikt_fa.jsonl.gz \
      --wikt-tr data/fa_dict/wikt_en_fa_ja.jsonl.gz --dict-fa dict_fa-r7.jsonl.gz --jm dictfa_entries.jsonl.gz \
      --out app/assets/content/fa_dict.json.gz

Counts (2026-12-28): 48,951 headwords, 44,199 with a Japanese meaning; 25,250 Wiktionary pairs, 80,007 JMdict pairs
(at most 8 JMdict words kept per headword); 10,188 headwords with an Iranian reading.
