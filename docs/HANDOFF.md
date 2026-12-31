# START HERE (for a new Hark account)
Project: Crimson Noir, Japanese<->Persian translator & learning app (Flutter Android/Windows/Linux + Cloudflare Worker -> Gemini).
Repo: github.com/masudzamani1354-cellakaksjs/crimson-noir (public). Connect GitHub (Hark app installed on that account) and Cloudflare (create an API token; account id 9b95d00111cb1367d54a987fd6d82aac).
State 2026-12-31 11:30 Tehran: main 127c8fe = build 39 (Farid-only Persian voice; build-apk run 39, Release latest + /v1/app/latest). Build 38 = 3b85d86. Backend 1.7.7 live.
User: Masud, writes Persian; answer in Persian, short, plain, results only, never say done unless verified.
Read this whole file, then sections 10-11 are the full to-do list.

# Crimson Noir - Handoff (for any new assistant or account)

خلاصه برای مسعود: این فایل همه‌چیزیه که یه دستیار یا حساب دیگه لازم داره تا کار کریمسون نوآر رو بدون پرسیدن ادامه بده. بخش ۱۰ فهرست کامل همه‌ی درخواست‌هاییه که تو چت گفتی، با وضعیت هرکدوم (انجام شده، نصفه، انجام نشده، در حال انجام، کنار گذاشته شده). بخش ۱۱ چیزهاییه که قول داده شد ولی هنوز انجام نشده. به دستیار جدید بگو: «این فایل رو کامل بخون و طبق قانون‌هاش ادامه بده.» توکن و رمز داخلش نیست؛ اون‌ها رو خودت بهش می‌دی.

Updated: 2026-12-31 05:30 (Tehran, UTC+03:30). Keep this file current: docs/HANDOFF.md in the repo.

## 0. NEWEST USER REQUEST (2026-12-31 11:31) — DO THIS FIRST

### ORDER OF WORK for §0 (Hark 13:41 — small, safe releases; each = branch → CI green → screenshots → ff main → in-app update → update this file)
1. Build 40: remove ALL Persian voice + shrink APK (move big models to one-time downloads) + ja voice-type picker inside voice settings. (Fixes what the user hates now.)
2. Build 41: vowel marks + romaji reading lesson (ja side) + Persian writing mode (all letter forms).
3. Build 42: AI tab iMessage-style animation + built-in calendar + seasonal themes (keep Crimson Noir look).
4. Build 43+: content waves — grammar + literary devices, more lessons A–Z, more slang/kenaye/proverbs, names section, festivals section (with notifications).
5. Then ideas 1–13 and 16–23 in small groups, then full parity gap audit (report list to user).
6. Last: tell user everything is done, ready for Support section, and ask about a Nowruz 1406 launch. Then tutorial videos (already approved).
ALSO in the plan (user 13:41): EVERY older request not yet done — all open items in §8 (gaps) and §11 (to-do), e.g. musical translation (item 31), slang 900/section, 26 Iranian dish photos, dialects (if sources exist), Mecari models update, real-phone checks, tutorial videos. Fold them into steps 1–5 by topic; nothing from §8/§11 may be dropped.
Never ship a half feature; say what is untested on a real phone.
User: «این صداهای فارسی رو کلا پاک کن، خیلی مزخرفن و خرابن، آدم ژاپنی اشتباه می‌فهمه. بجاش برای رومانجی در صورت لازم َ ِ ُ بذار».
- Remove ALL Persian text-to-speech from the app (Edge Farid, Piper, Gemini Persian voices, Persian karaoke/read-aloud buttons, Persian voice downloads/settings, AI-tab Persian reading). Japanese voices stay. Keep nothing that plays Persian audio.
- Instead, on the ja side (Japanese learners of Persian), wherever Persian is shown for learning (and next to its romanization), add short-vowel marks (fatha َ kasra ِ damma ُ) where needed so the reading is unambiguous. Only from a recorded source (dictionary with vocalization / hand-reviewed); never guess — if unsure, leave unmarked. Toggle in settings is fine.
- ALSO (user 13:02): teach the Japanese learner how to read these marks, explained in romaji (and Japanese): a short lesson + a small help tip («?» next to marked words) on the ja side, e.g. َ = a (ba / بَ), ِ = e (be / بِ), ُ = o (bo / بُ), plus ا/آ = ā, و = u/ū, ی = i/ī. Show on first use; reachable anytime. Use standard Persian romanization; no guessing.
- Update tests, release notes (fa+ja), ship as build 40, then update this file.
- GRAMMAR + LITERARY DEVICES (user 13:06), both sides, full parity:
  - fa side (Iranians learning Japanese): complete Japanese grammar course as needed (particles, verb forms, keigo, conditionals, counters, etc.).
  - ja side (Japanese learning Persian): complete Persian grammar (ezafe, verb tenses, pronoun suffixes, را, word order) + Persian literary devices (آرایه‌های ادبی: تشخیص/جان‌بخشی، تشبیه، استعاره، کنایه، مراعات‌نظیر، جناس، تضاد، اغراق...) with examples from real sourced poetry/prose.
  - Also teach Japanese literary/rhetorical devices (擬人法, 比喩, 掛詞, 枕詞, 体言止め, 倒置法, オノマトペ) to Iranians.
  - User 13:06: MANY lessons, accurate, easy to understand (aim: every grammar point covered, not a sampler).
  - Explanations short and plain; each topic: rule → 3 sourced examples → small quiz. No machine translation, sources recorded.
  - Proposed by Hark, ASK USER before building: (1) daily 5-minute grammar card + spaced-repetition review of mistakes; (2) "find the device" game on real poems/haiku; (3) side-by-side Hafez/Sa'di vs. Bashō comparison lesson; (4) grammar checker in translator that names the rule behind a correction; (5) level test that places the learner.
- APK SIZE (user 13:07: "why is every update ~180 MB?"): updater downloads the full APK each time. Measure what is inside (unzip -l / apkanalyzer), then shrink: delete Persian voice models with the Persian-TTS removal, move big offline models/packs (Japanese voices, dictionaries) to optional in-app download on first use, keep code-only updates small. Report the new size to the user.
- JA VOICE TYPE PICKER (user 13:11): in the Japanese voice settings he asked for, everything is there except changing the voice type (character/style). Today it is only a separate tile «انتخاب صدا (برای همه‌ی صفحه‌ها)» in /voice and long-press on the play button (showVoiceSheet) — he did not find it. Put the character + style picker (with preview) directly inside every Japanese voice settings panel/sheet, both sides. Verify with screenshots.
- MORE LESSONS (user 13:11): "lessons are too few, add many more" — grow both courses substantially (today ja 118 / fa 103 lessons) on top of the new grammar/literary lessons; same quality rules (sourced, accurate, plain, quiz each). User 13:12 clarified: in EVERY section, from start to end (alphabet → advanced), enough lessons to cover it fully — "as much as needed", not padding.
- PERSIAN WRITING MODE (user 13:16): Japanese kana/kanji have stroke practice (stroke_practice_screen.dart, from character_detail_screen), but Persian letters on the ja side have NO writing mode. Add full parity: trace each Persian letter in all its forms (isolated/initial/medial/final), right-to-left stroke order + dots, then short words; feedback like the kana practice. User 13:17: COMPLETE — every form of every letter, incl. all forms of ا/آ (آ with madda, alef forms, أ/إ in loanwords), all ه forms (ـهـ, final ه vs. ة, ۀ), ع/غ four forms, و, ی (ی/ي/ئ/ى), ک/گ, لا ligature, tanvin ً, tashdid ّ, hamze ء. Stroke data from a recorded source, no guessing.
- FULL PARITY GAP AUDIT (user 13:17: "check both sides yourself and add everything missing, precisely"): walk EVERY screen/feature of the fa side and the ja side (screenshots), list each thing one side has and the other lacks (like Persian writing mode, voice picker placement), fix all, then report the list to the user. Also consider these Hark ideas (user did not reject them): shadowing practice for Japanese, short graded stories with tap-to-translate, offline travel/emergency phrases, daily streak with Nowruz/Obon events.
- HARK IDEAS LIST 12-31 13:20 — USER APPROVED 13:21 ALL EXCEPT "friend challenge" and "offline indicator" (rejected, do not build). User 13:21: build them WITH ANIMATION (smooth, light, no lag; reuse assistant_motion.dart style). User 13:21: also WITH NOTIFICATIONS (daily streak, word of the day, review due, events like Nowruz/Obon; reuse core/notify/section_notify.dart; user can turn each off; «جدید / 新» badges). User 13:22: UNCENSORED (same no-censorship rule as translation; age gate + 18+ rules stay), PRECISE and COMPLETE — no half features. Build these: camera translate (menus/signs, furigana + Persian vowel marks); tap-a-word pop-up dictionary everywhere; mistake notebook + spaced repetition; Japanese shadowing with recording compare; graded stories + manga-style dialogues; travel & emergency phrases offline; real-life role-play with AI (shop, station, doctor, Iranian bazaar); kanji ⇄ Persian mnemonic stories; JLPT / Persian level test + progress map; daily streak + Nowruz/Obon/Yalda/Hanami events; widget "word of the day"; poetry corner Hafez/Sa'di ⇄ haiku/tanka with devices highlighted; culture/etiquette cards (taarof vs. keigo).
- HARK IDEAS 16–23 (user APPROVED ALL 13:35; same rules: animation, notifications where it fits, uncensored, precise, complete, both sides): name writer (Persian name → katakana, Japanese name → Persian + meaning, sourced readings only); kanji radical tree with animation; keigo situation simulator (boss/friend/shop → which politeness form); step-by-step cooking mode with timers + screen kept on; offline word games (crossword, word search, guess the word); animated weekly progress report; seasonal themes (sakura spring, Yalda pomegranate/watermelon, Nowruz sabze) — switched AUTOMATICALLY by a built-in accurate calendar (user 13:36): Solar Hijri (Jalali, exact astronomical Nowruz moment), Gregorian and Japanese calendars (with Japanese era, national holidays, equinox days), lunar Hijri for religious dates; offline, computed by a tested algorithm/library, not hard-coded per year; user can also pick a theme manually; draw-to-search kanji (handwriting recognition, on-device).
- NAMES SECTION «اسم‌ها / 名前» (user 13:36): new section, both sides. As many names as exist in both languages — Persian and Japanese, female, male and unisex, religious and non-religious, old and modern — each with meaning, origin, reading (kana/kanji variants for Japanese, vowel-marked Persian + romaji), uncensored. Search, filters (gender, language, religious/non-religious, first letter), favourites; links to the name writer (idea 16). Meanings/readings only from recorded sources (name dictionaries), never guessed.
- FESTIVALS SECTION «جشن‌ها / 祭り・行事» (user 13:37): new section with ALL festivals and celebrations of Iran and Japan (national, religious, regional, ancient — e.g. Nowruz, Chaharshanbe Suri, Sizdah Bedar, Yalda, Mehregan, Sadeh, Tirgan (water festival), Abrizgan (جشن آب‌پاشان), Esfandegan, all monthly Zoroastrian jashns; Shogatsu, Setsubun, Hinamatsuri, Hanami, Tanabata, Obon, Shichi-Go-San, local matsuri) + seasons/holidays and school events too (user 13:38): Japanese summer vacation 夏休み, Golden Week, Silver Week, school culture festival 文化祭, sports day 運動会, Culture Day; Iranian school holidays, Nowruz holidays; occasion days too (user 13:38): Girls' Day — Persian/ancient version and Islamic version (birth of Fatima Masumeh), Boys' Day — Persian version (Cambyses' birthday, as user said) and Islamic version (birth of Imam Javad), Japan's Hinamatsuri (girls) and Kodomo no Hi (boys/children); show both versions side by side, dates from sources; if a date/origin is disputed, say so plainly. User 13:39: include ALL Iranian occasions — every ancient Persian/Zoroastrian jashn AND every Islamic occasion (Eids, births, Ghadir, Mab'ath, Nimeh Shaban, Muharram/Tasua/Ashura, Ramadan, Arbaeen, etc.) — not a selection; Japanese side likewise complete (all national holidays + major matsuri + school/seasonal events), each with date (from the built-in calendar), full explanation, history, "how to celebrate it" step by step (user 13:39: what people do, what to prepare, what to say/wear), customs, food, words/phrases to learn, photos with tiny source. NOTIFICATIONS: the week before, the day before and on the day (user chooses which), as phone notification and/or in-app banner; per-festival on/off. Facts from recorded sources, uncensored.
- PINTEREST (user 13:23–13:24): use Pinterest as a VISUAL REFERENCE for photos and for the app's animations/look (motion ideas, illustration style, food photo style). NOT a share-to-Pinterest feature (user rejected that). Pins are other people's work: use them for inspiration only; any image shipped in the app must have a clear free license or be made by us. Browse via browser task (no official free API for search); record chosen references + licenses. User 13:27 DECISION (overrides free-license-only): any image may be used, ALWAYS with a very, very small caption «منبع: … / 出典：…» (original author + link). Hark warned that credit is not permission; user accepted the risk. Prefer the original creator over reposts, and add a "report / remove" path so any image is removed at once if its owner asks.
- MORE SLANG / KENAYE / PROVERBS (user 13:28, repeated): grow «اصطلاحات», «کنایه‌ها», «ضرب‌المثل‌ها» much further on both sides (slang target 900/section/side still open; fa slang 671). Same rules: meanings only from recorded sources, no machine translation.
- AI TAB ANIMATION (user 13:28): iMessage-style send animation — the sent bubble rises/flies up from the input box into the chat with a soft spring, reply bubble pops in, typing dots, smooth scroll; plus other light motion. No lag (60 fps on Galaxy A17), respect "reduce motion".
- GLOBAL RULE for everything in §0 (user 13:40): keep the app's existing Crimson Noir theme/look (THEMES_SPEC.md, CN colors, fonts, motion style). New sections and seasonal themes must feel like the same app; seasonal touches are accents on top of the theme, not a different design.
- COOKING (user 13:44, checked by Hark 13:45): ja side (Iranian food for Japanese) 200 recipes (100 dishes/100 sweets): 35 have <4 steps, 77 have no tips, 68 have no photo. fa side (Japanese food for Iranians) 208 (104/104): 22 have <4 steps. Fix ALL: complete, pleasant step-by-step recipes (exact amounts, times, heat, what it should look/smell like), every recipe gets «فوت کوزه‌گری / 秘訣» (real chef secrets from sources), photo with tiny source, then ADD MORE dishes and sweets both sides (regional Iranian, home-style Japanese, street food, drinks). Sourced, no machine translation. SERVINGS TOOL (user 13:45): user types/picks number of people (e.g. 12) → all amounts rescale, and the app also says what pot/pan/tray size to use, how many batches, and how cooking time changes (rice, stews, sweets don't scale linearly — use per-recipe scaling notes, not just multiplication). INGREDIENT RATIOS (user 13:45): show each recipe's key ratios too (e.g. rice:water, flour:sugar:butter, meat:onion, dashi:soy:mirin) so cooks understand the balance. Keep Crimson Noir theme; precise; complete. UNCENSORED (user 13:45): keep and add recipes with pork, alcohol (sake, mirin, wine), blood, offal etc. as they really are; only label them (existing pork/alcohol/halal_note fields), never remove or alter. CATEGORIES (user 13:46): FIVE separate tabs both sides — غذا/料理, شیرینی/お菓子, دسر/デザート, نوشیدنی/飲み物, سس/ソース・タレ (user 13:47: MANY sauces — Iranian (rob-e anar, kashk, saffron, torshi-style dressings…), Japanese (teriyaki, ponzu, tare, tonkatsu sauce, goma-dare, mentsuyu…), plus common world sauces; same recipe format with ratios, scaling, chef secret) (tea, coffee, sharbat, doogh, sherbets, Japanese teas, ramune-style soft drinks…). NO alcoholic/intoxicating DRINK recipes at all (user's rule, overrides 'uncensored' for drinks); alcohol used only as a cooking ingredient (e.g. mirin) stays, labeled. COUNT (user 13:46): aim to DOUBLE the recipes on both sides (≈400 ja-side, ≈416 fa-side) if enough real sourced recipes exist — never pad with invented ones. AI HELP: in every recipe a «از هوش مصنوعی بپرس / AIに聞く» button that opens the AI tab with that recipe as context (substitutes, scaling, what went wrong, step help).
- AI EVERYWHERE + AI CAN ACT (user 13:49): an AI helper reachable from EVERY section (contextual: knows the screen/item open). Rules: (1) very low token use — short system prompt, send only the needed context, cache answers, cheapest model that is accurate, stream; (2) answers must be correct — user 13:50: NOT limited to the app's content; a GENERAL AI with INTERNET access (Gemini with Google Search grounding, cite sources briefly), still say "not sure" instead of guessing, never invent readings/meanings; watch the free-tier limits of search grounding; user 13:50: the AI uses ITS OWN internet — all searching/fetching happens server-side (Cloudflare Worker → Gemini/Google Search), the phone only talks to our Worker, so it works even where sites are filtered for the user; (3) politely refuse anything unrelated to the app's topics (Japanese/Persian language, culture, cooking, the app itself); (4) the AI can operate the app via a safe whitelist of actions (function calling): change settings (e.g. "make the theme manga" → switch theme), open screens and run tools (e.g. "do the sentence DNA" → open DNA screen with the sentence and run it), start a lesson, scale a recipe, set notifications. Show what it did with an undo button; never touch account/security settings. Keep Crimson Noir theme.
- BUG (user screenshot 13:51, ja-side home): the «ことわざと文学» card icon shows a clipped «اد» — glyphJa 'ادب' (app/lib/core/mode/side_features.dart:115) overflows its icon box and RTL text gets cut on the left. Fix: wrap glyph in FittedBox / fixed-width box with proper RTL, or use a single letter; check ALL glyph icons both sides with screenshots. Ship in build 40.
- BUGS & LAG (Hark check 13:54, build 39 / 127c8fe CI): (a) build-desktop-arm64 «linux / build» fails at step 'Publish to Release "latest"' (upload/asset clash) — Linux arm64 desktop not published; fix the publish step. (b) perf «android» fails at 'Report + budget' — the CI emulator dies mid-tour, so no Android perf numbers; give the Android perf job a stabler emulator (API 30/x86_64, more RAM, shorter tour chunks) and write the Android budget file. (c) user's clipped glyph bug (above). (d) Still untested on a real phone: updater install, karaoke lag, AI answers, 7-hour soak — do a full no-lag/no-crash QA sweep (qa-sweep.yml) after each build and before telling the user "done".
- COMPANY INTRO (user 13:57): docs/brand/iranite-karabozom-intro.mp4 is the logo animation of the user's company «Iranite Karabozom / ایرانیت کارابازوم». Play it FIRST at every app launch, before the Crimson Noir splash, then flow smoothly (cross-fade/morph) into the Crimson Noir icon animation and the app. No lag, no black flash (pre-warm the video, native splash color matched), tap to skip after first run, respect reduce-motion; keep it short and keep startup fast. Copy it into app/assets/brand/ when implementing. RULE: the user's FUTURE apps must open with this same intro too. EDIT (user 23:40): REMOVE the red rectangular frame/border (box lines + corner marks) around the IK logo in every frame of the video; ALSO REMOVE the loading bar rectangle and the small dots under it (user 23:41). Keep only the IK logo and its animation on black. QUALITY (user 23:41): source is only 720x1280 with pixelated scanline edges; make the logo sharper/higher quality: best = redraw the IK mark as a clean vector (SVG/CustomPainter) matching the original shapes and colors, and recreate the same animation natively in Flutter at device resolution (crisp, tiny size, no video decode lag); fallback = AI upscale to 1080x1920+ and denoise. Show the user a preview before shipping. Do it once offline (ffmpeg mask/inpaint of the thin red lines, check frame by frame that no logo pixels are lost), save as the asset the app uses, keep the original too.
- LATER (user 13:04): a «پشتیبانی / サポート» (Support) section. DO NOT build it yet. After ALL other to-do items (§0 and §11) are finished and verified, tell the user (in Persian, short): «همه‌ی کارها تموم شد، آماده‌ام بخش پشتیبانی رو بسازم — بگو چی می‌خوای» and WAIT for his spec. In the SAME message also ask (as an idea, user decides then): «آپدیت بزرگ بعدی رو نوروز ۱۴۰۶ رونمایی کنیم؟»

## 1. What it is
Crimson Noir: Japanese <-> Persian translator + learning app.
- App: Flutter (Android main target; Windows + Linux desktop builds, x64 and arm64). Package app/.
- Backend: Cloudflare Worker `crimson-noir-api` (backend/), live at https://crimson-noir-api.crimson-noir.workers.dev -> Google Gemini for translation/AI, Edge neural TTS proxy, content packs in KV, in-app updater endpoints.
- Repo: github.com/masudzamani1354-cellakaksjs/crimson-noir (PUBLIC since 2026-12-28 07:24). Default branch main.
- Owner: Masud Zamani (Iran, Samsung Galaxy A17, Persian speaker, no PC). GitHub downloads do not open for him -> APKs reach him as a direct file attachment, and since build 34 the app updates itself through the Worker.
- History: the app was first built by an earlier Hark account (that chat is in files/uploads/crimson-noir-hark-chat-part1.pdf of the old project; its result is SPEC.md). This project continued from 2026-12-25.
- Other repos of the owner (not this app): kotoba-translator (old, outdated), iranite-karabozom (a different subtitle/lyrics app). In the user's pasted prompts the name "Iranite Karabozom" means Crimson Noir (user said so 12-29).

## 2. How the user wants to work
- Talk in Persian, short, plain everyday words. Final results only, few messages, few questions - just do it. ("فقط خودت نتیجه‌ی اصلی و عالی بدی", 12-25)
- Never say "done" unless verified; say honestly what is untested. User wants "0% error" - meaning: test everything yourself before saying it works.
- When the user is away: check the bugs yourself, run a full QA sweep, do not wait for him ("خودت ایرادات رو چک کن", 12-29).
- Screenshots to show new UI. Deliver the APK as a FILE attachment (not a GitHub link). Do not send installers while features are still coming unless he asks ("[نفرست] فقط عکس بگیر", 12-27); when he says ship, send it.
- He often sends bugs as screenshots; fix them all, then do a full QA sweep yourself.
- He sends long feature prompts as pasted text; treat them as specs (see section 10, group K).
- He does not set yearly goals; works one step at a time.

## 3. Hard rules (never break)
- NO censorship in translation or TTS, both languages: crude words stay equally crude, insults keep their target, no moral notes. Only the age gate (under 14 / 14-17 / 18+, asked before the course) changes learning content; explicit sexual content only 18+; never sexual content involving minors; no minor / high-school persona with seductive or sexual voice styles (Hark declined this repeatedly; seductive styles only on adult voices).
- No fake features. No machine translation of content meanings: meanings, readings and examples only from recorded sources; anything AI-made is generated on demand and labelled «ساخته‌ی هوش مصنوعی».
- Never guess Japanese readings/romaji (JmdictFurigana-confirmed or hand-reviewed); if unsure, do not show.
- Fully separate sides ("separate drawers", 12-27): fa side (Persian speakers learning Japanese, UI Persian) and ja side (Japanese speakers learning Persian, UI Japanese). No screen mixes both. Only link = Settings «زبان من» / first-run picker (asked in Japanese, English, Persian). Full feature parity: everything built for Japanese is built for Persian too.
- App name "Crimson Noir"; never the owner's name in the app.
- «جدید / 新» badges on new content. Content must be updatable from the server (packs).
- Free and honest: everything free; never claim "unlimited" AI quota; show real limits.
- Never touch Cloudflare KV keys `cfg:*` (hold the Gemini key + access token hash). Never commit tokens.
- Never commit: app/pubspec.yaml sqlite `hooks:` block, generated_plugins.cmake, pubspec.lock changes from `pub get`.
- Keep the release keystore (signing secrets are GitHub Actions secrets ANDROID_KEYSTORE_*; an encrypted backup was in the old workspace work/keystore-backup). Updates must keep app data, including downloaded voice models (user asked 12-25).
- Tests never call real Gemini/TTS (mocks only).
- Voice: one TTS engine per utterance; only real VOICEVOX styles (no DSP imitation, no nearest-voice substitution).
- Android 6 and older impossible (minSdk 24). 32-bit -> online voices only. Windows 7/8 impossible (Flutter 3.50 needs Win10+); no 32-bit desktop.
- Persian voice must be free + unlimited: (SUPERSEDED 12-31 11:31: remove all Persian voices, see §0) Edge fa-IR **Farid only** online (user 12-31 10:57: Dilara sounds bad — removed; never bring her back), Piper fa_IR offline (Haaniye/Ganji; Amir misreads, manual only), Gemini TTS optional emotion layer (small free quota), cached 30 days in KV.
- Explanations in plain words, short sentences, examples, no jargon (both languages).
- Subagents: push early and often to wip/* branches; /tmp gets wiped; max ~3 heavy Flutter agents at once (RAM).

## 4. Build / CI / release
- Push to main -> GitHub Actions `build-apk` (analyze + tests + APK) -> Release `latest` with APKs (arm64-v8a, armeabi-v7a, x86_64, universal), SHA256SUMS.txt, app-version.json (build number = workflow run number = versionCode). Also build-desktop (Windows/Linux x64), build-desktop-arm64, perf, backend-ci, qa-sweep, laws-sources (weekly), dict-fa (daily, commits pins with [skip ci]).
- A push whose tip commit says [skip ci] triggers nothing - dispatch builds by hand.
- Branches: `branch-check` runs on wip/* pushes (backend, app-test, apk-arm64, tinyasr-linux). Work on wip/* branches, get green, then fast-forward main.
- Release notes for the updater: app/release_notes.json (fa + ja), edit by hand before every main release.
- Local Flutter tests often OOM in small sandboxes -> rely on CI. Isolate.run closures only from top-level functions.

## 5. Backend deploy
- `cd backend && npm ci && CLOUDFLARE_ACCOUNT_ID=<owner's account id, from the Cloudflare dashboard> npx wrangler deploy` with a Cloudflare API token (the owner creates tokens himself; Cloudflare login is Google sign-in, a browser cannot do it).
- Bump version in backend, run mocked tests (vitest), deploy, check `/v1/ping`. Never deploy an older backend over a newer one (check /v1/ping version and feature list first).
- Content packs: tools/academy/upload_packs.sh, tools/slang/*, tools/cooking, tools/laws, tools/course -> KV; always bump the pack version when content changes, then download back and compare sha256.
- In-app updater: `/v1/app/latest`, `/v1/app/apk/<abi>`, `/v1/app/file/<desktop name>` (streams Release asset with Range, GitHub is blocked in Iran), cached in KV `appupd:*`.
- Cloudflare KV free tier: daily ops alert hit 50% once (12-29); watch it.

## 6. Current state (2026-12-31 05:30)
- main 3b85d86 = build 38 (v1.1.0), delivered by the in-app updater (Release `latest`, app-version.json, `/v1/app/latest`). Build 37 (792486e) was the first build with all 12-31 work; build 38 adds the final QA fixes. Build 34 (4e40ac6) was the last manual APK install.
- Backend 1.7.7 live (version cdf7c90a): /v1/assistant a5 streaming (SSE) + AI memory notes; never deploy a backend source older than 1.7.7.
- 12-31 work now in main: AI tab streaming answers + typing/cursor motion + AI memory «حافظه»/「メモリー」 (local, editable, on/off) + gapless live reader; Iranian Persian voice by default (Edge Dilara online, Piper Haaniye offline; no more Afghan-sounding voice); Sentence DNA sheet everywhere (translator, «جمله‌ی خودم», lessons, conversations, dictionary, slang/proverbs, AI lines) + ja-side 「じぶんの文」; first-run tour «راهنمای شروع»/「はじめてガイド」 (also from Settings); «ادبی»/「ことわざと文学」 tab with usage rules; Reports screen link to change the side; notifications for every section; motion system; idle screens ask for no frames (decorative loops rest, Home ink drift rests after 12 s); content: course ja v5 / fa v6, encyclopedia 1097 articles, laws 181/130, ja-side sweets 100, cooking photos ja 132/200.
- Content as before otherwise (section 6 of the 12-31 01:00 version): courses 118 ja / 103 fa lessons, slang/kinaye/proverbs ~10,681, dictionary Persian glosses 43,109.
- CI: branch-check green on the main tip; final QA sweep run 52871458182 (32 shards, every route both sides, dark/light, A17 + small phone) done, its real findings fixed in build 38 (see section 7).
- Perf (CI): the tour now records `app_frames` (frames the app itself asks for). Idle screens on Windows and Linux: 0 app frames in 2 s (Linux my-sentence 3). The old "60+ frames on idle screens" were the live test binding redrawing by itself, not the app. Android perf emulator still dies mid-tour at a random screen (20 s / 103 s / 154 s): the emulator process vanishes (console port refused), app alive and not killed, no OOM, host 9.6 GB free - a CI emulator problem, not an app crash. Android budget file still not written.

## 7. In flight at 12-31 01:00 - all DONE and merged (main 3b85d86)
- wip/ai-tab-1231 (streaming, memory, motion, gapless voice; backend 1.7.7) - merged.
- wip/fa-voice-1231 (Iranian voice default, gapless prefetch; sample work/sample-iranian-voice.mp3) - merged. tiny-ava (Mana voice) still only a candidate if the user is not satisfied.
- wip/dna-1231 (DNA reuse) - merged. wip/content-1231 (394032a) - merged. wip/polish-1231 (motion, notifications, tour, «ادبی», Reports side link, zero analyzer warnings) - merged.
- Integration wip/integrate-1231: idle-frame fix (loopFew, InkBackground.activeFor, idle_frames_test), AI-tab scroll-to-end fix, release notes fa+ja.
- Final QA sweep fixes (build 38): disabled buttons no longer dark-on-dark (smart review «مرور آزمونی»/「テストの復習」, mistakes notebook, write-quiz 「採点」, pronunciation lab); conversation "ScrollController attached to multiple scroll views" when switching layout; ja-side buttons はい instead of English "OK" (conversation, AI mic, settings, time picker); Persian letter grid overflow on small phones; course-extras ripple. Left (heuristic, not bugs): contrast flags on text behind the translucent nav bar, "dead" taps on already-selected chips («همه», «عادی», current theme), Japanese grammar titles on the fa side and Persian quotes on the ja side (content, intended), duplicate-icon counts on lists.
- Next: tutorial videos fa + ja (item 124, approved), then section 11.

## 8. Open items / known gaps
- 26 Iranian dishes (ja side cooking) still without a photo (no exact-dish free photo found); ja photos 132/200.
- Not tested on a real phone: voice naturalness, karaoke lag, updater install flow, real Gemini answers, 7-hour soak on the phone.
- Remaining heuristic QA findings in ci/qa-*/findings.json (run 52871458182): text behind the translucent nav bar, already-selected chips counted as dead taps, duplicate icons on lists - checked, not bugs.
- Mecari models: app pins models-20261223; models-20261226 (better readings) exists - not updated.
- Android perf budget file (tools/perf/budget_android.json) never written (the CI emulator dies mid-tour, not the app); openSUSE desktop smoke failed (mirror).
- See section 11 for promised-but-not-done features.
- GitHub: account must enable 2FA before 2027-02-09 (owner's job).
- Security: on 2026-12-25 the user typed an email password in the chat; advise him to change it.

## 9. Key docs in the repo
README, ARCHITECTURE.md, SPEC.md, THEMES_SPEC.md, app/APP_NOTES.md, docs/PARITY.md, docs/ACADEMY_PARITY.md, docs/encyclopedia-schema.md, data/slang/README.md, tests/backend_qa_results.md, THIRD_PARTY_NOTICES.md, LICENSE (GPL-3.0).

## 10. Every request ever made + status
Source: every user message in this project's chat, 2026-12-25 to 2026-12-31 00:45 (211 messages), plus the 5 pasted spec prompts. Dates are Tehran time. Persian key phrase in «». Status words: DONE (verified in repo/CI), PARTIAL, NOT DONE, IN FLIGHT (branches of 12-31 00:40), DROPPED (user dropped it), DECLINED (Hark refused for a safety rule), DECIDED (a choice, not a feature). "Untested on phone" = built and CI-green but the user never confirmed on his phone.

### A. Delivery, install and updates
1. DONE - APK did not install / download link failed (12-25 «دانلود نمیشه... لینک دانلود بده», «بزنم تو گوگل مستقیم دانلود شه»). Fixed by sending files / Drive direct links.
2. DONE - Updates must not delete downloaded voices (12-25 «موقع به روز رسانی... پاک نشن»; 12-26 again). Downloaded voices kept (c54affb test).
3. DONE - Send the app as a direct file, not GitHub (12-29 «نمیخوام برم گیت هاب... از یه لینک مستقیم بده»). Rule since 12-29.
4. DONE - In-app update over the internet (12-26 «داخل برنامه با اینترنت بروزرسانی»; 12-29 «اپدیت کردی بیار جلو برنامه بعد انیمیشن اوپنینگ تا دانلود نکردم از امکانات استفاده نکنم»). bc17b92, backend 1.7.5; forced update card after the intro, features locked, downloads via Worker. Build 35 delivered this way. Install step untested by user.
5. DONE - Auto-update of content (slang etc.) and the app (12-26 «اپدیت خودکار هم تو اصطلاحات هم تو برنامه»). Packs update from KV; app via updater.
6. DONE - Windows and Linux versions with screenshots (12-27 «نسخه ویندوز و لینوکس... عکس بگیر»). a3d48cb + desktop-wide; screenshots sent.
7. PARTIAL - Run on all Windows (7, 8, 10, 11) and all Linux, 32 and 64 bit (12-27 «ویندوز ۷ و ۸ و ۱۰ و ۱۱... ۳۲ بیتی یا ۶۴ بیتی»). Done: Win10/11 x64+arm64, Linux x64+arm64 old-glibc, 8 distro smoke tests. Impossible: Win7/8, 32-bit desktop (told user).
8. DONE - Themes, graphics, animations and mouse work on desktop (12-27 «تم ها... گرافیکا و انیمیشنا... با موس»). Desktop tours with frame timing, mouse stroke test.
9. DONE - Deliver APK + Windows + Linux together (12-28 «هم apk هم ویندوز هم لینوکس»). Release links 12-28/12-29.
10. DONE - Do not send installers until all ideas are in; screenshots only (12-27 «[نفرست]... فقط عکس بگیر»). Later overridden by user's ship requests.
11. DONE - Make the repo public, but only after checks (12-26 «بعد اینکه ایرادات حل شد عمومیش کنیم», «فعلا عمومیش نکن»; 12-28 «عمومیش کن»). Secrets scan, keystore secured, GPL-3 LICENSE; public 12-28 07:24.
12. DONE - Worry about GitHub Actions storage full / CI failures (12-26, 12-27 «به مشکل بر نخوری؟»). Artifacts cleaned, upload non-blocking; public repo = free Actions.
13. NOT DONE - (owner action) GitHub 2FA deadline 2027-02-09 (12-27 forwarded alert). Reminder task exists for 2027-01-26.
14. DONE - Linux: change the mic/voice input (12-29 «برای لینوکس تغییرش بده»). TinyASR offline mic bundled (ae3e132).
15. DONE - Splash/opening animation must finish before entering the app (12-25 «انیمیشن کامل تموم نمیشه... یوهو میره تو برنامه»). Fixed 12-25 (3b55af5). Untested on phone after later changes.

### B. Translator
16. DONE - Translation must be uncensored, both languages (12-25 «ترجمه ها دوباره سانسور دارن», «مترجمتم برو بدون سانسور کن»). Backend p8 prompts + fidelity check + model fallback (1.2.1). User has not re-confirmed.
17. DONE - Conversation section did not work («بخش مکالمه اصلا کار نمیکنه», 12-25). Backend redeployed with /v1/converse.
18. DONE - Conversation censored some words, both languages (12-25). Same uncensor work.
19. PARTIAL - Conversation has no attractive animation (12-25 «تو بخش مکالمه انیمیشن جذابی نداره»). Some animation added 12-25; app-wide motion system IN FLIGHT (wip/polish-1231).
20. DONE - Conversation unlimited (12-27 «میخوام مکالمه بی نهایت باشه»). 6dea9a2 (rolling summary, no turn caps). Honest AI quota still applies.
21. PARTIAL - Conversation audio and translation very slow, Japanese side fails or censors (12-26 «خیلی خیلی کنده»). Server chunking, caching, timeouts done; real-phone speed unmeasured.
22. DONE - Split Translation (12-27 idea list). wip/ideas, merged 5578aac.
23. DONE - Furigana generator above kanji (12-27). Merged; Persian twin = harakat tool.
24. DONE - Deep Meaning (why Japanese say it this way, cultural sense, where a Persian speaker misreads) (12-27). Merged.
25. DONE - Smart flashcards with spaced review from translated words (12-27 «حافظه هوشمند لغات»). SM-2 SRS merged.
26. DONE - Tone Lab: one sentence in many tones (formal, romantic, cold, angry, friendly, rude, literary) with explanation (12-27). Merged.
27. DONE - Tone Lab must show an exact translation for each tone (12-29 «ازمایشگاه لحن چرا ترجمه دقیق نداره»). 36ed925.
28. DONE - Sentence DNA: full breakdown (particles, verb, irony, feeling, hidden meaning), both languages (12-27). Merged.
29. PARTIAL - Sentence DNA incomplete: "where is the word sex", every piece needs audio (12-29 «کلمه سکس کجاست تو دی ان ای؟ بقیش چرا مکالمه ندارن»). Per-piece meaning + audio done (36ed925); the specific "sex" word case unverified.
30. DONE - Copy/reuse Sentence DNA in other sections (my sentence, normal translator, lessons) (12-31 «دی ان ای جمله رو کپی کن و تو بخش های مختلف... استفاده کن»). Shared DNA sheet in translator, «جمله‌ی خودم», lessons, conversations, exercise feedback, dictionary, slang/proverbs, AI lines + ja-side 「じぶんの文」 (56d06ec, main build 37).
31. NOT DONE - Musical translation «ترجمه موزیکال», ja<->fa, keeps lyrical/colloquial register and rhythm, with attractive animations and audio playback; must not drop repeated words (12-26 «همه چی ارومه من چقدر خوشبختم» stays colloquial; «مستیم مست» repetition bug; «اپشن صوتی هم باشه»; «تاکیدی روی فارسی هم»). Only a chat demo was given; no musical mode exists in the app (grep: none). Design notes: rhythm from the user's own text (syllables/morae), no song database, optional hum/record for tempo.
32. DONE - Persian-side dictionary/vocabulary should show Persian, not English (12-27 «انگلیسیه چرا... فارسیش کو؟»). dict-fa Persian glosses (43,109). Rule: Persian first, English beside it (12-27 «اول فارسی بعد بغلش انگلیسی»).
33. DONE - Tap a word in conversation to see the dictionary (part of 12-27/28 integrate work). Merged.

### C. Voices and audio
34. DONE - Voices not pleasant; add more, nicer, cleaner voices (12-25 «صدا ها دلچسب نیست... بیشتر بزار ولی قشنگ تر»). Edge Nanami/Keita, Irodori, VOICEVOX styles, Persian voices.
35. DONE - Glass voice icon in every section, Apple-like, to pick a voice (12-25 «مثل ایکون اپل شیشه ای»). voice_picker.dart frosted-glass chip.
36. DONE - Voice button at the top updates itself poorly / hard to notice (12-25 «دکمه صدا... خودشو کم به روز میده»). Frosted pill chip with voice name.
37. DONE - Virtual idol voice sounds like a small child (12-25 «ایدل مجازی انگار کودک خردسال»). More adult voice set 12-25.
38. DONE - Downloaded voice packs made no difference (12-25 «همیشونو دانلود کردم ولی تفاوتی نمیبینم»). Packs now applied; 12-29 «use now» after download (6da20b4).
39. DONE - Explain what the downloads are for and what the Japanese text on voices means; translate each voice's description beside its name (12-25, 12-26 «بغل اون اسم خارجیا یه توضیح... که صداشون چه شکلیه»). Persian voice descriptions (c54affb).
40. DONE - Audio plays very slowly online and offline; target 1-5 s (12-26 «خیییلی کند پخش میشه», «۱ ثانیه حداکثر ۵ ثانیه»). Warm-up, caches, prefetch, timeouts. Real-phone timing unmeasured.
41. DONE - New, more believable voices, free and unlimited, in a new category, uncensored (12-26). Edge neural + Irodori + VOICEVOX; uncensored text to every engine.
42. DECLINED - High-school / young voices with seductive or lustful styles, "18, 19, 20+" young seductive, school persona (12-26 «دبیرستانی شوخ طبع شهوت امیز», «حالت اغوا گر جوان», «جوان ۱۸ و ۱۹ و ۲۰»). Hark rule: no minor/school persona with seductive styles; seductive styles kept on adult voices only; minor-labelled speakers had seductive styles removed.
43. DONE - Mixed voice styles (combine modes) (12-26 «بشه ترکیبی هم استفاده کرد»). Style mixer merged with real styles only (86bb7a7).
44. DONE - Voices suddenly turn robotic and back (12-26 «یوهو به حالت رباتی تبدیل میشن»). One engine per utterance, no mid-sentence switch.
45. DONE - Tap a selected voice style again to deselect it (12-26). 86bb7a7.
46. DONE - Each style must sound like that exact voice in that exact mode, any number of times, never robotic (12-26 «میمیکاچون اغوا گر با مینیکاچون عادی فرق کنه»). Real VOICEVOX styles only. «میمیکاچون» matches no VOICEVOX name -> see 47.
47. DROPPED - «میمیکاچون» voice (12-26, 12-29 «نمیفهمم»). No such voice exists; dropped 12-29 unless the user brings it up.
48. DONE - Irodori clips with real emotions, uncensored, clear, non-robotic (12-27 «دقیق با حالاتش... شفاف و بدون رباتیک»). Pack 139 clips (200e8a5).
49. DONE - Offline audio very slow/irregular or not working (translator, academy, practice) (12-26). Offline engines + caching; real-phone check pending.
50. DONE - Persian voice, with emotion if real, free and unlimited (12-27 «برای زبان فارسی هم صوت بزار... با حالت», «رایگان باشه و بینهایت»). Edge Dilara/Farid + Piper; Gemini emotion optional.
51. PARTIAL - Persian voices collected from many sources, zero errors (12-26 «از منابع مختلف جمع اوری کنه خطا ها صفر درصد»). Edge + Piper + Gemini; quality still disputed (see 53).
52. DONE - Persian voice completely wrong/garbled (12-29 «صدای فارسی کاملا غلط... چرت و پرت»). Cause: Piper Amir default; fixed defaults (7737fb0).
53. DONE (user to confirm) - Persian voice truly natural, not robotic; sounds Afghan / unclear; put a proper Iranian voice (12-29 «واقعا درستش کن یعنی رباتی هم نشه»; 12-31 «اینایی که میدی افغانین»). Iranian voice is now the default: Edge Dilara online, Piper Haaniye offline (the «استفاده کن» switch had sent all Persian to Piper); gapless prefetch. Sample work/sample-iranian-voice.mp3. If he still dislikes it: tiny-ava (Mana).
54. DONE - ja side: Persian voices first, then Japanese (12-29 «ایکون های صدای ایرانی اول بیاد بالا»). 7737fb0.
55. DONE - Control audio everywhere (12-29 «این صدا رو همه جا بشه کنترل کرد»). Global mini-player (app-rest).
56. DONE - Change voice mode/style from there (12-29 «بشه حالت صدا را تغییر داد»). Mini-player styles.
57. PARTIAL - Highlight the words being read in conversation; highlight lags (12-29 «کلمات زیرش معلوم نمیشن», «عقب می افته»). Karaoke synced to audio position + Edge word timings (36ed925, 1.7.6). Lag untested on phone.
58. DONE - Downloaded items must be usable immediately (12-29 «این چیز هایی که دانلود میکنم... استفاده نتونستم»). 6da20b4.
59. DONE (user to confirm) - AI voice slow and choppy (12-31 «صوت هوش مصنوعی کنده و تیکه تیکه»). Gapless live reader: first sentence alone, then batches ≤3 sentences/260 chars, next batch prefetched (build 37).

### D. Academy (kana, kanji, writing, own sentence)
60. DONE - Easy writing check accepted scribbles; make shape strict (not stroke order) (12-25 «خطخطی کنم قبول میکنه... تو درست نویسیش»). Strict kana shape check.
61. DONE - Audio on every hiragana, katakana and kanji, with reading for learners (12-25 «کل کانجیا هیراگانا ها کاتاگانا ها رو به روز کن», 12-26 again «چرا وصل نیست»). c54affb (all kana/kanji, on/kun + examples).
62. DONE - Academy audio the earlier account promised was missing (12-25 «این صوت هایی که گفتی تو قسمت اکادمی هست کو؟»). Same as 61.
63. DONE - «جمله‌ی خودم»: learn my own sentence fully (grammar, speech rules, voice); user writes it in the app; strict grading (12-25 «جمله خودم رو نمیتونم یاد بگیرم», «سختگیرانه عمل کن»). df0d0b6 (type + handwrite, exercises from it).
64. DONE - Custom sentence in voice/conversation too unrelated and easy; a wrong answer scored 16% - stricter (12-25). Strict say-it scoring (unrelated ~0, pass >=85%).
65. DONE - Tap instead of long-press on letters/words to learn them; audio only when the user wants (12-26 «نگه داشتنی نباشه ضربه ای باشه»). Kana tiles: tap opens character, play strip (86bb7a7). Other screens unverified.
66. DONE - Teach Hiragana/Katakana, full Kanji and parts, grammar and particles, verbs and tenses, Keigo, slang/internet, proverbs and culture, staged tests and JLPT (12-27 list «اینا هم ببین کدومشو کامل انجام دادی»). wip/academy merged: particles 37, ja conjugation 51 forms/3,509 verbs, keigo, JLPT-style mocks.
67. DONE - Persian rules and characters for Japanese learners: tashdid, harakat, hamza, آ, ای, او, ezafe, ZWNJ, full explanation (12-27 «تشدید َ ِ ُ ء ئ آ...»). fa course + harakat tool.

### E. Reverse mode (Japanese speakers learning Persian) and sides
68. DONE - Reverse mode: everything built for Japanese also for Persian learners (writing, grammar, translator, dialogues, voice styles), uncensored, same theme (12-26 «این کار رو کامل برعکس... انجام میدی»; 12-26 «هر چیزی که برای ژاپنی کار کردی همونم برای فارسی»; 12-27 «رک بگم هر چی برای ژاپنی کار کردی برای فارسی هم میکنی»). ja side built; PARITY.md. Ongoing rule.
69. DONE - First launch asks (in Japanese, English, Persian) which direction; changeable later in Settings or Reports (12-26 «برای اول کار کاربر انتخاب کنه... تو قسمت تنظیمات یا گزارش تغییرش بده»). First-run picker + Settings «زبان من» + Reports screen link «زبان من / わたしの言葉» (polish-1231, build 37).
70. DONE - Accurate Finglish romanization for Persian (سلام = salam), uncensored (12-26). RomanText, Finglish from sources.
71. DONE - Theme splash/onboarding look only on first run, keep theme everywhere (12-26 «تم... فقط بار اول برای کاربر»). Existing first-run splash/theme.
72. DONE - Separate drawers: fa and ja must not be mixed in one screen; only Settings links them (12-27 «میخوام کشو هاش جدا باشه»). AppSide split (merge/integrate).
73. DECIDED - Persian buttons on the ja side become Japanese (12-29 «دکمه های فارسی تو بخش ژاپنی ژاپنی بشن؟ نمیفهمم»). Decided by separate-sides rule; ja-side strings Japanese.
74. DONE - What was done for Japanese users learning Persian? (12-27 question) Answered; ja-side preps 11, grammar 19, taarof drill.
75. DONE - Persian course complete from absolute beginner? (12-29 «فارسیش کامله از مبتدی مبتدی؟»). fa course A1-C2, 103 lessons.

### F. Literature, slang, proverbs, kinaye
76. DONE - Youth/school/internet slang section «اصطلاحات» (12-26). wip/slang merged; ja + fa.
77. DONE - Literature section «ادبی» both languages: proverbs and kinaye, common and rare, uncensored, with audio, meaning, romaji, usage rules, attractive animations (12-26 «ضرب المثل و کنایه های بسیار... به همراه اموزش قواعد انها... با انیمیشن های جذاب»). «ادبی»/「ことわざと文学」 tab: sayings grouped by kind, short usage rules per kind, example of the day from the packs, way into the full lists, motion (polish-1231, build 37). Per-proverb rule lessons not written.
78. DONE - More kinaye and proverbs from both, comprehensive, with conversation (12-27 «بیشتر بیار... با مکالمه»; 12-28 «بیشتر از این حرفاست»). Several rounds.
79. PARTIAL - 900 per section per language, recorded meanings, no machine translation (12-28 «ژاپنی ۹۰۰ تا... ۹۰۰ تا فارسی... نه ترجمه ماشینی»). Now slang-ja 1626, kinaye-ja 1549, proverb-ja 1637, kinaye-fa 1781, proverb-fa 3417; slang-fa 671 (sources ran out).
80. DONE - 1-2 thousand Iranian proverbs/kinaye both sides + AI explain (12-28 «یه ۲ هزار... قابلیت هوش مصنوعی هم بزار»). proverb-fa 3417; /v1/explain_idiom (labelled).
81. PARTIAL - Many more slang/swears/proverbs, e.g. «پ نه پ», «گوه نخور», «کهکه خوری», «چه کهکه‌ای لا کوکو کردی», «آفتابه لگن هفت دست شام و ناهار هیچی» (12-29). Total 10,681; «پَ نَ پَ» and «آفتابه لگن» in; «گوه نخور», «کهکه خوری», «چه کهکه‌ای...» not in any source -> not added (rule: sourced only).

### G. Culture, laws, encyclopedia, cooking
82. DONE - Culture Bridge: cultural differences for each side, e.g. explain کرسی to a Japanese as kotatsu (12-27). Merged with academy; «پل فرهنگی».
83. DONE - Foods, drinks, medicines of both countries, old and new (e.g. ramune-type bottles), uses and properties, uncensored, reference-grade (12-27). Encyclopedia 688 articles; folk claims shown with evidence status; no step-by-step drug/tobacco use (Hark rule).
84. DONE - عنبر نسارا explanation for Japanese (12-27). Stored as dried female-donkey dung, not tobacco, with the user's claim shown under beliefs/unsourced (user: «ما تو ازمایشگاهمون کشفش کردیم منبع معتبر نمیدونم»).
85. DONE - Section for religious/scientific/legendary/magical/social/etiquette beliefs where no source exists (12-27 «باور های مذهبی/علمی/افسانه ای...»). Beliefs tab.
86. DONE - Manners, social and behavioural differences for both (12-27). Culture bridge + taarof.
87. DONE - Laws of Japan and Iran, new section, plain words, all laws, updatable with new laws marked new, written per side (Iranian user = Japan laws; Japanese user = Iran laws) (12-27 «قوانین های ژاپن و ایران... قابل اپدیت باشن»). Laws fa 125 / ja 89, 94+ sources, weekly checker, «جدید» badges.
88. PARTIAL - Put ALL laws and foods, not a few (12-29 «غذا ها و قوانین هاشو دیگه بزار همشونو»). Doubled to 125/89 and 208/182 recipes; "all" is open-ended; more IN FLIGHT (wip/content-1231).
89. DONE - Cooking section: >=50 sweets + >=50 dishes of the other country per side, clear photos, accurate recipes, tips, substitutes for missing ingredients, AI covers cooking (12-29). fa 104+104, ja 100+82; AI cooking context (1.7.2).
90. PARTIAL - Clear, correct photo for every recipe (12-29). fa 208/208; ja side 132/200 - 26 Iranian dishes still without a photo (no exact-dish free photo found).
91. DONE - Where are manners, culture, sweets, cooking? -> top tiles (12-29 «کجان»). Academy top tiles.
92. DONE - Separate laws / culture bridge / encyclopedia; encyclopedia far bigger (12-29 «جدا شون کن... دانشنامه رو فوق العاده بیشتر»). Separated; 688 articles. More (1000+) IN FLIGHT.
93. DONE - More lesson stages, articles, laws (12-31 «مراحل اموزشش و مقالات و قانون... زیادش کن»). Course ja v5 / fa v6 (more stages), encyclopedia 1097 articles, laws 181 (fa side) / 130 (ja side) - content-1231, live.

### H. Course (zero to advanced) and AI tutor
94. DONE - Full zero-to-advanced course per side, placed beside Academy in the middle of the nav (12-29 «اموزش صفر تا صد را بغل اکادمی در وسط»). ja 118 (N5-N1), fa 103 (A1-C2).
95. DONE - Age gate before the course: over 14 or not (12-29 «اول بپرس طرف سنش بالای ۱۴ سال هست»). Implemented as under 14 / 14-17 / 18+ (explicit only 18+).
96. DONE - Uncensored real-life course topics per pasted prompt (relationships, body, medical, swears, slang, double meanings) (12-29 pasted-text-f2c696e387f6). Within the age gate.
97. PARTIAL - Diagnose WHY the learner is weak and give cause-specific remedial courses (12-29 pasted-text-55ddb264e736 «بفهمد چرا ضعیف است»). 12 weakness types + SRS + error notebook done; full AI-driven remedial mini-courses partly.
98. DONE - Lessons unlock in order for both sides, many learn/practice/exam stages, not everything open (12-29 «درس ها به ترتیب... باز شن»). 36ed925.
99. PARTIAL - More teaching in lessons, both sides (12-29 «میزان اموزششم زیاد کن»). Roughly doubled; more IN FLIGHT (content-1231).
100. DONE - Conversations longer, higher level, not a few lines, clear speaker roles; fix the confusing "you speak Persian so well" line (12-29 «این چه سمیه... میزان سطح مکالمه رو بیار بالاتر»). Every lesson 12-25 lines, roles clear.
101. PARTIAL - Dialect track for the Japanese learner after Persian (Isfahani, Gilaki, Turkish, Tehrani...) with example (12-29 «داری چه کهکه ای لا کوکو میکنی»). Partly: Azeri, Kurdish, Gilaki, Mazandarani (+ Okinawan, Kansai on fa side); Isfahani/Luri/Kermani have no source yet; user's Isfahani example unverified.
102. DONE - Dialects need conversations (12-29 screenshot «برای لهجه ها چرا مکالمشون نیست»). Sourced dialect conversations added.
103. DONE - Academy UI per improved prompt: metro map, states, real task, 20+ exercises, games, daily quest, notebook, SRS, habits, culture capsule (12-29 pasted-text-d60409421304). academy-ux 69884f7.
104. PARTIAL - Full Language Academy spec (pasted-text-1c8e8e8aed48, pasted-text-e367db19ea24): XP/rewards/optional competition, media bridge, story mode, independent choice of UI/explanation/target language, future extra languages, etc. Core built; not every point of the long spec verified.
105. DONE - Courses link to the app's existing AI (teacher, exercise designer, checker, weakness analyst, conversation partner) (pasted prompts). AI adapter roles via /v1/assistant + learn.

### I. AI tab «هوش مصنوعی»
106. DONE - A separate AI option, only for the app's field, for every user of both languages (12-29 «یه گزینه دیگه کلا به نام هوش مصنوعی»). /ai and /ja/ai, backend 1.6.0.
107. DONE - AI connected to voice features, Persian and Japanese (12-29). faf6709 (read aloud, mic, hands-free).
108. DONE - Related things not in the app: AI answers the whole field (12-29 «اگر چیزی بود... ولی تو برنامه نبود چی؟»). Scope widened (1.7.0).
109. DONE - Check pronunciation precisely (12-29 «تلفظ رو دقیق چک کنه»). Pronunciation lab.
110. DONE (user to confirm) - AI answers dry; add animation; bring Japanese/Persian sounds; be creative; in-chat buttons (theme, server...) on request (12-29 «چرا انقدر خشک و خالی جواب میده انیمیشن بزار»). Warmer replies, quizzes, audio chips, allow-listed buttons, streaming answers with motion (build 37).
111. DONE (user to confirm) - AI tab has no animation and is slow (12-31 «هوش مصنوعی انیمیشن نداره کنده»). Streaming answers (first words at once), typing dots, cursor, follow-scroll, entrance motion, warm-up ping (backend 1.7.7, build 37).
112. DONE - Memory for the AI (12-31 «برای هوش مصنوعی حافظه بزار»). AI memory «حافظه»/「メモリー」: notes per side, editable screen, on/off (default on), «remember» suggestions (build 37).
113. DONE - AI covers cooking when a dish is missing (12-29). 1.7.2.

### J. Performance, quality, bugs
114. PARTIAL - Zero lag, even after ~7 hours a day; Android <=6, 6-12, 12+ tiers (12-27 «بدون لگ اجرا بشن بعد مدت ها کار... حدود ۷ ساعت»). Audit (device tiers, memory guard), soak 5000 turns, perf fixes; Android <=6 impossible; no real 7-hour phone test; app-wide polish IN FLIGHT.
115. PARTIAL - Lag to zero in every section on every platform (12-27 «میزان لگ رو... به صفر برسون»). Perf tour CI; Android budget file never written. IN FLIGHT (polish-1231).
116. DONE - Find and fix Persian and Japanese bugs/lag (12-27 «ایرادات و لگ های زبانات... به صفر برسونش»). wip/audit-1227 merged.
117. PARTIAL - Fix all general bugs the user showed (screenshots 12-28, 12-29) and ones he did not see (12-29 «رفع باگ های کلی»). QA sweep (every route both sides, 32 jobs) + fixes merged (build 35); some heuristic findings left.
118. DONE - Check the app yourself and fix new problems (12-25 «یه چکی هم خودت روش بزن»; 12-29 «خودت ایرادات رو چک کن»). QA sweep 12-30.
119. DONE as far as CI can check - 0% errors, everything precise (12-27 «احتمال خطا نده ۰ درصد»; 12-31 «خطا۰درصد»). Analyzer 0 errors/0 warnings, all tests green, final QA sweep 52871458182 real findings fixed (build 38). Real-phone confirmation still the user's.
120. DONE as far as CI can check - Do everything discussed, precise, high-quality smooth animations, no lag (12-31 «هر چی صحبت کردیم رو انجام بده دقیق با انیمیشن های عالی»). Motion system, idle screens ask for 0 frames, QA fixes (build 38).
121. DONE - Notifications for all sections (12-29 «قابلیت اعلان ها... برای تمامی قسمت ها»; 12-31 again). Every section has its own notification with a time in Settings «اعلان‌ها» (polish-1231, build 37).
122. PARTIAL - Precise, clear, uncensored, transparent everywhere, both languages, all themes (repeated 12-27 to 12-31). Ongoing rule; checked by QA sweep dark/light.

### K. Later / meta requests
123. DONE - First-run tutorial explaining what each section is for, lag-free, in theme (12-26 «اول کار به شخص اموزش بده بدون لگ هر کدوم از اون ها به چه دردی میخورن»). First-run tour «راهنمای شروع»/「はじめてガイド」, one light themed page per part of the app, skippable, reopen from Settings (build 37).
124. APPROVED 12-31 01:28 - Tutorial/intro videos in Persian and Japanese once the app is complete and public (12-26 «بعد که اجازه دادم ویدیویی بسازی»).
125. NOT DONE - (waits for user) Servers / sign-in / audio download flow - user said he would give instructions later (12-26 «بعدنا بهت میگم»). Never given.
126. DONE - Connect Gmail / Cloudflare so the backend could be deployed (12-25 several messages). Done 12-25 (token flow; owner creates tokens).
127. DONE - Save work when credits run out so it can continue (12-25 «کارا رو سیو نگه دار»). Resume notes + repo.
128. DONE - Tell me what you did / what you are doing (12-26, 12-27, 12-29 several). Summaries sent.
129. DONE - "Only for this one, the others no exclamation mark" (12-25 «علامت تعجب فقط برای این») - about a password character for Cloudflare, not an app feature.
130. DECIDED - Lusor (AI controls a real phone) (12-29): useful only with the user's own PC; not used.
131. DECIDED - Google AI Studio free subdomain vs Cloudflare (12-29): stay on Cloudflare (works from Iran, free, Hark can deploy).
132. DECIDED - "Second Brain for AI" shared memory to move to another account (12-31): not needed; this handoff file instead. Hark does not support automatic hand-off between accounts.
133. DONE - Write the complete handoff and send it, copyable, including things not done (12-31 «بنویسش... کامل», «حتی چیز هایی که گفتم و انجامش ندادی», «قابل کپی کردن بفرست»). This file.
134. DONE - Ignore "Iranite Karabozom" in pasted prompts = Crimson Noir (12-29).
135. DONE - Persian intro for each status summary / keep messages Persian (all chat). Ongoing rule.

## 11. Things promised but not done (the 12-31 branches have landed; do these next)
1. Musical translation mode (item 31): ja<->fa, keep register (colloquial stays colloquial), rhythm from the user's text (syllable/mora count per line), keep repeated/emphatic words (fidelity check), rhythm-timed audio playback both directions, attractive animation. Optional: user hums/records for tempo. Promised 12-26, never built.
2. Literature tab «ادبی» (item 77): DONE in build 37 (tab + usage rules per kind); optional extra: rule lessons per proverb.
3. First-run onboarding tutorial (item 123): DONE in build 37.
4. Tutorial videos fa + ja (item 124): APPROVED by the user 12-31 01:28 - make them once the app is complete (emulator screen recordings + narration with an Iranian Persian voice and a Japanese voice), keep in the plan.
5. Persian voice (item 53): user rejected Dilara; online voice is now Farid only (build 39, main 127c8fe). Ask him on the phone if Farid is OK; if not, try tiny-ava (Mana) offline and send samples first.
6. AI tab animation, streaming, gapless voice, memory (items 110-112): DONE in build 37; user to confirm on the phone.
7. Sentence DNA reuse across sections (item 30): DONE in build 37.
8. Missing photos: 26 Iranian dishes on the ja side (item 90).
9. Persian slang to 900 (item 79, now 671) and the user's unsourced examples (item 81) - only if a real source is found.
10. Dialects with no source yet: Isfahani, Luri, Kermani (item 101).
11. Remedial AI mini-courses per weakness cause (item 97) - finish to the pasted spec.
12. Notifications in every section (item 121): DONE in build 37.
13. Zero lag proof: Android perf budget file, a long soak on a real or emulated low-end phone (items 114-115).
14. Real-phone confirmation by the user of: updater install, voice naturalness, karaoke sync, Gemini answers.
15. Mecari models-20261226 update (better readings).
16. Servers/sign-in/audio-download flow - wait for the user's instructions (item 125).
17. Reports screen link to change the side (item 69): DONE in build 37.
