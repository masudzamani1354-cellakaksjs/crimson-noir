# Academy parity checklist — «کشوهای جدا»

Two fully separate sides. No Academy screen serves both or has a direction switch; only Settings (and the first-run
picker) changes side. Registry in code: `app/lib/features/learn/learn_sides.dart` (`kLearnSideFeatures`, each with its
`twin`), registered with the app-wide side API (`core/mode/side_features.dart` → `learnSideFeatures()`), so the router
sends a route of the other side to `/`. Persian-side routes: `/learn/...` (Academy block `LearnHubSection`);
Japanese-side routes: `/ja/learn/...` (Academy block `LearnHubSectionJa`, only in the Japanese-side Academy).

Legend: ✅ done on wip/academy · 🟡 partial · ⬜ not yet · ↗ owned by another branch (link, don't duplicate)

| Persian-speaker side (UI fa, learns Japanese) | | Japanese-speaker side (UI ja + furigana, learns Persian) | |
|---|---|---|---|
| Kana + kanji: shapes, stroke order, writing practice (`/academy/...`, older Academy) | ✅ | Persian alphabet: 32 letters, 4 forms, sound, word + audio, writing animation (font outlines, body→dots, RTL — labelled “not an official order”), tracing pad, look-alike letters, same-sound letters (`/ja/learn/alphabet`) | ✅ |
| Kana/kanji reading rules (in kana screens) | ✅ | Writing rules: َ ِ ُ, long vowels ا و ی, word-initial آ/اِ/اُ/ای/او, sokun, tashdid, tanvin, hamza ء أ ؤ ئ, silent و (خوا), final ه, ezafe (ـِ / ی / ـهٔ / ه‌ی), ZWNJ, numerals, punctuation, Arabic spellings ة ى (`/ja/learn/writing`) | ✅ |
| Particles 助詞: 37 + contrasts + mistakes + drill (`/learn/particles`) | ✅ | Prepositions به/از/با/در/برای/تا/بی + position words, را (definite object, colloquial رو/ـو), که (relative + “that”); 11 lessons with quizzes (`/ja/learn/preps`) | ✅ |
| Verbs: Japanese conjugation engine, 3,509 verbs, tense lessons, drill (`/learn/verbs`) | ✅ | Persian conjugation engine, 234 verbs, 22 tenses literary + Tehrani colloquial, table with audio (`/ja/learn/verbs`) | ✅ (drill inside Persian tests) |
| Keigo: 5 kinds, 23 special verbs, office phrases, levels, mistakes, drill (`/learn/keigo`) | ✅ | Politeness & taarof: شما/تو, 10 formulas with when-to-use + situation drill (10 scenes, pick the natural answer, why) (`/ja/learn/taarof`) | ✅ |
| Culture Bridge: 9 topics Iran⇄Japan (taarof vs enryo, addressing, formal/friendly, greetings, home, table, saying no, new year, baths) + Japanese phrases (`/learn/culture`) | ✅ | Same 9 topics told for Japanese speakers + Persian phrases with Latin + audio (`/ja/learn/culture`) | ✅ |
| Encyclopedia: 29 entries Iran + Japan (food, sweets, drinks, remedies, smoke), facts/history/law/risks, beliefs tab with evidence labels (`/learn/ency`) | ✅ | Iran entries in Japanese (18), beliefs tab (`/ja/learn/ency`) | ✅ |
| JLPT-style practice: N5–N1 × 10 stages + timed mock per level, from app content, labelled not official (`/learn/exams`) | ✅ | Persian tests: 3 levels × 10 stages (conjugation, grammar, letters: name/forms/dots, spelling from writing rules, phrases, names) (`/ja/learn/exams`) | ✅ |
| Grammar points N5–N1 (848, existing `/grammar`) | ✅ | Persian grammar: 19 points in 初級/中級/上級 (word order, است, persons, plural, indefinite, negation, questions, possessive suffixes, progressive, past, perfect, future, subjunctive, comparison, compound verbs, conditional, passive, spoken vs written, causative), each with quiz (`/ja/learn/grammar`) | ✅ |
| Proverbs / idioms ことわざ・慣用句 (packs v6/v4 since 2026-12-29: compound furigana as one word, numeral+counter readings from JmdictFurigana) | ↗ wip/slang-2 (`/proverbs`, `/kinaye`; linked from culture topics via `RelatedSideLinks` once registered) | ضرب‌المثل و کنایه for Japanese speakers | ↗ wip/slang-2 (same links on the Japanese side) |
| Slang «اصطلاحات» | ↗ wip/slang | Persian slang for Japanese speakers | ↗ wip/slang |
| Dialogues / phrasebook (existing; 140 dialogue lines, 256 phrases) | ✅ | Persian phrasebook for a traveller in Iran: 10 scenes, 252 lines (Tehrani spoken Persian, Latin checked against the spelling, notes on taarof/customs, audio Edge/Piper) (`/ja/learn/phrases`); Persian dialogues: 23 scenes, 139 lines, female/male voice per speaker (`/ja/learn/dialogues`) | ✅ |
| Kana/kanji writing check (stroke practice) | ✅ | Letter writing test: hear/read a letter's name, write it, shape score 0–100 against the font's letter (no stroke order — Persian has none) (`/ja/learn/write-quiz`) | ✅ |
| JLPT listening section | ✅ | Listening questions in the Persian tests (a phrasebook/dialogue line is only heard; short lines at level 1, long at level 3) | ✅ |
| Zero-to-advanced course «آموزش صفر تا صد ژاپنی» (`/course`, tab in the middle): 4 levels N5–N2, 16 chapters, 82 lessons, 451 words, 253 sentences, age gate (u14 / 14–17 / 18+), diagnosis + remedial mini-courses, Japanese dialect track (8 dialects, 43 sourced items) | ✅ (N1 not yet) | 「ゼロから学ぶペルシア語」 (`/ja/course`): 5 levels A1–C1, 16 chapters, 79 lessons, 419 words, same age gate/diagnosis; Persian dialects and Iran's other languages (12 entries, 53 sourced items: Tehrani, Isfahani, Yazdi, Shirazi, Mashhadi, Khorasani proverbs …) | ✅ (C1 started, 3 lessons) |

Shared rules: plain words, short sentences, examples; sources per entry; Japanese readings only hand-written and
checked against JmdictFurigana (build stops otherwise); Persian Latin readings hand-written; «جدید / 新» badges from
server packs (KV `pack:academy-<name>`); all palettes light/dark, phone + desktop (tests + screenshots).
