# Parity: Persian-speaker side ⇄ Japanese-speaker side

The app has two separate sides (`lib/core/mode/app_side.dart`, registry `lib/core/mode/side_features.dart`):

- **Persian side** (`AppSide.fa`): a Persian speaker learns Japanese. UI in Persian (RTL).
- **Japanese side** (`AppSide.ja`): a Japanese speaker learns Persian. UI in plain Japanese (LTR), furigana only on
  hard kanji (not taught in elementary school), every reading checked against JmdictFurigana
  (`python3 tools/ui_ja/check_ruby.py --jf JmdictFurigana.json`).

Every feature that teaches Japanese on the Persian side should have a twin that teaches Persian on the Japanese side.
This file lists each pair and what is still missing. State: branch `merge/integrate`, 2026-12-29.

## Shared tools (both sides, screen follows the side)

| Feature | Persian side | Japanese side | State |
|---|---|---|---|
| Translator (`/translator`) | UI fa | UI ja (all labels, queue, details, copy/export) | done |
| Conversation (`/conversation`) | me = Persian, partner = Japanese | me = Japanese, partner = Persian; face-to-face: the partner's half shows my message in **Persian** (big text + Persian voice), hint in Persian | done |
| Tap-a-word card in conversation | Japanese words, Persian gloss | Persian words explained in Japanese | done |
| Dictionary (`/dictionary`) | JMdict + Persian glosses | same data, UI ja (part of speech, tags, notes in Japanese) | UI done; see gap D1 |
| Slang (`/slang`) | Japanese slang pack | Persian slang pack | done (pack = side) |
| Study hub (`/study`) | 6 tools | 6 tools, UI ja | done |
| Flashcards / vocabulary / favorites / history | fa | ja | done |
| Voice settings, voice picker, Persian voice | fa | ja (VOICEVOX style names shown in Japanese as VOICEVOX writes them) | done |
| Reports, packs, settings | fa | ja (error kinds, fixes, credits, licences) | done |
| AI helper «هوش مصنوعی» (`/ai`) / 「AIアシスタント」 (`/ja/ai`) | answers in Persian, Japanese examples with furigana | answers in plain Japanese with furigana, Persian examples on their own lines | done 2026-12-29: two separate screens + registrations, `POST /v1/assistant` (backend 1.6.0), in-scope only (off-topic → polite refusal), AI readings cross-checked against the app dictionary, «از هوش مصنوعی بپرس» / 「AIに聞く」 from dictionary entry, slang/کنایه/proverb detail, laws detail |

## Study tools: twin pairs

| Persian side (learn Japanese) | Japanese side (learn Persian) | State |
|---|---|---|
| Furigana generator (hiragana over kanji, offline, nothing guessed) | **Persian harakat generator**: checked Finglish + harakat (fatha/kasra/damma/tashdid) from `/v1/learn` feature `finglish`; a word whose reading is not certain gets no harakat | done (same tool id `furigana`, each side sees only its own; the other language's text gets a one-line note) |
| Split translation | Split translation (Persian ⇄ Japanese) | done |
| Deep meaning («دام برای فارسی‌زبان») | Deep meaning (traps for Japanese speakers) | done (server answers in the learner's language) |
| Tone lab (Japanese registers, keigo) | Tone lab (Persian registers: محاوره / کتابی / ادبی / لاتی …) | done |
| Sentence DNA (Japanese) | Sentence DNA (Persian: ezafe, clitic pronouns, colloquial → written) | done |
| SM-2 cards | SM-2 cards | done |
| Culture → «آشپزی ژاپنی» (`/learn/cooking`): 54 Japanese sweets + 54 dishes explained in Persian, every one with a checked Commons photo (author + licence shown), kana reading + Hepburn romaji (ん before b/m/p → m) | Culture → 「イラン料理」 (`/ja/learn/cooking`): 52 Iranian sweets + 54 dishes explained in plain Japanese, 88 with a checked photo (the other 18 show a plain tile — never a look-alike), furigana with one-kanji words read in context (`tools/cooking/furigana_ctx.py`, regression `tools/cooking/test_furigana_ctx.py`) | done 2026-12-29: same screen per side (no switch), sources on every recipe, servings scaler, step mode with timers, substitutes for what is hard to find in Iran / Japan, alcohol / pork / allergen labels, favourites, AI button (assistant a3 names cooking) |

## Persian-side features with NO Japanese-side twin yet (gaps)

| # | Persian side (teaches Japanese) | Missing Japanese-side twin (teaches Persian) | Notes |
|---|---|---|---|
| G1 | Hiragana / Katakana academy | Persian alphabet academy (letter forms, sounds, writing) | built on branch `wip/academy` (alphabet, tracing, look-alike letters, writing rules); **not merged** into `merge/integrate` |
| G2 | Kanji academy | (no kanji in Persian) twin = letter joining & spelling rules | `wip/academy` writing rules; not merged |
| G3 | Writing practice (stroke order) | Persian letter tracing | tracing pad + **writing test with shape score** (`/ja/learn/write-quiz`, 2026-12-28) |
| G4 | Japanese grammar N5–N1 | Persian grammar course for Japanese speakers | `wip/academy` has a conjugation table only; no graded course |
| G5 | Travel phrasebook (256 phrases, audio) | Persian travel phrasebook with Japanese explanations | **done 2026-12-28** (`/ja/learn/phrases`, 252 lines, 10 scenes) |
| G6 | Dialogues & stories (audio, many voices) | Persian dialogues (Edge/Piper voices; age rule applies) | **done 2026-12-28** (`/ja/learn/dialogues`, 23 scenes, voice by speaker gender) |
| G7 | «جمله‌ی خودم» (own-sentence drills) | Own-sentence drills for a Persian sentence | not started |
| G8 | Manga & story translator | Persian reading mode (stories/poems) | not started (queue item «ادبی») |
| G9 | Practice tests (JLPT-style) | Persian tests | built on `wip/academy`; not merged |

## Japanese side: remaining Persian text (known)

| # | Where | Why | Fix |
|---|---|---|---|
| D1 | Dictionary entry: AI summary / usage notes / warnings | **done 2026-12-28**: the app sends `explain_lang: "ja"` on the Japanese side; the server writes summary/pos/misc/usage notes/warnings in Japanese, Persian meanings stay Persian (`label_ja`); an answer cached on the other side shows only its meanings | live once the backend from merge/integrate is deployed; G-dict (Persian headwords) still open |
| D2 | Translator details: notes, uncertainty reasons, word analysis meanings | **done 2026-12-28**: `/v1/translate` and `/v1/analyze` take `explain_lang: "ja"` (alias `learner`); notes, `reason_fa`, `possible_meanings_fa`, `chosen`, analysis fields and the server's QA warnings are Japanese; separate server + device caches | fidelity check of notes now also reads Japanese notes (backend 1.4.1: 「X」と訳しました claims checked against the text) |
| D3 | Conversation: `notes_fa` / `warnings_fa` under a message | **done 2026-12-28**: `/v1/converse` with `explain_lang: "ja"`: notes and warnings Japanese, roles swapped in the prompt (user = Japanese speaker, partner = Persian speaker), separate cache key | — |
| D4 | Download-pack titles/descriptions (`titleFa`/`descFa`) | **done 2026-12-28**: every pack has `titleJa`/`descJa`; the packs screen and dialogs draw them with RubyLabel (`titleLabel`/`descLabel`, furigana above the kanji) | — |
| D5 | Model names/status from the server (`modelsLabelFa`, `usageFa`) | digits: **done 2026-12-28** (`faDigits` follows the side; ASCII on the Japanese side everywhere, `faDigitsAlways` for Persian numerals as content); model labels are product names | the server's `provider.label_fa` is not used on the Japanese side |

G-dict (**done 2026-12-28**): a Persian-headword dictionary for the Japanese side (`/ja/fa-dict`, Home + Academy):
48,951 Persian headwords, Japanese meanings from Wiktionary translation tables (wt) and the app's JMdict reversed (jm,
labelled machine translation), Iranian readings + vowelled spelling from Wiktionary only; search by Persian, Latin
reading or Japanese word on a background isolate. Data: `data/fa_dict/README.md`.
