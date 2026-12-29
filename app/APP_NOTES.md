# Crimson Noir app: lead-engineer notes

## Layout (lead-owned)
- `lib/main.dart`: system UI, font licenses, `AppServices.init()`, romaji warm-up, `runApp`.
- `lib/app/`: `theme.dart` (the `CN` palette with exactly the 5 brand colors + `CNTheme.dark()`), `router.dart` (go_router + `StatefulShellRoute` with 5 tabs), `shell.dart` (floating animated bottom nav, queue badge, snackbar when a queued translation completes), `splash_screen.dart` (crimson brush-stroke reveal), `app.dart` (fa locale, RTL).
- `lib/core/api/`: `api_client.dart` (Dio; connect 15 s, receive 60 s, or 120–300 s for long texts; retry with exponential backoff + jitter for transient kinds; `X-CN-Token`), `api_errors.dart` (`ApiErrorKind` with Persian title, reason and fix; `classifyDioError`, `classifyResponse`).
- `lib/core/connectivity/connectivity_service.dart`: device interfaces (connectivity_plus) plus `/v1/ping` reachability; `onBackOnline` stream.
- `lib/core/offline_queue.dart`: persistent SQLite queue that auto-resumes on `onBackOnline`.
- `lib/core/storage/`: `app_database.dart` (history/favorites, pending_queue, analysis_cache, error_log), `settings_store.dart` (prefs + token in flutter_secure_storage + drafts).
- `lib/core/widgets/`: `ja_text.dart` (JaText/RomajiText/JaWithRomaji/FaText, sentence and paragraph splitters, `RomajiMemo`), `cn_widgets.dart` (CopyButton, CollapsibleSection, PulseButton, Skeleton shimmer, NetIndicator, ErrorPanel, GoldNote, WarnNote, PressableCard, `stagger()`), `ink_background.dart`.
- `lib/features/{home,translator,translation_details,manga,history,favorites,reports,settings}`.

## Routes
`/splash`, `/` (home), `/translator`, `/translator/details/:id`, `/academy` (hub), `/academy/hiragana|katakana|kanji`, `/academy/practice?char=X`, `/dictionary`, `/history`, `/history/item/:id`, and full-screen routes `/manga`, `/favorites`, `/favorites/item/:id`, `/vocabulary`, `/reports`, `/settings`.

## What the lead code expects from academy/romaji (academy-data-dev)
- `features/dictionary/dictionary_screen.dart` → `DictionaryScreen()` (const, no args). It is a shell tab, so leave about 110 px of bottom padding for the floating nav bar.
- `features/vocabulary/vocabulary_screen.dart` → `VocabularyScreen()` (const). This is a full-screen route.
- `features/academy/academy_screen.dart` → `AcademyScreen({required String script})` with 'hiragana' | 'katakana' | 'kanji'.
- `features/academy/stroke_practice_screen.dart` → `StrokePracticeScreen({String? character})`.
- `romaji/romaji_engine.dart` → `RomajiEngine.instance.convert(String) → Future<RomajiResult>`, `RomajiEngine.instance.warmUp() → Future<void>`; `RomajiResult{String romaji; List<RomajiToken> tokens; bool hasUncertain}`; `RomajiToken{String surface; String? reading; String romaji; bool uncertain}`. Whitespace tokens (surface.trim() empty) are skipped except for newlines. Uncertain tokens are shown as the original surface in crimson.
- Shared services: `AppServices.I.api.explainWord(word, reading:, entry:)`, `AppServices.I.db`, `Haptics.*`, and the widgets above (JaText, RomajiText, CopyButton, CollapsibleSection, GoldNote, `stagger`).

## Tests
`test/api_error_classification_test.dart`, `test/offline_queue_test.dart`, `test/translator_screen_test.dart`, `test/screens_smoke_test.dart` (shared fakes in `test/helpers.dart`).
In this sandbox, run them with `NO_PROXY=127.0.0.1,localhost` set, or the test harness's local websocket is blocked.

## 2026-12-20 fixes (offline dictionary, stroke practice, bottom insets)
- Bottom insets: every scrollable page pads with `cnPagePadding(context)` / `cnBottomInset(context)` (cn_widgets.dart) =
  system bar (`viewPadding.bottom`, read from the View) + floating nav bar (`kFloatingNavHeight`, only under
  `FloatingNavScope`, which AppShell puts around the tabs) + 16. Bottom sheets: `useRootNavigator: true`
  (so they sit above the floating nav bar), `useSafeArea: true`, bottom padding `sheetBottomInset(context)`.
  Test: test/bottom_insets_test.dart (48 dp system bar, every tab).
- Dictionary offline: Persian queries search locally first (kanji `meanings_fa`, cached AI meanings in
  `fa_cache`, cached reading glosses); the AI equivalent search is an optional button / Enter, with a 20 s
  timeout and a one-line Persian notice on failure. The entry page asks for the AI Persian meaning only when
  the server is reachable (NetLevel.online). `DictDb.open()` re-extracts a broken dict file.
  Test: test/dictionary_offline_test.dart (throwing API, device offline, real first-run unpack).
- Stroke practice: `PracticeCanvas` reads raw pointers (Listener) and claims the gesture arena
  (EagerGestureRecognizer), so the ListView cannot steal vertical strokes; live ink repaints on every move.
  Scoring uses DTW with generous thresholds (`StrokeTolerance`). Controls sit right under the canvas (52 dp).
  Tests: test/practice_canvas_test.dart, test/stroke_tolerance_test.dart.

## 2026-12-22 UI polish (branch fix/ui-polish)
- Colours: only `CN.*` tokens (theme.dart). Text tiers `pearl` / `pearlDim` (0.62) / `pearlFaint` (0.55, was 0.38) all
  ≥ 4.5:1 on Obsidian, Graphite and graphiteHigh; `pearlDisabled` (0.38) only for disabled controls. Small crimson
  TEXT on Graphite uses `CN.crimsonText` (crimson lifted 12% toward pearl, 5.0:1); icons/fills keep `CN.crimson`.
  Extra sanctioned colours: `CN.audio` (turquoise speaker) and `CN.salmon` (the «کپی بخش» button). Pearl on the
  crimson button is 3.1:1 — passes for bold labels / UI components (3:1), not 4.5. The full ColorScheme is filled
  (no Material purple fallbacks, surfaceTint transparent) and every component theme is set (checkbox, radio,
  slider, switch, chips, menus, tabs, nav bars, dialogs, sheets, snackbars, progress, selection, scrollbar).
  Guard: test/theme_colors_test.dart (source scan, ColorScheme scan, per-screen paint scan, WCAG pairs).
- Motion: `MotionGate` / `.stagger()` / `.loop()` (cn_widgets.dart) switch animation off under
  `MediaQuery.disableAnimations`; loops sit in a RepaintBoundary. `CNLoader` (three ink drops crimson→gold→pearl)
  replaces plain spinners. `cnPageTransition` (theme.dart) is the one page motion for go_router pages, cnRoute and
  MaterialPageRoute. Floating nav: a gliding crimson pill + dot (`_NavIndicator`). Translation text reveals with
  `InkReveal` (mask sweeping in reading direction). Stroke check: spring + gold sheen + spark burst on pass, shake on
  fail. Tests must pump frames (never pumpAndSettle) on screens with loops (ink background, pulse button, loader).
- Copy: `features/translation_details/copy_export.dart` — «کپی کل» (pearl) and «کپی بخش» (salmon) on every
  TranslationResultView (translator, details, history/favorites, manga). Parts: Japanese, Persian, romaji,
  grammar (chunk notes + cached word analysis), variants (literal + cached alternatives); last choice kept in
  prefs `copy_parts_all` / `copy_parts_section`. Lines start with RLM (Persian) or LRM (Japanese/romaji).
  Sentence segments: Japanese sentences per chunk; Persian split 1:1 when the counts match, else the chunk's
  Persian is copied once, labelled «ترجمهٔ کل بند». Tests: test/copy_export_test.dart.
- Screenshots: `CN_SCREENSHOTS=1 CN_SHOTS_DIR=… CN_SHOTS_PREFIX=after_ flutter test test/ui_shots_test.dart`.

## Themes (2026-12-22, THEMES_SPEC.md at the repo root)
- Engine: `lib/app/themes/` — `theme_tokens.dart` (`ThemePalette` = id, English `name` (shown, LTR), `nameFa`,
  `category` عادی/ویژه/مینیمال, `light` + `dark` `ThemeTokens`, optional `spectrum`; `ThemeTokens.from(...)` derives
  textSecondary (~70%, raised for 4.5:1), textFaint, border (textPrimary 14% into background), surfaceHigh, AA
  buttonText / onSecondary / onAccent / onAudio / onCopyAll / onCopySection, primaryText / secondaryText / accentText
  (lifted toward textPrimary for small text), error / success / warning, audio, copyAll, copySection, gradient,
  logoMark / logoOutline), `crimson_noir.dart` (default «Crimson Noir», dark = original brand, light = paper variant),
  `palettes_spec.dart` (the 17 spec themes, generated from THEMES_SPEC.md), `registry.dart` (`cnThemes`, `themeById`),
  `theme_controller.dart` (`ThemeController.I`: palette, dark, hasSelectedTheme; prefs `theme_id`, `theme_dark`,
  `hasSelectedTheme`; restored in main() before runApp).
- ADD A THEME: write a `ThemePalette` (copy crimson_noir.dart, or add a line to THEMES_SPEC.md §2 and regenerate),
  give it a unique id, English name, category and six base colours per mode (optional overrides: audio, copyAll,
  copySection, error, logoMark), add it to `cnThemes`. The AA tests (test/theme_colors_test.dart) run over every
  registered theme × mode automatically.
- Widgets read ONLY `CN.*` getters (theme.dart): bg, surface, surfaceHigh, line, border, primary, secondary, accent,
  onPrimary, onSecondary, onAccent, primaryText, secondaryText, accentText, text, textDim, textFaint, textDisabled,
  success, warning, error, errorText, candidate, audio, onAudio, copyAll, onCopyAll, copySection, onCopySection,
  logoMark, logoOutline, gradient, spectrum, `CN.on(color)`. The const `CN.crimson/obsidian/graphite/gold/pearl` remain
  ONLY for lib/audio/** (voice work) and must not be used elsewhere (the source-scan test fails on them).
- Hot-swap: CrimsonNoirApp listens to ThemeController, rebuilds ThemeData (themeAnimationDuration 300 ms) and marks
  every element dirty (all open pages update, state kept); `ThemeSwapFade` cross-fades a snapshot of the last frame
  (300 ms; off under reduced motion). System bars follow the theme.
- First launch: splash → `/theme-setup` (ThemeSetupScreen) until «شروع»; Settings → «ظاهر و تم» → `/appearance`.
  Both use `ThemePickerPanel` (live preview, dark switch, category tabs, cards). Splash and `CNLogo` paint the CN1
  logo from logoMark / logoOutline / bg (Rainbow: spectrum fill).

## 2026-12-25 feedback (branch fix/feedback-1225)
- Voice: ONE app-bar speaker icon (`VoiceMenuButton`, audio/widgets/voice_picker.dart) on every audio screen
  (translator, details, manga, dictionary entry, grammar, dialogues, phrasebook, conversation, «جمله‌ی خودم», Academy);
  no per-screen voice controls. Downloaded VOICEVOX models are listed speaker × style (VoiceModels) and the choice is
  app-wide (`VoicePrefs.packVoice`). The idol slot is 冥鳴ひまり (1.vvm) and has no bundled clips: 230 preview clips.
  Tests: test/voice_picker_test.dart, test/voice_section_test.dart.
- Academy tab (features/home/academy_hub_screen.dart): «نوشتن» + «زبان و شنیدن» (grammar, dialogues, phrasebook,
  «جمله‌ی خودم»), counts and a sample clip read from assets/content. Test: test/academy_hub_test.dart.
- Conversation: chat by default; the upside-down Japanese half is its own toggle (prefs `conv.flip`, off by default;
  layout in `conv.split`); message entrance / cross-fade / waiting bubble, all off under reduced motion.
  Test: test/conversation_motion_test.dart.
- «جمله‌ی خودم» (features/voice/custom_practice_screen.dart + pronunciation.dart): /v1/converse → /v1/analyze grammar
  (classes from the romaji engine's POS), pitch accent + devoicing from the on-device VOICEVOX AudioQuery
  (`VoicevoxDevice.audioQuery`; notice when the engine/model is missing), reading rules from engine tokens, practice
  (phone recognizer score, word order). Test: test/my_sentence_test.dart.
- Sandbox: tests leave /tmp/cn_* temp dirs (≈69 MB each); delete them when the disk fills ("Dart compiler exited").

## «مکالمه» without limits (2026-12-27, wip/converse-unlimited)
- Storage: features/voice/conversation_store.dart — tables conv_session / conv_turn / conv_cache created on first use in the
  app database (no schema version bump). Sessions: new / open saved / clear / delete from the ⋮ menu; the last one resumes.
- Screen: reversed ListView.builder over a TurnWindow (cap 240 turns in memory, 60 per page; older/newer pages load on scroll).
- Memory: buildConvContext() sends the last 8 turns verbatim + `summary`; when ≥ 6 turns fell out of the recent window
  unsummarized it sends `summary_update` (≤ 24 turns) and stores the model's new summary (backend 1.2.4). Turns still
  waiting are sent as short lines, so nothing is silently dropped.
- Long input: text → ≤ 1000-char sentence pieces; Gemini-fallback recordings → ≤ 50 s WAV pieces cut at the quietest
  moment (20-minute safety cap per recording). Pieces go one after another into ONE message («بخش ۲ از ۵»).
- Quota: identical request → phone cache (500 rows); on quota/offline the earlier translation of the same words is used
  with a note; all models out → quotaNoticeFa() with reset time (server reset_at or next Pacific midnight), retry and
  offline dictionary buttons. UI says plainly that online translation depends on the free daily quota.
- Voice: VoiceService.freeOnlyScope while the screen is open → no automatic Gemini TTS fallback (Edge / VOICEVOX /
  clips / phone voice); Persian lines get FaSpeakButton (Edge, Piper offline).
- Tests: test/conversation_unlimited_test.dart (5000-turn SQLite soak, paging, resume, memory folds, splitting, quota, cache).

## AI helper voice + pronunciation lab (2026-12-29, wip/ai-voice)
- Read aloud (features/assistant/assistant_voice*.dart): every AI answer has a speaker button (play/pause/stop) and an
  optional auto-read toggle (AppBar, saved per side). The answer is cut into sentences of ONE language each:
  Japanese → the Japanese engine (VoiceService: Edge/VOICEVOX/the user's chosen voice, Mecari readings), Persian → the
  Persian engine (Edge Dilara/Farid, offline Piper, Gemini only when the user picked it). One engine per utterance.
  Furigana 漢字《かな》 becomes the spoken reading only where it matched the dictionary; otherwise the kanji goes to the
  engine. Neutral styles only (downloaded voice → same speaker's ノーマル/ふつう style, else the slot's neutral style;
  Persian emotion 'neutral', so the Gemini emotion layer is never switched on by the helper). The sentence being read is
  highlighted, with the engine's name.
- Mic (assistant-mic): the phone's own recognizer (speech_to_text: Android SpeechRecognizer, Windows speech if the
  language pack is installed; Linux has none → the existing honest hint). The words land in the box to edit; nothing
  is sent by itself. Language chip FA/JA (chat default = own language, saved).
- Hands-free «گفتگوی صوتی» / 「声で会話」: listen (default = the language being learned) → send → read aloud → listen
  again; stops on «تمام»/「終わる」 or when nothing is heard. Memory = /v1/assistant's rolling summary.
- Pronunciation lab «بگو و مقایسه کن» / 「まねして言う」 (features/pronounce/): reference = on-device VOICEVOX (neutral,
  real mora timings) / Piper (fa); online voices are never measured. Sounds: recognizer text → moras (ja, via the
  reference's own moras or the dictionary reading) / letters (fa), edit-distance aligned. Length: MFCC + DTW vs the
  reference, per mora with the speaking speed removed (long vowels, っ, ん), fa per energy-dip part. Pitch: YIN F0,
  accent rises/falls from VOICEVOX accent phrases; devoiced vowels; fa stress = most prominent part. Scores per part
  + overall; replay reference (1.0 / 0.75) and the take. Android 13+ recognises the SAME recorded take
  (FileSpeech.kt, EXTRA_AUDIO_SOURCE); older phones/desktop: a second live take for the sounds part, said in the UI.
  Optional AI feedback → POST /v1/pron_feedback (server 1.7.0; Gemini text model with audio input), labelled AI.
- Tests: assistant_voice_test, pron_check_test (generated fixture recordings, real DSP), pron_lab_test (all fakes),
  ai_voice_shots_test (CN_SCREENSHOTS=1). Never real TTS/STT/Gemini in tests.
