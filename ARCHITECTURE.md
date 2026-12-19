# Crimson Noir — Architecture (source of truth for all contributors)

Single-user Android app (Flutter) → Cloudflare Worker backend → Google Gemini API.
The user is in Iran and reaches the Worker through their own VPN (any type). No cert pinning; plain HTTPS; aggressive timeouts/retries; everything degrades gracefully offline.

## Repo layout
```
crimson-noir/
  ARCHITECTURE.md
  SPEC.md                    # product spec (Persian), the user's requirements
  backend/                   # Cloudflare Worker (TypeScript, wrangler)
  app/                       # Flutter app (package name: crimson_noir, applicationId com.crimsonnoir.app)
  data/                      # scripts that build offline data assets (run in CI)
  tests/                     # translation QA test set + results
  .github/workflows/
     build-apk.yml           # builds data assets + release APK, uploads artifact & GitHub Release
     backend-ci.yml          # typecheck + unit tests for the worker
```

## Backend (Cloudflare Worker) — API contract
Base URL configured in app Settings (e.g. https://crimson-noir-api.<sub>.workers.dev).
Auth: every request except GET /v1/ping must carry header `X-CN-Token: <access token>`.
The access token is generated at first setup (see /v1/setup) and stored hashed in KV.
Bindings: KV namespace `CN_KV` (config, cache, stats). Secrets are NOT used for the Gemini key; it is stored in KV
under `cfg:gemini_key` after the one-time setup call (Hark cannot paste it into Cloudflare directly).

Endpoints (JSON in/out, UTF-8):
- `GET /v1/ping` → `{ok:true, version, time}` (no auth; used to distinguish "server unreachable" from "AI broken").
- `POST /v1/setup` body `{setup_code, gemini_key}` → `{access_token}`. `setup_code` is a one-time code set as a wrangler var `SETUP_CODE` at deploy; works only while no key is stored (or with header X-CN-Token to rotate the key).
- `GET /v1/health` → per-provider live status:
  `{overall:"ok"|"degraded"|"down", checked_at, providers:[{id, model, status:"ok"|"error", latency_ms, error:{kind, http_status, message_fa, message_raw}|null, quota:{used_today, est_limit}}], last_errors:[...last 30 classified errors with time]}`
- `POST /v1/translate` body:
  `{text, direction:"auto"|"ja-fa"|"fa-ja", mode:"standard"|"manga", register?:"formal"|"casual" (fa-ja), want_literal:boolean}`
  → `{request_id, detected:"ja"|"fa", direction, source_text, chunks:[{index, source, translation_natural, translation_literal|null, notes_fa[]}], translation_natural (joined), translation_literal|null, japanese_text (for fa-ja the generated Japanese; for ja-fa = source), uncertainty:[{span, possible_meanings_fa[], chosen, reason_fa}], qa:{all_chunks_returned:boolean, length_ratio, warnings_fa[]}, provider:{id, model}, cached:boolean}`
  Long texts are split by paragraph / sentence into chunks ≤ ~1800 chars, translated in order with the previous chunk's
  source+translation as context, and reassembled. QA verifies every chunk returned non-empty and flags suspicious length ratios. Never silently drops text: a chunk that fails after retries is returned with `translation_natural:null` and a warning, never omitted.
- `POST /v1/analyze` body `{sentence, context?}` (on-demand deep analysis of ONE sentence) →
  `{words:[{surface, lemma, reading_kana, romaji, meaning_fa, grammar_role_fa, formation_fa, usage_fa, formality}], alternatives:[{style:"formal"|"casual"|"polite"|"very_casual"|"literary"|"romantic"|"internet"|"youth_slang"|"dramatic"|"natural", japanese, romaji, persian, difference_fa, frequency:"very_common"|"common"|"rare"}], most_natural_style, honorifics_fa[], uncertainty_fa[]}`
  NOTE: readings/romaji from the model are advisory; the APP computes authoritative romaji on-device (MeCab) and shows the model's only where they agree or flags disagreement.
- `POST /v1/dictionary/explain` body `{word, reading?}` → Persian meanings/examples for a JMdict entry (JMdict has English glosses; the model produces Persian from JMdict English + Japanese, and the prompt forbids inventing senses not in the provided JMdict data).

Provider adapter: `providers/` with an interface `translate(prompt, opts) → {text, usage}`; implementations: `gemini` (models configurable). Router order (configurable in KV `cfg:router`):
  1. `gemini-3.1-flash-lite` (primary; best Persian in our test), 2. `gemma-4-31b-it`, 3. `gemma-4-26b-a4b-it`, 4. `gemini-3.5-flash-lite`.
  On 429 (quota) → mark model exhausted until next midnight Pacific; on 503/overload/timeout → exponential backoff (2 tries) then next model; on 400 "User location is not supported" → classify `region_blocked`.
Safety: set Gemini safetySettings to BLOCK_NONE for all adjustable categories (faithful, uncensored translation of fiction); if a response is still blocked, classify `safety_block`, try the next model, and tell the user honestly.
Cache: KV key `tr:<sha256(direction|mode|text)>` TTL 30 days.
Stats: KV daily counters per model.
Error kinds (used by Reports screen, each with a Persian explanation and a fix hint):
  `offline` (app-side), `server_unreachable` (app-side: DNS/TLS/timeout/connection refused — likely VPN/filtering), `unauthorized` (bad X-CN-Token), `no_key`, `invalid_key` (Google 400/403 API_KEY_INVALID), `quota_exhausted` (429), `model_overloaded` (503), `region_blocked`, `safety_block`, `timeout`, `bad_output` (unparseable/empty), `upstream_unreachable` (Worker can't reach Google), `unknown`.
Privacy: never log user text; logs carry only kind, model, status, latency, lengths.

## App (Flutter)
- Theme: Obsidian #0B0B0F bg, Graphite #24242B surfaces, Crimson #E65B66 accent (translate button, active states, interactive), Champagne Gold #D6B87A only for special/tips, Pearl White #F4F1EA text. Dark only by default. Fonts: Vazirmatn (Persian), Noto Sans JP (Japanese), bundled.
- Rich but tasteful animations (user explicitly wants it lively, not dry): animated splash, hero transitions, staggered card entrances, shimmer while translating, animated crimson translate button, smooth expand/collapse sections, animated stroke-order playback, subtle particle/ink effects on Home. Use flutter_animate.
- RTL for Persian UI; Japanese and romaji widgets forced LTR.
- Screens: Home, Translator, Translation Details (sections A–F collapsible with separate copy buttons for original / translation / romaji), Manga & Fiction Mode, Dictionary, Vocabulary (saved words + personal collections), Hiragana Academy, Katakana Academy, Kanji Academy, Stroke Order Practice, History, Favorites, Reports (AI status), Settings (server URL, access token, one-time key setup, router order display, clear cache).
- Local storage: sqflite (history, favorites, collections, offline pending queue, cached analyses).
- Offline: input never lost; pending translations queue and auto-resume when connectivity returns; clear Persian message.
- Romaji (authoritative): on-device morphological analysis with MeCab (package `mecab_for_flutter` or equivalent) + IPADIC/UniDic dictionary bundled as asset; convert token readings (katakana) to Modified Hepburn in Dart with particle rules (は→wa, へ→e, を→o as particles by POS), long vowels (ou→ō, uu→ū... use macrons), sokuon, n' before vowels/y. If a token has no reading (unknown word), show it marked as uncertain — never guess.
- Dictionary: offline SQLite asset built in CI from JMdict_e + KANJIDIC2 (+ JLPT levels from a reputable open list) — search by kanji/kana/romaji/English-gloss; Persian meanings via /v1/dictionary/explain (cached locally) and clearly labeled as AI-translated from JMdict.
- Stroke order: KanjiVG SVGs (CC BY-SA 3.0, attribute in About) for kana and kanji; animate path drawing in order, numbered strokes, start dot, direction arrows; practice canvas with finger; compare user strokes to template (stroke count, order, direction, rough shape via resampled-point distance) and show weak points.

## CI
build-apk.yml: on push to main + workflow_dispatch: setup Java 17 + Flutter stable, run data/build_assets.sh (downloads JMdict_e.gz, kanjidic2.xml.gz, KanjiVG release, builds app/assets/db/dict.sqlite and kanjivg assets), `flutter build apk --release --split-per-abi` (+ universal), upload artifacts and create/update a GitHub Release `latest` with the APKs.
