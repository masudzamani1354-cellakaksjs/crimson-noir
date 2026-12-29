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
* Not used: Najafi «فرهنگ فارسی عامیانه» (copyrighted) — no text copied from it. (Dehkhoda «امثال و حکم» is public domain in
  Iran and is used since proverbs-5, see below.)
* Excluded as before: ethnic / religious slurs; Iranian political nicknames (also kept out of slang-fa); sexual terms
  involving minors or a parent and child (JMdict 親子丼 sense 2, 円光, メスガキ).

## slang-3 (2026-12-28): bigger packs, meanings written by hand from the source definition
* New rows come from `tools/slang/add_handwritten.py` (candidates: `tools/slang/select_candidates.py`, a full JMdict scan
  for the tags sl/net-sl/m-sl/col/vulg/X/derog/joc, id/euph, proverb/yoji, with the same reading check as the build).
* **No machine translation.** Every new meaning was written by hand in plain Persian (Japanese packs, from the JMdict
  English gloss of that entry + sense: `meaning_src = jmdict-gloss`) or plain Japanese (Persian packs, from the
  fa.wiktionary / en.wiktionary definition or the fa.wikiquote explanation of that phrase: `meaning_src = source-def`).
  Older rows keep `meaning_src = editor`.
* New rows carry no invented text: no literal meaning; an example only when JMdict links a Tatoeba sentence to the sense
  (Japanese only, `ex.fa` empty); Finglish only when en.wiktionary gives a transliteration (else empty). Schema 2 packs:
  `ex` may be null, `literal` / `finglish` may be empty for non-editor rows (`validatePack` enforces this).
* Persian sources added: `sources/fa_fawikt_lines.json` (the fa.wiktionary lines, with revision ids, each phrase is found
  in — «کنایه از …» and «(عامیانه)» definitions), `sources/fa_wikiquote_more.json` (explanation lines and captions of
  «ضرب‌المثل‌های فارسی», rev 193139), `sources/fa_wikiquote_kh.json` («ضرب‌المثل‌های خراسانی», regional).
  Lines of fa.wiktionary that cite Dehkhoda / Najafi were not used; ethnic / religious slurs and political nicknames
  stay out (also from the JMdict side: 毛唐, 夷, 米帝, 円光, 親子丼②).
* Persian packs could not reach 900 each with properly sourced meanings (open, licence-safe Persian sources with
  definitions are small): see packs_manifest.json for the real counts.

## proverbs-5 (2026-12-28): 2,000 Persian proverbs + 1,106 کنایه for the Japanese side, AI explanation button
* New rows come from `tools/slang/proverbs5.py` (raw downloads → committed snapshots → rows). Headword text always comes from
  a recorded source; nothing is typed by hand:
  * fa.wikiquote «ضرب‌المثل‌های فارسی» rev 193139 (incl. its `**` explanation lines and image captions), «ضرب‌المثل‌های خراسانی»
    rev 187694, «ضرب‌المثل‌های اصفهانی» (`sources/fa_wikiquote_isf.json`) — CC BY-SA 4.0. Pages in other languages (Mazandarani,
    Gilaki, Bahari Turkic, Kurdish, Dari «افغانی» …) were not used.
  * امیرقلی امینی، «هزار و یک سخن در امثال و نصایح و حکم» (۱۲۹۹ ش), fa.wikisource, tagged {{مالکیت عمومی در ایران}};
    `sources/fa_hezar_sokhan.json` = the proverb list of every scanned page with its revision id.
  * علی‌اکبر دهخدا، «امثال و حکم» (4 vols, 1308–1311 SH). **Public domain in Iran**: Dehkhoda died 1334 SH / 1956
    (cgie.org.ir «امثال و حکم»); the copyright law of 1348 (art. 12) protected economic rights for 30 years after the author's
    death and the amendment of 1389/05/31 (rc.majlis.ir/fa/law/show/788903) raised it to 50 years — under either term the
    work is free (since 1986 / 2006). Text read from the typed Amir Kabir edition at ablibrary.net (book ids 14677–14680 =
    vols 1–4; we use only Dehkhoda's own headwords and explanations). `sources/fa_dehkhoda_amsal.json` = every entry used:
    headword, explanation, volume, printed page and page URL.
  * Arabic sayings, verse quotations without an explanation and anecdotes about an ethnic or religious group are left out.
* Persian meaning (`fa_meaning`, schema 3): the source's OWN explanation of that saying (Dehkhoda / wikiquote /
  fa.wiktionary «کنایه از …»), shortened to its first sentences, orthography modernised only (ي/ك → ی/ک, lost half-spaces,
  هء → هٔ); `fa_meaning_src` cites it (Dehkhoda: «ج۲، ص۸۸۸ — «headword as printed»»). The build checks the text against the
  snapshot. Dehkhoda's wording is 1930s Persian, so the app labels it «出典の文のまま» and offers the AI button for a plain
  explanation.
* Rows with no Japanese meaning in any source: `meaning_src = none` — no Japanese meaning, no literal meaning, no example,
  no Finglish (no source gives a transliteration). The app shows them with the AI button «AIで意味を見る»; the list header
  counts them honestly («出典の意味あり X・AIの説明だけ Y»). Older apps reject schema-3 packs and keep their bundled copy.
* Classification کنایه vs ضرب‌المثل for new rows: infinitive-ending phrases and «مثل …» similes are کنایه, full sentences are
  proverbs (`is_kinaye` in the tool); categories by keyword (body words, vulgar words, regional source, verse with «/»).
* Japanese ⇄ Persian equivalents (`tools/slang/equiv_enwikt.py`): an en.wiktionary English proverb/idiom whose translation
  table lists both a Japanese and a Persian translation (`sources/enwikt_translations.json`, 185 pages with revision ids)
  pairs them; only EMPTY equivalents are filled (never one we wrote, never a «-»), calques/loose pairs judged by an editor
  are skipped (REJECT list). The pack records `src: enwikt-tr` and the English page (`via`).
* AI explanation: `POST /v1/explain_idiom` (backend 1.5.0, Gemini text model): meaning, usage, when to say it, one example,
  the closest equivalent only when the model is confident; labelled «توضیح هوش مصنوعی — ممکن است اشتباه باشد» /
  「AIによる説明（まちがいの可能性あり）」; uncensored except ethnic/religious slurs; cached in KV `idiom:*` for 90 days.
  Never written into the packs.

## slang-5 (2026-12-29): +4,300 entries, age tags, «جدید / 新» badge
* Japanese packs (`tools/slang/slang5_add.py`): more JMdict senses from `select_candidates.py` (slang tags
  sl/net-sl/m-sl/col/vulg/X/derog/joc, idioms id/euph, proverbs proverb/yoji, without rare/archaic/obsolete/dated senses);
  each Persian meaning written by hand from that sense's JMdict English gloss (`meaning_src = jmdict-gloss`), example =
  the Tatoeba sentence JMdict links (Japanese only) or none. Skipped on purpose: plain words listed only by headword,
  ethnic / national / religious slurs (毛唐, ろすけ, アメ公, イタ公, ジャパゆきさん, 大阪民国, 半島, 特ア …), sexual terms
  involving minors (ロリ, メスガキ, ブルセラ, 陰裏の豆もはじけ時 …) and non-consensual ones (睡姦, 触手責め).
* Persian packs: proverb-fa +1,417 more Dehkhoda «امثال و حکم» / Amini headwords (`proverbs5.py --max-proverb 5000`; the
  Dehkhoda snapshot keeps every earlier entry); 39 Dehkhoda "explanations" that were really a verse quotation with its poet
  were blanked (AI button instead). `tools/slang/slang5_fa.py`: kinaye-fa + Dehkhoda کنایه-shaped headwords without a prose
  explanation (AI-only) and fa.wiktionary multi-word phrases labelled {{مجاز}} / (گفتگو); slang-fa + fa.wiktionary pages
  labelled (گفتگو) / {{عامیانه}} / {{توهین‌آمیز}} / (زشت) — the Persian meaning is that definition line (`fa_meaning`,
  `meaning_src = none`). Pages whose sources name Najafi or Dehkhoda's Loghatnameh are skipped. «پَ نَ پَ» comes from
  fa.wikipedia «په‌نه‌په» (`sources/fa_wikipedia.json`, its Japanese meaning written from that definition).
* `age` on every entry (build_slang.py `age_of`): explicit sexual 18, every slang entry and every rude / insulting idiom or
  proverb 14, other idioms and proverbs 0. The app hides entries above the user's age group (Settings «گروه سنی», the
  course's age gate): until one is chosen 18+ stays hidden and the list header offers the choice.
* `added` (data/slang/added.json, written by `tools/slang/mark_added.py <ref> <date>`) + pack `new_since`: the app badges
  those entries «جدید» (Persian UI) / 「新」 (Japanese UI).
