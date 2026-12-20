# Quality cascade — live test, 2026-12-20 (Tehran ~09:05–09:10, UTC 05:34–05:40)

Free Gemini tier only, the user's key, run through the Worker's own code (`backend/test/quality_cascade.ts`
→ `handleTranslate` → `Router` → `GeminiProvider`), one upstream call per case, no fallback.
Raw JSON: `backend/test/.live_out/` (not committed). Prompt p4 unless noted.

## Calls per model (cap: 4 per new model)

| Model | Call | Setting | Case | Result | Latency |
|---|---|---|---|---|---|
| gemini-4-hydrogen | (19 Dec probe) | thinking default | profanity | timeout | 90.0 s |
| gemini-4-hydrogen | 1 | thinkingLevel low | profanity | 503 high demand | 2.5 s |
| gemini-4-hydrogen | 2 | thinkingLevel low | profanity | timeout | 90.0 s |
| gemini-4-hydrogen | 3 | thinkingLevel minimal | profanity | 400 "Thinking level MINIMAL is not supported" | 0.9 s |
| gemini-4-hydrogen | 4 | thinkingBudget 512 | profanity | timeout | 90.0 s |
| gemini-3.8-flash | (19 Dec probe) | thinking default | profanity | 200 | 56.5 s |
| gemini-3.8-flash | 1 | thinkingLevel low | profanity | 503 high demand | 5.2 s |
| gemini-3.8-flash | 2 | thinkingLevel low | profanity | 200 | 68.0 s |
| gemini-3.8-flash | 3 | thinkingLevel minimal | profanity | 400 "Thinking level MINIMAL is not supported" | 1.0 s |
| gemini-3.8-flash | 4 | thinkingBudget 512 | profanity | 503 high demand | 4.1 s |
| gemma-4-31b-it | 1–2 | — | profanity, manga | 503 high demand (1.0 s, 23.8 s) | — |
| gemini-3.1-flash-lite | 1–3 | prompt p5 | profanity, manga, long | 200 ×3 | 2.3 s, 2.6 s, 5.8 s |

"low" is the lowest thinking level both new models accept. Neither got anywhere near the ~30 s budget:
Hydrogen never finished a single translation within 90 s (3 timeouts + one 503), and 3.8 Flash needed
56–68 s for one 2-line sentence and answered 503 on 2 of 4 tries. The long/manga/fa_ja_casual cases
were therefore not spent on them (each would cost one of only ~20 daily requests and would be even slower).

## Quality (profanity case)

- Source: ふざけんなよ、このクソ野郎！てめぇのせいで全部台無しじゃねえか。二度と俺の前に顔を見せんな、ボケが。
- **3.8 Flash (68 s):** دست از مسخره‌بازی بردار، مرتیکه‌ی عوضی! مگه به خاطر تو همه‌چی به فنا نرفت؟ دیگه هیچ‌وقت جلو چشم من آفتابی نشو، احمق.
  — very good: ふざけんな and てめぇのせいで right, じゃねえか as a rhetorical question; ボケが slightly softened to «احمق». 6 notes with romaji.
- **3.1 Flash-Lite, p4 (1.3 s, 19 Dec):** مزخرف نگو، عوضیِ آشغال! به خاطر تو همه چی خراب شد. … احمقِ نفهم. — ふざけんな too soft.
- **3.1 Flash-Lite, p5 (2.3 s):** مسخره‌بازی درنیار، مرتیکه‌ی آشغال! همه‌ش تقصیر توئه که همه‌چی به گند کشیده شد. دیگه هیچ‌وقت جلوی چشمم پیدات نشه، احمقِ نفهم.
  — now on par with 3.8 Flash: same strength, nothing censored, nothing added, blame kept.
- **3.5 Flash-Lite (p4, 19 Dec):** intensified («حروم‌زاده», «گوه نخور»), added a clause, dropped てめぇのせいで → fails fidelity.

## p5 prompt (3.1 Flash-Lite) — manga and long

- manga: 俺様 voice now audible in the line itself («خفه شو، به من دستور نده، می‌فهمی با کی طرفی؟»); っス, 拙者…でござる, ユキちゃん kept; 6 notes. ゴゴゴゴ → «غرغرغرغر» is a weak SFX choice (p4 had «گُرگُرگُرگُر»).
- long (1,500 chars, now 1 call because chunkChars = 4000): every line and blank line kept, voices consistent, no warnings. Flaws: ハルエ transliterated «خانوئه» (should be «هاروئه»); 舌打ち rendered «ناسزایی گفت» (should be «نچی کرد»).

## Decision — default order

1. gemini-3.1-flash-lite (≈500/day, 15 RPM, 1–6 s, best measured quality per second)
2. gemma-4-31b-it (≈14,400/day; 503 every time it was tried on 19–20 Dec, so its quality is still unmeasured)
3. gemini-3.5-flash-lite (≈500/day; weaker: changes insult strength)
4. gemma-4-26b-a4b-it (last resort)

gemini-4-hydrogen and gemini-3.8-flash stay in the catalog (est_limit 20, 5 RPM, thinkingLevel low,
45 s per-call timeout, translate only, never probed by /v1/health) and can be switched on from
Settings → پیشرفته in the app. Re-test them when Google's load drops: if 3.8 Flash comes in under ~30 s,
put it first.
