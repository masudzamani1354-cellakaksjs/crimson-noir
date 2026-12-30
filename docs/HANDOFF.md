# Crimson Noir - Handoff (for any new assistant or account)

خلاصه برای مسعود: این فایل همه‌چیزیه که یه دستیار یا حساب دیگه لازم داره تا کار کریمسون نوآر رو بدون پرسیدن ادامه بده. بخش ۱۰ فهرست کامل همه‌ی درخواست‌هاییه که تو چت گفتی، با وضعیت هرکدوم (انجام شده، نصفه، انجام نشده، در حال انجام، کنار گذاشته شده). بخش ۱۱ چیزهاییه که قول داده شد ولی هنوز انجام نشده. به دستیار جدید بگو: «این فایل رو کامل بخون و طبق قانون‌هاش ادامه بده.» توکن و رمز داخلش نیست؛ اون‌ها رو خودت بهش می‌دی.

Updated: 2026-12-31 01:00 (Tehran, UTC+03:30). Keep this file current: docs/HANDOFF.md in the repo.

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
- Persian voice must be free + unlimited: Edge fa-IR (Dilara/Farid) default online, Piper fa_IR offline (Haaniye/Ganji; Amir misreads, manual only), Gemini TTS optional emotion layer (small free quota), cached 30 days in KV.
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

## 6. Current state (2026-12-31 01:00)
- main 057c646 (= ad2ae76 build 35 v1.1.x + docs). Build 35 delivered via in-app updater. Build 34 (4e40ac6, 2026-12-30 04:20) was the last manual APK install.
- Backend 1.7.6 live (updater, ASR model proxy, Edge word timings).
- Content: Japanese course 118 lessons (N5-N1), Persian course 103 (A1-C2), every lesson has a conversation; encyclopedia 688 articles; cooking fa side 104 dishes + 104 sweets (208 photos), ja side 100 dishes + 82 sweets (120 photos; 17 Iranian dish photos missing); laws fa side 125 Japan entries, ja side 89 Iran entries; slang/kinaye/proverbs about 10,681 entries both sides; dictionary Persian glosses 43,109 / 219,574 (all 23,231 core); dialects (Azeri, Kurdish, Gilaki, Mazandarani, Okinawan, Kansai; Luri/Kermani/Isfahani no source yet).
- Features: translator (uncensored, Gemini model chain, fidelity check), manga mode, academy (kana/kanji with stroke order, audio on every character, strict shape check), «جمله‌ی خودم», dictionary, history, favorites, reports, 18 themes; conversation «مکالمه» unlimited; academy metro map, 27 exercise types, games, daily quest, error notebook, dual SRS, habits, culture capsule; course with sequential unlock, learn -> practice -> exam 70% -> real task; AI tab «هوش مصنوعی» with chat history, voice, allow-listed buttons; pronunciation lab; notifications; global mini-player + voice styles; natural Persian voice (sentence-level) + word karaoke; Split Translation, Furigana/Harakat tool, Deep Meaning, flashcards, Tone Lab, Sentence DNA; culture bridge, beliefs, cooking, laws, encyclopedia as separate tiles; Mecari readings; Irodori Japanese emotional clips; VOICEVOX voices; Linux offline mic (TinyASR); in-app forced updater; Windows + Linux builds.

## 7. In flight when this was written (dispatched 2026-12-31 00:40 from ad2ae76; branches were NOT yet on GitHub at 01:00 - check `git ls-remote` / worktrees under /workspace/work/cn-*)
- wip/ai-tab-1231: AI tab streaming answers, AI memory (local, editable, on/off), animations, gapless AI voice; backend 1.7.7.
- wip/fa-voice-1231: user says Persian voice sounds Afghan/unclear -> find what really plays, make a real Iranian (Tehrani) voice default everywhere, fix choppy playback; samples in work/fa-voice-samples; backend 1.7.8. Candidate offline engine: tiny-ava (mallahyari/tiny-ava, Apache-2.0 code, CC BY 4.0 weights, Mana voice = real Persian female) - offered to the user 12-30, not integrated.
- wip/dna-1231: Sentence DNA reusable in translator, «جمله‌ی خودم», lessons, dictionary, etc. (copy a DNA result into other sections).
- wip/content-1231: more lesson stages/teaching, articles, encyclopedia -> 1000+, more laws, Iranian sweets, missing photos.
- wip/polish-1231: app-wide motion system + no lag, notifications in every section, zero errors/warnings, leftover QA findings.
- Then: merge all into main, release notes, build, verify /v1/app/latest, full QA sweep (every screen both sides, dark/light, A17 + small phone; workflow qa-sweep.yml).
- If any of these branches never reached GitHub, redo that item from the description above.

## 8. Open items / known gaps
- 17 Iranian dish photos missing (no exact-dish free photo found).
- Not tested on a real phone: voice naturalness, karaoke lag, updater install flow, real Gemini answers, 7-hour soak on the phone.
- Remaining heuristic QA findings in ci/qa-*/findings.json (low-contrast locked «تمرین ۳», theme «عادی» chip dead, duplicate settings icon).
- Mecari models: app pins models-20261223; models-20261226 (better readings) exists - not updated.
- Android perf budget file (tools/perf/budget_android.json) never written; openSUSE desktop smoke failed (mirror).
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
30. IN FLIGHT - Copy/reuse Sentence DNA in other sections (my sentence, normal translator, lessons) (12-31 «دی ان ای جمله رو کپی کن و تو بخش های مختلف... استفاده کن»). wip/dna-1231.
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
53. IN FLIGHT - Persian voice truly natural, not robotic; sounds Afghan / unclear; put a proper Iranian voice (12-29 «واقعا درستش کن یعنی رباتی هم نشه»; 12-31 «اینایی که میدی افغانین»). Sentence-level natural voice done (bf72953) but user still unhappy; wip/fa-voice-1231.
54. DONE - ja side: Persian voices first, then Japanese (12-29 «ایکون های صدای ایرانی اول بیاد بالا»). 7737fb0.
55. DONE - Control audio everywhere (12-29 «این صدا رو همه جا بشه کنترل کرد»). Global mini-player (app-rest).
56. DONE - Change voice mode/style from there (12-29 «بشه حالت صدا را تغییر داد»). Mini-player styles.
57. PARTIAL - Highlight the words being read in conversation; highlight lags (12-29 «کلمات زیرش معلوم نمیشن», «عقب می افته»). Karaoke synced to audio position + Edge word timings (36ed925, 1.7.6). Lag untested on phone.
58. DONE - Downloaded items must be usable immediately (12-29 «این چیز هایی که دانلود میکنم... استفاده نتونستم»). 6da20b4.
59. IN FLIGHT - AI voice slow and choppy (12-31 «صوت هوش مصنوعی کنده و تیکه تیکه»). wip/ai-tab-1231 gapless playback.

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
69. PARTIAL - First launch asks (in Japanese, English, Persian) which direction; changeable later in Settings or Reports (12-26 «برای اول کار کاربر انتخاب کنه... تو قسمت تنظیمات یا گزارش تغییرش بده»). First-run picker + Settings «زبان من» done; no link from the Reports screen (grep: none).
70. DONE - Accurate Finglish romanization for Persian (سلام = salam), uncensored (12-26). RomanText, Finglish from sources.
71. DONE - Theme splash/onboarding look only on first run, keep theme everywhere (12-26 «تم... فقط بار اول برای کاربر»). Existing first-run splash/theme.
72. DONE - Separate drawers: fa and ja must not be mixed in one screen; only Settings links them (12-27 «میخوام کشو هاش جدا باشه»). AppSide split (merge/integrate).
73. DECIDED - Persian buttons on the ja side become Japanese (12-29 «دکمه های فارسی تو بخش ژاپنی ژاپنی بشن؟ نمیفهمم»). Decided by separate-sides rule; ja-side strings Japanese.
74. DONE - What was done for Japanese users learning Persian? (12-27 question) Answered; ja-side preps 11, grammar 19, taarof drill.
75. DONE - Persian course complete from absolute beginner? (12-29 «فارسیش کامله از مبتدی مبتدی؟»). fa course A1-C2, 103 lessons.

### F. Literature, slang, proverbs, kinaye
76. DONE - Youth/school/internet slang section «اصطلاحات» (12-26). wip/slang merged; ja + fa.
77. PARTIAL - Literature section «ادبی» both languages: proverbs and kinaye, common and rare, uncensored, with audio, meaning, romaji, usage rules, attractive animations (12-26 «ضرب المثل و کنایه های بسیار... به همراه اموزش قواعد انها... با انیمیشن های جذاب»). Proverbs/kinaye sections with meaning, readings, audio, AI explain button exist; no separate «ادبی» tab, no rules lessons per proverb, animations basic.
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
90. PARTIAL - Clear, correct photo for every recipe (12-29). fa 208/208; ja 120/182 (17 Iranian dish photos and new ones missing). IN FLIGHT (content-1231).
91. DONE - Where are manners, culture, sweets, cooking? -> top tiles (12-29 «کجان»). Academy top tiles.
92. DONE - Separate laws / culture bridge / encyclopedia; encyclopedia far bigger (12-29 «جدا شون کن... دانشنامه رو فوق العاده بیشتر»). Separated; 688 articles. More (1000+) IN FLIGHT.
93. IN FLIGHT - More lesson stages, articles, laws (12-31 «مراحل اموزشش و مقالات و قانون... زیادش کن»). wip/content-1231.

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
110. PARTIAL - AI answers dry; add animation; bring Japanese/Persian sounds; be creative; in-chat buttons (theme, server...) on request (12-29 «چرا انقدر خشک و خالی جواب میده انیمیشن بزار»). Warmer replies, quizzes, audio chips, allow-listed settings buttons, chat history done; user says still no animation and slow -> IN FLIGHT.
111. IN FLIGHT - AI tab has no animation and is slow (12-31 «هوش مصنوعی انیمیشن نداره کنده»). wip/ai-tab-1231 (streaming + motion).
112. IN FLIGHT - Memory for the AI (12-31 «برای هوش مصنوعی حافظه بزار»). wip/ai-tab-1231 (local, editable, on/off).
113. DONE - AI covers cooking when a dish is missing (12-29). 1.7.2.

### J. Performance, quality, bugs
114. PARTIAL - Zero lag, even after ~7 hours a day; Android <=6, 6-12, 12+ tiers (12-27 «بدون لگ اجرا بشن بعد مدت ها کار... حدود ۷ ساعت»). Audit (device tiers, memory guard), soak 5000 turns, perf fixes; Android <=6 impossible; no real 7-hour phone test; app-wide polish IN FLIGHT.
115. PARTIAL - Lag to zero in every section on every platform (12-27 «میزان لگ رو... به صفر برسون»). Perf tour CI; Android budget file never written. IN FLIGHT (polish-1231).
116. DONE - Find and fix Persian and Japanese bugs/lag (12-27 «ایرادات و لگ های زبانات... به صفر برسونش»). wip/audit-1227 merged.
117. PARTIAL - Fix all general bugs the user showed (screenshots 12-28, 12-29) and ones he did not see (12-29 «رفع باگ های کلی»). QA sweep (every route both sides, 32 jobs) + fixes merged (build 35); some heuristic findings left.
118. DONE - Check the app yourself and fix new problems (12-25 «یه چکی هم خودت روش بزن»; 12-29 «خودت ایرادات رو چک کن»). QA sweep 12-30.
119. IN FLIGHT - 0% errors, everything precise (12-27 «احتمال خطا نده ۰ درصد»; 12-31 «خطا۰درصد»). wip/polish-1231 (zero analyzer warnings) + final QA sweep.
120. IN FLIGHT - Do everything discussed, precise, high-quality smooth animations, no lag (12-31 «هر چی صحبت کردیم رو انجام بده دقیق با انیمیشن های عالی»). wip/polish-1231.
121. PARTIAL - Notifications for all sections (12-29 «قابلیت اعلان ها... برای تمامی قسمت ها»; 12-31 again). Daily lesson, review, word/proverb of the day, new content, update done; "every section" IN FLIGHT (polish-1231).
122. PARTIAL - Precise, clear, uncensored, transparent everywhere, both languages, all themes (repeated 12-27 to 12-31). Ongoing rule; checked by QA sweep dark/light.

### K. Later / meta requests
123. NOT DONE - First-run tutorial explaining what each section is for, lag-free, in theme (12-26 «اول کار به شخص اموزش بده بدون لگ هر کدوم از اون ها به چه دردی میخورن»). Not built (no onboarding tour in code).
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

## 11. Things promised but not done (do these next, after the 12-31 branches land)
1. Musical translation mode (item 31): ja<->fa, keep register (colloquial stays colloquial), rhythm from the user's text (syllable/mora count per line), keep repeated/emphatic words (fidelity check), rhythm-timed audio playback both directions, attractive animation. Optional: user hums/records for tempo. Promised 12-26, never built.
2. Literature tab «ادبی» proper (item 77): one place for proverbs/kinaye/idioms (ことわざ, 慣用句, 四字熟語 / ضرب‌المثل, کنایه) with usage-rule lessons and animations, both sides. Data exists; the dedicated section and rules lessons do not.
3. First-run onboarding tutorial (item 123): short, lag-free, themed tour of what each section does, both sides.
4. Tutorial videos fa + ja (item 124): APPROVED by the user 12-31 01:28 - make them once the app is complete (emulator screen recordings + narration with an Iranian Persian voice and a Japanese voice), keep in the plan.
5. Persian voice the user accepts as truly Iranian and natural (item 53): if wip/fa-voice-1231 does not satisfy him, try tiny-ava (Mana voice) offline and send him samples before shipping.
6. AI tab animation, streaming, gapless voice, memory (items 110-112) - in flight; verify on build.
7. Sentence DNA reuse across sections (item 30) - in flight.
8. Missing photos: 17 Iranian dishes + new ja-side recipes without photos (item 90).
9. Persian slang to 900 (item 79, now 671) and the user's unsourced examples (item 81) - only if a real source is found.
10. Dialects with no source yet: Isfahani, Luri, Kermani (item 101).
11. Remedial AI mini-courses per weakness cause (item 97) - finish to the pasted spec.
12. Notifications truly in every section (item 121) - in flight.
13. Zero lag proof: Android perf budget file, a long soak on a real or emulated low-end phone (items 114-115).
14. Real-phone confirmation by the user of: updater install, voice naturalness, karaoke sync, Gemini answers.
15. Mecari models-20261226 update (better readings).
16. Servers/sign-in/audio-download flow - wait for the user's instructions (item 125).
17. Add a link from the Reports screen to change the side (item 69); today only first-run + Settings.
