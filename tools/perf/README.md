# Performance tour + budget (wip/perf, 2026-12-28)

## How it measures
- `app/integration_test/perf_tour_test.dart` (profile mode, `flutter drive`): runs the real `main()` and walks every
  screen: intro, home, tab switches, page transitions, translator typing (fa + ja) and result, conversation, dictionary
  open/search (romaji, Persian, kanji) + entry, academy hub, hiragana/katakana/kanji grids, kana + kanji stroke drawing,
  grammar / phrasebook / dialogues lists, settings, theme switches (4 palettes + dark/light), then every other
  parameter-free route the router knows (screens added later are measured automatically, named `screen <path>`).
- Per screen: engine FrameTiming build (UI thread) and raster times: avg, p50, p90, p99, worst, % frames over 16.7 ms,
  RSS. Start-up: Android `am start -W` (5 cold launches) + PSS; desktop `startup_probe.py` (when the window appears and
  when it first shows drawn content, sampled every ~100 ms, screenshots at fixed times).
- `.github/workflows/perf.yml`: Android emulator (API 34, x86_64, KVM, SwiftShader), Linux (Xvfb + llvmpipe), Windows
  (runner desktop). Results: job summary + branch `ci/perf-reports` (`runs/<time>-<run>-<label>/`).
- CI has no GPU: raster numbers are only comparable run-to-run on the same runner type, never "real device" numbers.

## Budget (ongoing)
- `budget.py`: the Android job fails when a screen's build p90 exceeds max(1.75 × budget, budget + 6 ms) and 16.7 ms.
- `budget_android.json` is written from a good run: `python3 tools/perf/budget.py perf-out/android.json tools/perf/budget_android.json --write`.
  Until it exists the check only prints a notice.

## Changes on this branch (code-level; NOT yet measured — see STATUS)
1. Theme switch: only the visible tree is rebuilt in the switch frame; hidden tabs (Offstage in the shell's
   IndexedStack) are rebuilt one per frame afterwards (app.dart `_rebuildLater`).
2. Intro: grain = 4 batched `drawRawPoints` calls, scanlines = one cached path (was ~260 circles + ~225 rects per
   frame); logo geometry starts loading in `main()` before the first frame.
3. Grammar (848 points) and phrasebook: `ListView.builder` (lazy), entrance stagger only on the first screenful.
4. Kana/kanji grids and dictionary results: entrance animation only on the first screenful (no animation per tile
   while flinging; tiles no longer pop in late).
5. Dictionary result tiles: saved-word ids and Persian glosses from memory (kept in step with every write) instead of
   a SQLite query + JSON decode per tile build.
6. Stroke practice: the live stroke is its own layer (ValueNotifier repaint); pointer moves no longer rebuild the
   canvas widget or repaint guide/template/finished strokes.
7. Translator: no rebuild on cursor/selection moves; the result widget instance is kept while typing.

## Known remaining / not addressed
- Synchronous SQLite (sqlite3 FFI) on the UI isolate for user_store / reading_resolver / entry detail queries
  (dictionary search itself already runs on a background isolate since audit-1227).
- SkSL warm-up: not available in current Flutter (Impeller on Android; desktop Skia compiles shaders on first use).
- Linux "empty first window": unverified; perf.yml's startup probe records the timeline (window shown / first content)
  to confirm whether it is CI software rendering (llvmpipe) or app start-up.
