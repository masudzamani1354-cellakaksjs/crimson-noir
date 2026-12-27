# Academy parity checklist — «کشوهای جدا»

Two fully separate sides. No Academy screen serves both or has a direction switch; only Settings (and the first-run
picker) changes side. Registry in code: `app/lib/features/learn/learn_sides.dart` (`kLearnSideFeatures`, each with its
`twin`). Persian-side routes: `/learn/...`; Japanese-side routes: `/ja/learn/...`.

Legend: ✅ done on wip/academy · 🟡 partial · ⬜ not yet · ↗ owned by another branch (link, don't duplicate)

| Persian-speaker side (UI fa, learns Japanese) | | Japanese-speaker side (UI ja + furigana, learns Persian) | |
|---|---|---|---|
| Kana + kanji: shapes, stroke order, writing practice (`/academy/...`, older Academy) | ✅ | Persian alphabet: 32 letters, 4 forms, sound, word + audio, writing animation (font outlines, body→dots, RTL — labelled “not an official order”), tracing pad, look-alike letters, same-sound letters (`/ja/learn/alphabet`) | ✅ |
| Kana/kanji reading rules (in kana screens) | ✅ | Writing rules: َ ِ ُ, long vowels ا و ی, word-initial آ/اِ/اُ/ای/او, sokun, tashdid, tanvin, hamza ء أ ؤ ئ, silent و (خوا), final ه, ezafe (ـِ / ی / ـهٔ / ه‌ی), ZWNJ, numerals, punctuation, Arabic spellings ة ى (`/ja/learn/writing`) | ✅ |
| Particles 助詞: 37 + contrasts + mistakes + drill (`/learn/particles`) | ✅ | Prepositions به/از/با/در, را, که (`/ja/learn/preps`) | ⬜ |
| Verbs: Japanese conjugation engine, 3,509 verbs, tense lessons, drill (`/learn/verbs`) | ✅ | Persian conjugation engine, 234 verbs, 22 tenses literary + Tehrani colloquial, table with audio (`/ja/learn/verbs`) | ✅ (drill inside Persian tests) |
| Keigo: 5 kinds, 23 special verbs, office phrases, levels, mistakes, drill (`/learn/keigo`) | ✅ | Politeness & taarof: شما/تو, 10 formulas with when-to-use (`/ja/learn/taarof`) | ✅ (no separate drill yet) |
| Culture Bridge: 9 topics Iran⇄Japan (taarof vs enryo, addressing, formal/friendly, greetings, home, table, saying no, new year, baths) + Japanese phrases (`/learn/culture`) | ✅ | Same 9 topics told for Japanese speakers + Persian phrases with Latin + audio (`/ja/learn/culture`) | ✅ |
| Encyclopedia: 29 entries Iran + Japan (food, sweets, drinks, remedies, smoke), facts/history/law/risks, beliefs tab with evidence labels (`/learn/ency`) | ✅ | Iran entries in Japanese (18), beliefs tab (`/ja/learn/ency`) | ✅ |
| JLPT-style practice: N5–N1 × 10 stages + timed mock per level, from app content, labelled not official (`/learn/exams`) | ✅ | Persian tests: 3 levels × 10 stages (conjugation, phrases, names) (`/ja/learn/exams`) | ✅ (alphabet/writing questions ⬜) |
| Grammar points N5–N1 (848, existing `/grammar`) | ✅ | Persian grammar points by level + quizzes | ⬜ |
| Proverbs / idioms ことわざ・慣用句 | ↗ cn-slang-2 | ضرب‌المثل و کنایه for Japanese speakers | ↗ cn-slang-2 |
| Slang «اصطلاحات» | ↗ wip/slang | Persian slang for Japanese speakers | ↗ wip/slang |
| Dialogues / phrasebook (existing) | ✅ | Persian dialogues / phrasebook | ⬜ |

Shared rules: plain words, short sentences, examples; sources per entry; Japanese readings only hand-written and
checked against JmdictFurigana (build stops otherwise); Persian Latin readings hand-written; «جدید / 新» badges from
server packs (KV `pack:academy-<name>`); all palettes light/dark, phone + desktop (tests + screenshots).
