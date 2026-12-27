# «اصطلاحات» — slang packs (both directions)

Built by `tools/slang/build_slang.py` into `app/assets/content/slang_ja.json` and `slang_fa.json`
(bundled) and published to the backend KV (`pack:slang-ja`, `pack:slang-fa` + `packmeta:*`) with
`tools/slang/upload_packs.sh`; the app installs a newer server version only when its SHA-256 and
validation pass (`app/lib/features/slang/slang_store.dart`).

## Japanese slang for Persian speakers (`ja_entries.tsv`)
* Every entry is a **JMdict** (EDRDG, CC BY-SA 4.0) entry + sense whose sense carries a slang-type tag
  (`sl`, `net-sl`, `m-sl`, `col`, `vulg`, `derog`, `X`) or a dialect tag (`ksb`, `osb`, `hob`, `kyu`, `ktb`, …).
  Membership in public lists is recorded as extra sources (ja.wiktionary 俗語 / インターネットスラング /
  2ちゃんねる / 卑語 categories; ja.wikipedia 若者言葉 and ギャル語 articles, 日本の俗語 and
  インターネットスラング categories; en.wiktionary Japanese slang / internet slang / vulgarities /
  derogatory / offensive / colloquialisms categories) — snapshot in `sources/ja_lists.json`.
* Reading = JMdict reading that applies to the headword (re_restr / stagr), and for kanji headwords it must
  also be a JmdictFurigana alignment (2 spellings JmdictFurigana does not cover are marked as such).
  Romaji = `data/hepburn.py` with JmdictFurigana morpheme boundaries (same as the dictionary).
* Persian meaning, register and examples: written for Crimson Noir from the JMdict English sense.
  Examples are the Tatoeba sentence JMdict links to that sense (`tatoeba:<id>`, CC BY 2.0 FR) or written
  for the app (`editor`).
* Not included on purpose: ethnic / religious / caste slurs (毛唐, 三国人, 露助, 四つ …), and one JMdict
  sexual term involving a parent and child (親子丼 sense 2). Everything else is uncensored.

## Persian slang for Japanese learners (`fa_entries.tsv`)
* Headwords are en.wiktionary pages in Persian slang / vulgarities / derogatory / offensive /
  colloquialisms / informal categories (snapshot of the used pages in `sources/fa_wiktionary.json`);
  Iranian (not Dari-only) usage. Ethnic / religious slurs and political nicknames left out.
* Finglish: plain Latin (سلام = salam); `finglish_basis` = `wiktionary` when it equals the page's own
  transliteration, `editor` = Tehrani spoken form.
* Japanese explanation and examples (fa + ja): written for Crimson Noir.

## Age rule
Youth / school entries never carry a sexual register and are voiced with the cheerful real VOICEVOX style
(slot f_young + happy, 九州そら あまあま); adult (sexual) entries only with the neutral voice of an official
adult speaker (m_adult, 青山龍星). Enforced by the build script, `validatePack` and `test/slang_pack_test.dart`.

## «کنایه» (idioms) and «ضرب‌المثل» (proverbs) — both sides (2026-12-28)
Built by the same script (`tools/slang/build_sections.py`, called from `build_slang.py`) into
`app/assets/content/{kinaye,proverb}_{ja,fa}.json` — one pack per section and side, uploaded with the slang packs.
* `kinaye_ja.tsv` / `proverb_ja.tsv`: Japanese 慣用句 / 婉曲表現 / ことわざ / 四字熟語. Each row is a JMdict entry + sense that
  JMdict tags `id` / `euph` / `proverb` / `yoji` (or that is listed in ja.wiktionary カテゴリ:日本語_慣用句 / ことわざ /
  婉曲表現 or en.wiktionary Japanese idioms / proverbs / yojijukugo / euphemisms — snapshot in `sources/ja_lists.json`).
  Reading, romaji and furigana exactly as the slang pack. `literal` = word-for-word meaning in Persian, `meaning` =
  real meaning in plain Persian, example = Tatoeba (via JMdict) or written for the app. `equiv` = a Persian proverb /
  idiom that is attested in `sources/fa_wikiquote.json` (fa.wikiquote «ضرب‌المثل‌های فارسی», revision snapshot) or is
  an en.wiktionary Persian idiom/proverb page; `-` = we state there is no real equivalent; empty = not given.
* `kinaye_fa.tsv` / `proverb_fa.tsv`: Persian کنایه / ضرب‌المثل. The headword must be found in its source
  (`wq` = contained in a line of the fa.wikiquote snapshot; `enwikt`; `fawikt` = `sources/fa_fawiktionary.json`).
  `literal` / `meaning` / example translation in plain Japanese (furigana added by the build, verified only).
  `equiv` = `jm:<seq>`: a JMdict entry tagged as idiom/proverb/yojijukugo (or listed in an idiom/proverb category);
  its text and reading come from JMdict, never typed by hand.
* Not used: Dehkhoda / Najafi «فرهنگ فارسی عامیانه» (copyrighted, not openly accessible) — no text copied from them.
* Excluded as before: ethnic / religious slurs; Iranian political nicknames (also kept out of slang-fa); sexual terms
  involving minors or a parent and child (JMdict 親子丼 sense 2, 円光, メスガキ).
