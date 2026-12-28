# Crimson Noir backend (Cloudflare Worker)

TypeScript Worker implementing the API in `../ARCHITECTURE.md`: auth (`X-CN-Token`, SHA-256 in KV), one-time `/v1/setup`,
`/v1/ping`, `/v1/health`, `/v1/translate`, `/v1/analyze`, `/v1/dictionary/explain`, Gemini adapter + model router,
classified errors with Persian messages, KV cache, daily stats. Deploy: see `DEPLOY.md`.

```
src/index.ts          routes, auth gate, rate limit
src/auth.ts           token check, /v1/setup (key validated with a free models.list call)
src/providers/gemini.ts  REST v1beta generateContent, x-goog-api-key header, BLOCK_NONE, JSON schema, capability fallback
src/router.ts         model order, retries/backoff, per-day 429 exhaustion (KV), cooldowns, call budget
src/prompts.ts        all prompts + response schemas (JA→FA, FA→JA, manga, analyze, dictionary)
src/translate.ts      chunking, context + glossary carry-over, QA, reassembly, cache
src/chunker.ts        paragraph/sentence chunker, line-structure realignment
src/errors.ts         error kinds, Persian message + fix hint, Google error classification
src/persian.ts        conservative ی/ک + ZWNJ repair on Persian output
src/health.ts         live per-model probe, 60 s cache, skips exhausted models
src/stats.ts          coalesced daily counters + last 30 errors (one KV key)
test/*.test.ts        vitest, mocked fetch (npm test)
test/live_qa.ts       live QA against Gemini through the same code (see header for flags)
```

```bash
npm ci && npx tsc --noEmit && npm test
```

## Contract notes for the app (additive to ARCHITECTURE.md)

- Every error body: `{error:{kind, http_status, message_fa, fix_fa, message_raw, detail}, request_id}`.
  Extra kind `bad_request` (HTTP 400) for input validation; it is not an AI failure.
- `/v1/translate` adds: `register`, `chunks[].notes` (structured `{type, span, note_fa}`; `notes_fa` is the flat string form),
  `chunks[].model`, `chunks[].error` (for a failed chunk), `qa.chunks_total`, `qa.chunks_ok`, `providers_used`,
  `router_events` (failed attempts this request: `{model, kind, http_status, detail}`), `elapsed_ms`.
  A failed chunk keeps its `source`, has `translation_natural:null`, and the joined text shows `⟦بخش N ترجمه نشد⟧` in its place.
  If no chunk succeeds the endpoint answers with an error body (plus `chunks`).
- For `fa-ja`, `translation_literal` (when `want_literal`) is a literal **Persian back-translation** of the generated Japanese.
- Cache key includes prompt version, direction, mode, register and want_literal (not only direction|mode|text).
- `/v1/analyze` adds `japanese_sentence`, `provider`, `router_events`, `readings_are_advisory:true`. Max 400 chars.
- `POST /v1/readings` (src/readings.ts): which reading an ambiguous word has in its sentence.
  Body `{items:[{sentence, context?, queries:[{id, surface, candidates:[{reading (kana), romaji?, glosses?:[English JMdict glosses]}]}]}], want_gloss_fa?}`,
  at most 20 sentences, 12 queries per sentence, 2–6 candidates; `surface` must occur in `sentence`.
  Answer `{results:[{id, reading|null, confidence: high|medium|low, reason_fa, gloss_fa:{reading: Persian}}], rejected:[ids], ai:true, provider}`.
  A reading that is not one of the sent candidates is rejected (`reading:null`, id in `rejected`), never passed on.
  `gloss_fa` only for candidates that sent glosses, rendered only from those glosses (`want_gloss_fa:true`).
- `/v1/translate` accepts `reading_queries:[{id, sentence (exact substring of text), surface, candidates}]` (≤ 40) and
  `want_gloss_fa`; they are answered inside the same model call and returned as `readings` (same shape as
  `/v1/readings` results; `[]` when none were sent). Cached translations keep their answers.
- `/v1/dictionary/explain` REQUIRES the JMdict entry the app already has offline:
  `{word, reading?, entry:{senses:[{glosses:[..], pos:[..], misc?:[..], field?:[..], dial?:[..], info?:[..]}], examples?:[{ja, en?}]}}`.
  Without it the Worker answers 400 (it has no dictionary and won't let the model invent senses).
  Response: `{word, reading, source:"JMdict", ai_translated:true, label_fa, summary_fa, senses:[{sense_index, pos_fa, meanings_fa[], misc_fa[], usage_note_fa, gloss_en[], pos[]}], examples[], warnings_fa[], provider}`.
  Senses not in the input and examples not in the input are removed server-side.
- `GET /v1/router` (token required) → `{order, default_order, custom, catalog:[{id,label_fa,est_limit,rpm,scarce,endpoints,timeout_ms}], exhausted_until}`.
  `PUT /v1/router {order:["model-id",…]}` stores KV `cfg:router` (catalog ids only, at least one non-scarce model); `{order:null}` resets.
- Quality cascade (see `tests/quality_cascade_results.md`): per-model RPM is tracked (scarce models in KV `state:usage`,
  others in isolate memory to respect the 1,000 KV writes/day); a model at its RPM limit is waited for when a slot frees
  within 15 s, else skipped; a per-minute 429 with retryDelay ≤ 15 s is waited out; a per-day 429 marks the model exhausted
  until midnight America/Los_Angeles; a scarce model (≈20/day) is skipped once its tracked usage reaches est_limit,
  serves `translate` only, and is never probed live by `/v1/health`.
- `/v1/translate` adds `provider.label_fa`; every chunk carries `model`; `providers_used` maps model → chunks.
- `/v1/health` adds `providers[].label_fa`, `scarce`, `quota.translations_today`.
- `/v1/health` adds `providers[].probed`, `providers[].error.fix_fa`, `stats_today`, `cached`; `?force=1` bypasses the 60 s cache.
- `POST /v1/assistant` (1.6.0, src/assistant.ts): the in-scope AI helper «هوش مصنوعی» / 「AI」. Body
  `{message (≤1500), side: "fa"|"ja", history?:[{role:"user"|"ai", text}] (last 10), summary?, summary_update?:{previous, turns}, context?:{kind: dictionary|slang|kinaye|proverb|law|other, title, text}}`.
  Answer `{reply, off_topic, refused?:"slur", words:[{text, reading?}], readings_source:"ai", summary?, label, label_fa, label_ja, ai:true, cached, provider}`.
  Scope = Japanese/Persian language, translation, grammar, readings, kanji, slang/کنایه/proverbs, culture, the app's laws content,
  study help/quizzes, how to use the app; anything else → `off_topic:true` + a fixed polite refusal in the side's language.
  Japanese in `reply` carries furigana `漢字《かな》` (AI readings, the app cross-checks them against its dictionary).
  Uncensored within scope, except ethnic/religious slurs (fixed refusal) and step-by-step drug/tobacco use or doses.
  KV cache `asst:a1:<sha256>` 7 days (KV write budget respected). Every model out of today's quota → 429 `quota_exhausted`
  with `reset_at`, `message_fa` «سهمیه‌ی امروز هوش مصنوعی تمام شد.» and `message_ja` 「今日のAI利用上限に達しました。」.
