# Crimson Noir — Encyclopedia pack schema (ency.json) — v2 (2026-12-29, cn-voice-fix agent)

File: `app/assets/content/ency.json` (bundled) and the server pack `GET /v1/packs/ency` (same JSON; merged by `id`,
«جدید / 新» badge from `_new` / `updated`). ONE file serves BOTH sides: every user-facing text has a Persian field
(`*_fa`, shown on the Persian-speaker side) and a Japanese field (`*_ja`, may use ruby markup `漢字《かな》`, shown on the
Japanese-speaker side). v2 is a strict SUPERSET of v1: every v1 field keeps its meaning, so the current app keeps working.

## Top level
```json
{
  "version": 2,                       // int, bump on every data change
  "updated": "2026-12-29",            // ISO date
  "sources": [ {"title": "...", "url": "https://..."} ],   // pack-level sources (optional)
  "cats": [ {"id": "food", "fa": "غذاها", "ja": "料理《りょうり》", "icon": "restaurant", "parent": null} ],
  "belief_kinds": [ {"id": "religious", "fa": "دینی", "ja": "宗教《しゅうきょう》"} ],
  "evidence": [ {"id": "unproven", "fa": "اثبات نشده", "ja": "証明《しょうめい》されていない"} ],
  "items": [ /* articles, see below */ ]
}
```
- `cats[].id`: lowercase slug, unique. Existing ids: food, …(keep them). New ones allowed (e.g. `medicine`, `festival`,
  `history`, `place`, `person`, `art`, `religion`, `daily-life`, `nature`). `icon` = a Material icon name (optional).
  `parent` = another cat id for sub-categories (optional, one level deep).

## Article (items[])
Required (v1): `id` (slug, unique, never reused), `cat` (a cats id), `name_fa`, `name_ja`, `fa`, `ja` (short summary,
1–3 sentences), `sources` (≥1 `{title, url}` — every fact must come from a listed source), `updated`.
Optional v1: `origin` (`ir` | `jp` | `both`), `era`, `freq`, `r` (Latin reading of the name: Finglish for Persian
names, Hepburn romaji for Japanese — ONLY from a source or the app's own reading data, never guessed), `hist_fa`,
`hist_ja`, `beliefs[]` (`{kind, fa, ja, evidence}` — folk/religious beliefs, always with an evidence label).

New in v2 (all optional):
```json
{
  "tags": ["stew", "nowruz"],                     // free slugs for search/related
  "name_kana": "ゴルメ・サブズィー",               // Japanese reading of name_ja when it has kanji (from source)
  "name_orig": "قورمه‌سبزی",                       // the name in its own script if different from name_fa/name_ja
  "sections": [                                    // the article body, in order
    {"id": "how", "title_fa": "طرز تهیه", "title_ja": "作《つく》り方《かた》",
     "fa": "متن بخش (چند پاراگراف، \n\n بین پاراگراف‌ها)", "ja": "…",
     "src": [0, 1]}                                 // indexes into this item's sources[] backing the section
  ],
  "images": [                                      // only real files with a free licence, never generated
    {"file": "ency/ghormeh.webp",                   // bundled path under app/assets/ (≤120 KB webp, ≤1024 px)
     "url": "https://upload.wikimedia.org/...",     // or a remote https url (shown only online)
     "caption_fa": "…", "caption_ja": "…",
     "author": "…", "license": "CC BY-SA 4.0", "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
     "source_url": "https://commons.wikimedia.org/wiki/File:..."}
  ],
  "terms": [                                       // words to hear (play button speaks them with the app's voices)
    {"t": "قورمه‌سبزی", "lang": "fa", "r": "ghormeh sabzi", "m_fa": "…", "m_ja": "…"},
    {"t": "味噌", "lang": "ja", "k": "みそ", "r": "miso", "m_fa": "…", "m_ja": "…"}
  ],
  "related": ["fesenjan", "kashk"],                 // other item ids (must exist)
  "links": [ {"route": "/learn/cooking", "fa": "دستور پخت", "ja": "レシピ"} ],   // in-app routes (optional)
  "age": 0                                         // 0 = everyone, 14 or 18 = age-gated like the course
}
```
Rules: no machine translation (fa/ja texts written from the sources), no invented facts, no censorship of content;
readings (`r`, `k`, `name_kana`) only from a source or the app's reading data; every image needs author + licence +
source_url; `related` ids must exist; keep keys in this order and the file UTF-8, 2-space or compact JSON (do not
reformat other packs). Validation the app does: unknown keys are ignored; a missing optional key just hides that part.
