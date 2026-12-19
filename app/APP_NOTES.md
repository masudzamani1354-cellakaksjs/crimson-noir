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
