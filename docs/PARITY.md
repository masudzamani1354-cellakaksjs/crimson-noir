# Parity: Persian-speaker side ⇄ Japanese-speaker side

The app has two separate sides (`lib/core/mode/app_side.dart`, registry `lib/core/mode/side_features.dart`):

- **Persian side** (`AppSide.fa`): a Persian speaker learns Japanese. UI in Persian (RTL).
- **Japanese side** (`AppSide.ja`): a Japanese speaker learns Persian. UI in plain Japanese (LTR), furigana only on
  hard kanji (not taught in elementary school), every reading checked against JmdictFurigana
  (`python3 tools/ui_ja/check_ruby.py --jf JmdictFurigana.json`).

Every feature that teaches Japanese on the Persian side should have a twin that teaches Persian on the Japanese side.
This file lists each pair and what is still missing. State: branch `merge/integrate`, 2026-12-28.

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

## Study tools: twin pairs

| Persian side (learn Japanese) | Japanese side (learn Persian) | State |
|---|---|---|
| Furigana generator (hiragana over kanji, offline, nothing guessed) | **Persian harakat generator**: checked Finglish + harakat (fatha/kasra/damma/tashdid) from `/v1/learn` feature `finglish`; a word whose reading is not certain gets no harakat | done (same tool id `furigana`, each side sees only its own; the other language's text gets a one-line note) |
| Split translation | Split translation (Persian ⇄ Japanese) | done |
| Deep meaning («دام برای فارسی‌زبان») | Deep meaning (traps for Japanese speakers) | done (server answers in the learner's language) |
| Tone lab (Japanese registers, keigo) | Tone lab (Persian registers: محاوره / کتابی / ادبی / لاتی …) | done |
| Sentence DNA (Japanese) | Sentence DNA (Persian: ezafe, clitic pronouns, colloquial → written) | done |
| SM-2 cards | SM-2 cards | done |

## Persian-side features with NO Japanese-side twin yet (gaps)

| # | Persian side (teaches Japanese) | Missing Japanese-side twin (teaches Persian) | Notes |
|---|---|---|---|
| G1 | Hiragana / Katakana academy | Persian alphabet academy (letter forms, sounds, writing) | built on branch `wip/academy` (alphabet, tracing, look-alike letters, writing rules); **not merged** into `merge/integrate` |
| G2 | Kanji academy | (no kanji in Persian) twin = letter joining & spelling rules | `wip/academy` writing rules; not merged |
| G3 | Writing practice (stroke order) | Persian letter tracing | `wip/academy` tracing pad; not merged |
| G4 | Japanese grammar N5–N1 | Persian grammar course for Japanese speakers | `wip/academy` has a conjugation table only; no graded course |
| G5 | Travel phrasebook (256 phrases, audio) | Persian travel phrasebook with Japanese explanations | not started |
| G6 | Dialogues & stories (audio, many voices) | Persian dialogues (Edge/Piper voices; age rule applies) | not started |
| G7 | «جمله‌ی خودم» (own-sentence drills) | Own-sentence drills for a Persian sentence | not started |
| G8 | Manga & story translator | Persian reading mode (stories/poems) | not started (queue item «ادبی») |
| G9 | Practice tests (JLPT-style) | Persian tests | built on `wip/academy`; not merged |

## Japanese side: remaining Persian text (known)

| # | Where | Why | Fix |
|---|---|---|---|
| D1 | Dictionary entry: AI summary / usage notes / example translations | the server's `explain_word` answers in Persian | needs a `learner: ja` answer from the server (Japanese explanation of the Japanese word is not useful; better: Persian headwords, see G-dict below) |
| D2 | Translator details: notes, uncertainty reasons, word analysis meanings | server fields `*_fa` (`reasonFa`, `notes_fa`, word `meaning`) are Persian | server should answer in the learner's language (as `/v1/learn` already does) |
| D3 | Conversation: `notes_fa` / `warnings_fa` under a message | server writes them in Persian | same as D2 |
| D4 | Download-pack titles/descriptions (`titleFa`/`descFa`) | pack metadata has only Persian | add `titleJa`/`descJa` to the pack list |
| D5 | Model names/status from the server (`modelsLabelFa`, `usageFa`) | server text | small: format on the device |

G-dict: a Persian-headword dictionary (Persian word → pronunciation, harakat, Japanese meaning) is the real twin of
the JMdict dictionary for the Japanese side; today the Japanese side looks Persian words up through the Persian glosses
of JMdict entries (reverse lookup), which works for common words but is not a Persian dictionary.
