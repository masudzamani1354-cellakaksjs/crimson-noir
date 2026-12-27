# Persian glosses of the common JMdict words («معنی فارسی واژه‌نامه»)

The dictionary shows Persian first for every common word: one Persian line per JMdict sense, a **machine
translation** of JMdict's English glosses, labelled «ترجمه‌ی ماشینی» in the app. English stays next to it
(Settings → واژه‌نامه can hide it; a word without Persian always shows English).

## What is covered

- Every JMdict entry with a priority tag on any form (`news1 ichi1 spec1 spec2 gai1 nf01–nf24`) plus every JLPT
  N5–N1 word of the lists in `build_assets.sh`: **23,231 entries, ~38,770 senses** (JMdict of 2026-12).
- Ordered N5 → N1, then by frequency, so a quota-limited run translates the most useful words first.
- Other entries: the entry page asks the server for the AI Persian meaning once, automatically, when online
  (`POST /v1/dictionary/explain`), caches it, and the list shows it from then on.

## How it is made (no key in CI)

- `tools/dict_fa/select_entries.py` picks the entries; `translate.py` sends 60 entries per request to the Worker's
  `POST /v1/dictionary/batch`; `merge.py` validates and merges. Workflow: `.github/workflows/dict-fa.yml`
  (daily 08:20 UTC after the free-tier reset, `workflow_dispatch`, or push to `dictfa-run/**`).
- The Worker holds the Gemini key and runs the text cascade gemini-3.1-flash-lite → gemini-3.5-flash-lite →
  gemma-4-26b-a4b-it → gemma-4-31b-it. The workflow authenticates with a GitHub Actions OIDC token (audience
  `crimson-noir-dict-fa`), which the Worker accepts only from this repository's `dict-fa.yml` and only on that route
  (`backend/src/gh_oidc.ts`). No secret, no key in the repository or the logs.
- Rules in the prompt (`backend/src/prompts.ts`, `buildDictBatchPrompt`): exactly one Persian line per sense, same
  order; every English gloss gets an equivalent; part of speech kept (verbs as infinitives …); natural Persian;
  vulgar / sexual / crude senses translated plainly, never censored; nothing invented.
- Validation (Worker and again in `merge.py` / `build_dict.py`): sense count equal, no empty line, Persian letters
  present, no Latin word unless it is in that sense's English (CD, DNA …). Rejected entries are retried later.
- Resumable: the current set is `dict_fa-latest.jsonl.gz` in release `dict-fa-data`; each run translates what is
  missing (or whose English changed: rows carry a hash of the English senses) and publishes
  `dict_fa-r<run>.jsonl.gz`. A run stopped by the daily quota keeps what it got.

## How it gets into the app

`data/dict_fa.lock.json` pins one asset by name and sha256. `build_assets.sh` downloads it (with `gh` and the
workflow token, the repo is private), checks the sha256, and `build_dict.py` writes `sense.gloss_fa` plus the
`fa_gloss` search table (Persian normalised like the app's `normalizePersian`) into `dict.sqlite.gz`. A run of
`dict-fa.yml` on `main` commits the new lock with `[skip ci]`; the next APK build picks it up.

License: derived from JMdict (EDRDG), CC BY-SA 4.0.
