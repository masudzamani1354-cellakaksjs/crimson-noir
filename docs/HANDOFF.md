# Crimson Noir — Handoff (for any new assistant/account)

خلاصه برای مسعود: این فایل همه‌چیزیه که یه دستیار یا حساب دیگه لازم داره تا کار کریمسون نوآر رو بدون پرسیدن ادامه بده. اولش بهش بگو: «این فایل رو کامل بخون و طبق قانون‌هاش ادامه بده.» توکن و رمز داخلش نیست؛ اون‌ها رو خودت بهش می‌دی.

Updated: 2026-12-31 (Tehran). Keep this file current: docs/HANDOFF.md in the repo.

## 1. What it is
Crimson Noir: Japanese ⇄ Persian translator + learning app.
- App: Flutter (Android main target; Windows + Linux desktop builds). Package app/.
- Backend: Cloudflare Worker (backend/) → Google Gemini for translation/AI, Edge neural TTS proxy, content packs in KV, in-app updater endpoints.
- Repo: github.com/masudzamani1354-cellakaksjs/crimson-noir (PUBLIC since 2026-12-28). Default branch main.
- Owner: Masud Zamani (Iran, Galaxy A17, Persian speaker). GitHub is blocked/unreliable for him → APKs must reach him as a direct file, and the app updates itself through the Worker.

## 2. How the user wants to work
- Talk in Persian, short, plain everyday words. Final results only, few messages, few questions — just do it.
- Never say "done" unless verified; say honestly what's untested.
- Screenshots to check UI; deliver APK as a FILE attachment (not a GitHub link).
- He often sends bugs as screenshots; fix them all, then do a full QA sweep yourself.

## 3. Hard rules (never break)
- NO censorship in translation or TTS, both languages. Only the age gate (under 14 / 14–17 / 18+) stays; explicit content only 18+; never sexual content involving minors; no minor/school persona with seductive voice styles.
- No fake features. No machine translation of content meanings (AI-on-demand only, labelled). Meanings only from recorded sources.
- Never guess Japanese readings/romaji (JmdictFurigana-confirmed or hand-reviewed).
- Fully separate sides: fa side (Persian speakers learning Japanese) and ja side (Japanese speakers learning Persian). UI in the side's language; only link = Settings «زبان من» / first-run picker. Full feature parity.
- App name "Crimson Noir"; never the owner's name in the app.
- «جدید / 新» badges on new content.
- Never touch Cloudflare KV keys `cfg:*` (hold Gemini key + access token). Never commit tokens. Never claim "unlimited" quota.
- Never commit: app/pubspec.yaml sqlite `hooks:` block, generated_plugins.cmake, pubspec.lock changes from `pub get`.
- Keep the release keystore (backup existed in work/keystore-backup of the old workspace; signing secrets are in GitHub Actions secrets).
- Tests never call real Gemini/TTS (mocks only).
- Android ≤6 impossible (minSdk 24). 32-bit → online voices only.
- Persian voice must be free + unlimited: Edge fa-IR (Dilara/Farid) default, Piper fa_IR offline fallback (labelled), Gemini TTS optional emotion layer (small free quota), cached 30 days in KV.

## 4. Build / CI / release
- Push to main → GitHub Actions `build-apk` (analyze + tests + APK) → Release `latest` with APKs, SHA256SUMS.txt, app-version.json (build number = workflow run number = versionCode). Also build-desktop (Windows/Linux x64), build-desktop-arm64, perf, backend-ci.
- Branches: `branch-check` workflow runs on wip/* pushes (backend, app-test, apk-arm64, tinyasr-linux). Work on wip/* branches, get green, then fast-forward main.
- Release notes for the updater: app/release_notes.json (fa + ja), edit before every main release.
- Local Flutter tests often OOM in small sandboxes → rely on CI.

## 5. Backend deploy
- `cd backend && npm ci && CLOUDFLARE_ACCOUNT_ID=9b95d00111cb1367d54a987fd6d82aac npx wrangler deploy` with a Cloudflare API token (the owner creates tokens; Cloudflare login is Google sign-in).
- Bump version in backend, run mocked tests (vitest), deploy, check `/v1/ping`.
- Content packs: tools/academy/upload_packs.sh (+ tools/slang scripts) → KV; always bump the pack version when content changes, then download back and compare sha256.
- In-app updater: `/v1/app/latest`, `/v1/app/apk/<abi>` (streams Release asset with Range), cached in KV `appupd:*`.

## 6. Current state (2026-12-31 00:45)
- main ad2ae76 = build 35 (v1.1.x), delivered via in-app updater. Build 34 (4e40ac6) was the last manual APK install.
- Backend 1.7.6 live (updater, ASR model proxy, Edge word timings).
- Content: Japanese course 118 lessons (N5–N1), Persian course 103 (A1–C2), every lesson has a conversation; encyclopedia 688 articles; cooking fa side 104+104, ja side 100 dishes + 82 sweets; laws fa 125, ja 89; slang/kinaye/proverbs ≈10,681 entries both sides; dialects (Azeri, Kurdish, Gilaki, Mazandarani, Okinawan, Kansai; Luri/Kermani/Isfahani no source yet).
- Features: academy metro map, 27 exercise types, games, daily quest, error notebook, dual SRS, habits, culture capsule; AI tab with chat history and allow-listed buttons; notifications; global mini-player + voice styles; natural Persian voice (sentence-level) + word karaoke; Sentence DNA; tone lab; pronunciation lab; Linux offline mic (TinyASR); in-app forced updater.

## 7. In flight when this was written (branches from ad2ae76; check their state on GitHub)
- wip/ai-tab-1231: AI tab streaming answers, AI memory (local, editable, on/off), animations, gapless AI voice; backend 1.7.7.
- wip/fa-voice-1231: user says Persian voice sounds Afghan/unclear → find what really plays, make a real Iranian (Tehrani) voice default everywhere, fix choppy playback; samples in work/fa-voice-samples; backend 1.7.8.
- wip/dna-1231: Sentence DNA reusable in translator, «جمله‌ی خودم», lessons, dictionary, etc.
- wip/content-1231: more lesson stages/teaching, encyclopedia → 1000+, laws more, Iranian sweets, missing photos.
- wip/polish-1231: app-wide motion system + no lag, notifications in every section, zero errors/warnings, leftover QA findings.
- Then: merge all into main, release notes, build, verify /v1/app/latest, full QA sweep (every screen both sides, dark/light, A17 + small phone; workflow qa-sweep.yml).

## 8. Open items / known gaps
- 17 Iranian dish photos missing (no exact-dish free photo found).
- Not tested on a real phone: voice naturalness, karaoke lag, updater install, Gemini answers.
- Queue after this: reverse-mode polish, literature «ادبی» + musical translation, onboarding tutorial, device latency, public-release checklist (secrets scan, licences: Mecari NOTICE, VOICEVOX, Edge unofficial, espeak-ng GPL-3 via sherpa-onnx).

## 9. Key docs in the repo
README, ARCHITECTURE.md, SPEC.md, THEMES_SPEC.md, app/APP_NOTES.md, docs/encyclopedia-schema.md, data/slang/README.md, tests/backend_qa_results.md.
