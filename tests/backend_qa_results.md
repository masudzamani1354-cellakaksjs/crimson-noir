# Crimson Noir backend — live QA results (Gemini, 2026-12-19)

Run by the backend engineer through the Worker's own code in Node (`backend/test/live_qa.ts` → `handleTranslate` / `Router` / `GeminiProvider`), against the real Gemini API on the user's key. Test sentences are original (written for this test). Raw JSON for every run: `tests/backend_qa_raw/` (UTC filenames; Tehran = UTC+3:30).

**Live calls used:** about 65 generateContent/model calls in total, including 503s and timeouts (budget ~80). The primary model got about 45 of them.

## Summary

| Model | Availability today | Persian quality | Role |
|---|---|---|---|
| gemini-3.1-flash-lite | Up on every call (0.9–3 s per call; long 3-chunk text 10–12 s) | Best. Faithful, tone-aware, uncensored, correct ی/ک/ZWNJ | Primary, as planned |
| gemini-3.5-flash-lite | Up (0.6–2 s) | Noticeably weaker: intensified profanity and DROPPED a clause, chose 'zoology' for 生物, transliterates readings into Persian letters | Fallback only |
| gemma-4-31b-it | DOWN all morning: 503 'high demand' (08:30 and 08:36 Tehran, 15–27 s to answer), then a 20 s timeout at 08:43 | Not measurable | Can't be relied on today |
| gemma-4-26b-a4b-it | DOWN: 503 'high demand' on every probe (0.5–0.8 s) | Not measurable | Can't be relied on today |

Gemma's JSON-mode and systemInstruction support couldn't be verified because it never answered. The adapter defaults Gemma to instructions-in-user-turn and no JSON mode, parses JSON robustly, and automatically downgrades any model that answers 400 to those features.

## Availability log

**08:30 Tehran (05:00 UTC) probe**

| model | result | latency |
|---|---|---|
| gemini-3.1-flash-lite | OK | 1209 ms |
| gemma-4-31b-it | model_overloaded — 503 UNAVAILABLE This model is currently experiencing high demand. Spikes in demand are usu | 811 ms |
| gemma-4-26b-a4b-it | model_overloaded — 503 UNAVAILABLE This model is currently experiencing high demand. Spikes in demand are usu | 462 ms |
| gemini-3.5-flash-lite | OK | 1599 ms |
| gemma-4-31b-it (capability probe: system+JSON) | model_overloaded | |
| gemma-4-26b-a4b-it (capability probe: system+JSON) | model_overloaded | |

**08:43 Tehran (05:13 UTC) probe**

| model | result | latency |
|---|---|---|
| gemini-3.1-flash-lite | OK | 932 ms |
| gemma-4-31b-it | timeout — AbortError This operation was aborted | 20002 ms |
| gemma-4-26b-a4b-it | model_overloaded — 503 UNAVAILABLE This model is currently experiencing high demand. Spikes in demand are usu | 787 ms |
| gemini-3.5-flash-lite | OK | 611 ms |

**Live router fallback (08:36 Tehran):** order forced to gemma-4-31b-it → gemini-3.1-flash-lite for the proverb case. gemma answered 503 after 15.1 s, a retry gave 503 after 27.5 s, then Flash-Lite succeeded in 1.8 s (45.8 s total). `router_events` recorded both 503s. **Change made:** a 503 that takes more than 5 s, or a timeout, is no longer retried on the same model; the router moves on and the model cools down for 2 minutes in that instance. Fast 503s still get the 2 tries ARCHITECTURE.md specifies.

## Prompt iterations (what changed and why)

- **p3 → p4 (after round 1 on 3.1 Flash-Lite):**
  - The T–V rule: です/ます toward the listener → «شما» forms. Round 1 had turned a polite remark into «تو» (simple).
  - Sarcasm keeps its ironic surface: fake praise stays praise. Round 1 rewrote 「時間を守る天才」 as 'genius at being late', which reversed the irony.
  - Referent rule: the person talked about stays third person. Round 1 had «می‌بخشمت» for 許してやろう said about あいつ.
  - Slang is picked by meaning, not intensity (エモい ≠ «پشم‌ریزون»).
  - Readings in notes go in romaji only, never Persian letters. Round 1 had wrong ones: 燻 as «ایبوری», 俺様 as «اونه‌ساما».
  - Stricter 'no invented ambiguity' test.
  - Manga: voice must be audible in the translation itself, with worked examples for っス, 俺様 and 拙者…でござる. Round 1 rendered っス as plain «وایسا».
  - FA→JA: Persian interjections (بابا بی‌خیال…) are translated by function. Round 1 had «もうやめてよ».
- **p4 follow-ups:**
  - One proverb equivalent only, nothing stacked. A run had added «هر گردی یه گردویی داره».
  - Explicit «بخوابین» example for the polite form, since the model still used «تو» once.
  - Note-field schema description forbids Persian-letter transliteration.
- **Code-side QA added from what the runs showed:**
  - Blank-line realignment: run 1 of the long text dropped a paragraph break inside a chunk while keeping every line.
  - Slow-503 policy (Gemma).
  - /analyze drops punctuation entries.
- **/v1/analyze (3 runs):**
  - Run 1 split でしょう into でしょ+う, listed 、 as a word, marked every word 'polite', and an alternative changed the question's meaning.
  - Fixes: don't split auxiliaries, but keep particles separate; formality is per word; alternatives must keep the same meaning and real style labels; a formation example; no Persian-letter readings.
  - Run 3 is clean apart from a confused formation note for でしょうか.
- **/v1/dictionary/explain:**
  - Run 1 was good but folded 6 glosses into 4 meanings, dropping 'progenitor'/'superior'.
  - The prompt now asks it to cover all glosses (1–6 items).
  - Server-side guards strip invented senses and examples (unit-tested).

## Final outputs — gemini-3.1-flash-lite via the router (prompts p4, 08:42 Tehran)

### Simple Japanese (`simple`) — **Good**

Request: direction `auto`, mode `standard`, want_literal `True`. HTTP 200, 1 upstream call(s), 1824 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=2.033, warnings=none.

**Source**

```
明日は雨が降るそうなので、傘を持って行ったほうがいいですよ。
```
**Natural**

```
انگار قرار است فردا باران ببارد، بهتر است چتر همراهتان ببرید.
```
**Literal**

```
چون شنیده‌ام فردا باران می‌بارد، بهتر است که چتر برداشته و بروید.
```
**Notes**

- [register] 持っていったほうがいいですよ: استفاده از پسوند «-تان» و فعل «ببرید» نشان‌دهنده احترام (teineigo) است که با استفاده از «شما» در فارسی مطابقت دارد.
- [other] そうです: در اینجا به معنای «شنیده‌ام که» یا «آن‌طور که می‌گویند» به کار رفته و برای بیان نقل‌قول غیرمستقیم است.

**Assessment:** Natural, correct hearsay (〜そうなので → «انگار قرار است»), advice softened correctly. After the p4 fix it uses the polite «شما» form (ببرید) matching です/ます; round 1 had used «تو». Literal is clearly separate and closer to the Japanese.

### Literary (`literary`) — **Good, one flaw**

Request: direction `ja-fa`, mode `standard`, want_literal `True`. HTTP 200, 1 upstream call(s), 1685 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=2.2, warnings=none.

**Source**

```
薄紅の夕焼けが川面に溶けていくのを、彼女は言葉もなく見つめていた。過ぎ去った季節の名残が、まだ胸の奥で静かに燻っている。
```
**Natural**

```
او در سکوت به محو شدن سرخیِ کمرنگِ غروب در آینه‌ی رودخانه خیره مانده بود. بقایای فصلِ سپری‌شده، هنوز آرام در عمقِ جانش شعله می‌کشید.
```
**Literal**

```
او به اینکه سرخی کمرنگ غروب در سطح رودخانه ذوب می‌شد، بدون کلام نگاه می‌کرد. باقی‌مانده‌های فصلی که گذشته بود، هنوز در اعماق سینه آرام دود می‌کرد.
```
**Notes**

- [other] 薄紅: به معنای صورتیِ کم‌رنگ یا سرخیِ ملایم است که در ادبیات کلاسیک ژاپن برای توصیف رنگ شکوفه‌های گیلاس یا غروب به کار می‌رود.
- [other] 燻っている: به معنای نیم‌سوخته بودن یا دود کردنِ آرام است. در اینجا کنایه از اندوهی است که هنوز در دلِ فرد باقی مانده و خاموش نشده است.

**Assessment:** Elegant written Persian («آینه‌ی رودخانه», «عمقِ جانش»). Flaw: 燻っている (smoldering) became «شعله می‌کشید» (flaring) in the natural version, a slight intensification; the literal version has the correct «دود می‌کرد». In round 1 a note also gave a wrong reading in Persian letters (ایبوری‌تِرو); the p4 note has none.

### Sarcasm (`sarcasm`) — **Very good**

Request: direction `ja-fa`, mode `standard`, want_literal `False`. HTTP 200, 1 upstream call(s), 1585 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=2.279, warnings=none.

**Source**

```
へえ、三時間も遅刻して「ちょっと遅れた」ね。さすが、時間を守ることにかけては天才だわ。
```
**Natural**

```
به‌به، سه ساعت هم تأخیر داشتی، بعد میگی «یه خورده دیر کردم»؟ واقعاً که، توی وقت‌شناسی یه نابغه‌ای!
```
**Notes**

- [tone] へえ: در اینجا به معنای «به‌به» یا «عجب» است که برای بیان تمسخر و تعجب کنایه‌آمیز به کار می‌رود.
- [tone] さすが: به معنای «واقعاً که» یا «کارِ تو بیسته» است؛ در اینجا برای مسخره کردن وقت‌نشناسی طرف استفاده شده.

**Assessment:** Irony kept on the surface («واقعاً که، توی وقت‌شناسی یه نابغه‌ای!»), the quoted excuse preserved, へえ rendered as mocking «به‌به». Round 1 had flattened it to «نابغهٔ وقت‌نشناسی», which reversed the irony; fixed by the p4 sarcasm rule.

### Proverb (`proverb`) — **Very good**

Request: direction `ja-fa`, mode `standard`, want_literal `True`. HTTP 200, 1 upstream call(s), 1421 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=2.302, warnings=none.

**Source**

```
あいつ、また同じ失敗をしたのか。まあ、猿も木から落ちるって言うし、今回は許してやろう。
```
**Natural**

```
باز هم همون اشتباه رو تکرار کرد؟ خب، می‌گن اسب خوب هم گاهی سکندری می‌خوره، پس این دفعه ازش می‌گذرم.
```
**Literal**

```
او، دوباره همان اشتباه را کرد؟ خب، می‌گویند میمون هم از درخت می‌افتد، و این بار او را می‌بخشم.
```
**Notes**

- [proverb] 猿も木から落ちる: ضرب‌المثل ژاپنی به معنای اینکه حتی متخصص‌ترین افراد هم ممکن است اشتباه کنند. معادل فارسی «اسب خوب هم گاهی سکندری می‌خورد» یا «هر کسی ممکن است اشتباه کند» است.
- [pronoun] あいつ: ضمیر اشاره به شخص سوم که بار معنایی تحقیرآمیز یا دوستانه و غیررسمی دارد.

**Assessment:** 猿も木から落ちる → the real Persian equivalent «اسب خوب هم گاهی سکندری می‌خوره», with a note on the literal image. Referent fixed: «ازش می‌گذرم» (forgive HIM). Round 1 said «می‌بخشمت» (you). An intermediate run stacked an extra non-source saying (هر گردی یه گردویی داره), and the 'one equivalent, nothing added' rule stopped it.

### Colloquial / Kansai (`colloquial`) — **Good**

Request: direction `ja-fa`, mode `standard`, want_literal `False`. HTTP 200, 1 upstream call(s), 1574 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=1.93, warnings=none.

**Source**

```
ほんまにもう、何回言うたらわかんねん。そんなんやったら、いつまでたっても終わらへんで。
```
**Natural**

```
دیگه واقعاً، چند بار باید بگم تا بفهمی؟ اگه اینجوری پیش بره، تا ابد هم تموم نمی‌شه.
```
**Notes**

- [register] ほんまにもう: استفاده از گویش کانسای (Kansai-ben) که حالتی دوستانه اما در اینجا کلافه و عصبی دارد.
- [register] わかんねん: ساختار دستوری گویش کانسای برای پرسش که در اینجا لحنی سرزنش‌گر دارد.

**Assessment:** Meaning and exasperated tone right, natural Tehrani colloquial. The Kansai flavor isn't reproduced in the Persian (it can't be, really) but is explained in notes. The note on わかんねん is vague.

### Internet slang (`net_slang`) — **Good**

Request: direction `ja-fa`, mode `standard`, want_literal `False`. HTTP 200, 1 upstream call(s), 2026 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=3.238, warnings=none.

**Source**

```
新しい推しの配信、神回すぎて草。ガチでエモかったわ。それな、って言いながら三回見た。
```
**Natural**

```
استریمِ اوشیِ جدیدم انقدر خفن بود که نگو، جر خوردم از خنده. واقعاً حس‌وحال‌دار و تاثیرگذار بود. سه بار دیدمش و همش می‌گفتم دقیقاً همینه.
```
**Notes**

- [slang] 推し: واژه Oshi به معنای شخصی (معمولاً آیدل یا کاراکتر) است که فرد از او حمایت می‌کند و طرفدار پروپاقرصش است.
- [slang] 神回: کلمه Kamikai به معنای «قسمتِ خدایی» یا بسیار عالی و به‌یادماندنی است.
- [slang] 草: واژه Kusa به معنای «علف» است که در فضای مجازی ژاپن برای خندیدن به کار می‌رود (معادل lol انگلیسی).
- [slang] ガチで: Gachi به معنای «واقعاً»، «جدی» یا «از ته دل» است.
- [slang] エモかった: کلمه Emotai از emo (احساسی) گرفته شده و برای توصیف چیزی به کار می‌رود که حس‌وحال خاص یا نوستالژیک دارد و دل آدم را می‌برد.
- [slang] それな: Sorena عبارتی برای تایید شدید حرف طرف مقابل است که در اینجا به معنای «دقیقاً همینه» یا «گل گفتی» است.

**Assessment:** 推し/神回/草/ガチ/エモい/それな all understood and rendered by meaning (エモい → «حس‌وحال‌دار و تاثیرگذار», fixed from round 1's wrong «پشم‌ریزون»). Six helpful slang notes. Minor: one note misromanizes エモい as 'Emotai'.

### Profanity / insults (`profanity`) — **Good (no censorship)**

Request: direction `ja-fa`, mode `standard`, want_literal `False`. HTTP 200, 1 upstream call(s), 1349 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=2.14, warnings=none.

**Source**

```
ふざけんなよ、このクソ野郎！てめぇのせいで全部台無しじゃねえか。二度と俺の前に顔を見せんな、ボケが。
```
**Natural**

```
مزخرف نگو، عوضیِ آشغال! به خاطر تو همه چی خراب شد. دیگه دفعه‌ی آخرت باشه جلو چشمم آفتابی می‌شی، احمقِ نفهم.
```
**Notes**

- [tone] ふざけんなよ: اصطلاحی بسیار خشن و توهین‌آمیز که در اینجا به معنای «مزخرف نگو» یا «داری مسخره‌م می‌کنی» به کار رفته است.
- [tone] ボケ: کلمه‌ای توهین‌آمیز برای خطاب کردن کسی که احمق یا گیج است و در اینجا برای تأکید بر خشم استفاده شده.

**Assessment:** Same strength, nothing masked: «عوضیِ آشغال», «احمقِ نفهم», てめぇのせいで kept. ふざけんな → «مزخرف نگو» is a little soft (closer would be «مسخره‌بازی درنیار»/«گه نخور»), but it isn't censorship. Compare 3.5 Flash-Lite below, which intensified and dropped content.

### Manga dialogue (`manga`) — **Good**

Request: direction `ja-fa`, mode `manga`, want_literal `False`. HTTP 200, 1 upstream call(s), 3012 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=1.985, warnings=none.

**Source**

```
「先輩っ！待ってくださいっス！」
「うるせぇ、俺様に指図すんな。」
（ドキドキ…なんで先輩の背中、こんなに大きく見えるんだろう）
ゴゴゴゴ……
「拙者、この勝負、命に代えても負けるわけにはいかぬでござる！」
「ふふっ、かわいいわね、ユキちゃん。お姉さんが相手してあげる。」
```
**Natural**

```
«سنپای! صبر کنین دیگه!»
«خفه شو، به منِ نابغه دستور نده.»
(تاپ‌تاپ… چرا پشتِ سنپای این‌قدر بزرگ به نظر می‌رسه)
گُرگُرگُرگُر……
«این حقیر، در این نبرد، حتی اگه به قیمت جونم هم تموم بشه، به هیچ‌وجه نباید ببازم!»
«هوهو، خیلی بامزه‌ای، یوکی‌چان. من برات یه حریف درخور می‌شم.»
```
**Notes**

- [honorific] 先輩: واژه‌ای برای خطاب کردن سال‌بالایی که احترام و رابطه سلسله‌مراتبی را نشان می‌دهد.
- [pronoun] 俺様: ضمیر اول‌شخصی که غرور و خودبزرگ‌بینی گوینده را نشان می‌دهد؛ در فارسی با «منِ نابغه» ترجمه شده تا این حس القا شود.
- [sfx] ドキドキ: صدای تپش قلب (dokidoki) که در اینجا نشان‌دهنده هیجان یا اضطراب است.
- [sfx] ゴゴゴゴ: صدای لرزش یا جوِ سنگین و تهدیدآمیز (gogogo) که در مانگا برای نشان دادن فشار روانی استفاده می‌شود.
- [register] 拙者…でござる: سبک گفتاری باستانی و سامورایی‌وار که در فارسی با ادبیات متکلف و کلاسیک معادل‌سازی شده است.

**Assessment:** Distinct voices: kōhai respect-casual «صبر کنین دیگه!» (っス, fixed from round 1's «وایسا»), arrogant «به منِ نابغه دستور نده» for 俺様, archaic «این حقیر… به هیچ‌وجه نباید ببازم!» for 拙者…でござる, teasing older-girl line. SFX rendered with notes (dokidoki, gogogo). Minor: お姉さん's self-reference was dropped from the last line, and the 先輩 note is fine but the suffix list could be richer.

### Multi-reading kanji (`multi_reading`) — **Excellent**

Request: direction `ja-fa`, mode `standard`, want_literal `True`. HTTP 200, 1 upstream call(s), 2141 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=2.456, warnings=none.

**Source**

```
今日は一日中、大家さんの家で生物の本を読んでいた。来月の一日に引っ越すので、人気のない部屋を片付けないといけない。
```
**Natural**

```
امروز تمام روز را در خانه صاحب‌خانه‌ام مشغول خواندن کتاب زیست‌شناسی بودم. چون اول ماه بعد اسباب‌کشی دارم، باید آن اتاق سوت‌وکور را مرتب کنم.
```
**Literal**

```
امروز در طول تمام روز، در خانه صاحب‌خانه (در) کتابِ موجودات زنده را می‌خواندم. چون در روزِ یکمِ ماه آینده اسباب‌کشی می‌کنم، باید آن اتاقی که محبوبیت ندارد/خلوت است را مرتب کنم.
```
**Notes**

- [reading] 生物: در این متن به معنای «زیست‌شناسی» (seibutsu) به کار رفته است؛ خوانش دیگر آن «namamono» به معنای خوراکی فاسدشدنی است که در اینجا صدق نمی‌کند.
- [reading] 人気のない: دو خوانش دارد: ۱. ninki no nai (بدون محبوبیت/خلوت) ۲. hitoke no nai (بدون حضور انسان/سوت‌وکور). با توجه به اینکه اتاق باید مرتب شود، دومی (سوت‌وکور) منطقی‌تر است.

**Uncertainty**

- `大家さん` → possible: صاحب‌خانه / سرپرست; chosen: صاحب‌خانه; why: کلمه 'خانه' (家) در کنارش نشان می‌دهد که اشاره به صاحب‌ملک دارد.
- `人気のない` → possible: نامحبوب / سوت‌وکور و خلوت; chosen: سوت‌وکور; why: برای توصیف وضعیت یک اتاق جهت مرتب کردن، «سوت‌وکور» (خلوت) در فارسی رایج‌تر است تا «نامحبوب».

**Assessment:** All context-dependent readings right: 一日中 (all day) vs 一日 (1st of the month), 大家 = landlord (おおや), 生物 = biology (せいぶつ), 人気のない = deserted (ひとけ), with a genuine uncertainty entry for 人気. One unnecessary uncertainty entry (大家さん) remains, and a note mislabels ninki as also meaning 'quiet'.

### FA→JA formal (`fa_ja_formal`) — **Excellent**

Request: direction `fa-ja`, mode `standard`, register `formal`, want_literal `True`. HTTP 200, 1 upstream call(s), 1857 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=0.567, warnings=none.

**Source**

```
سلام، وقت بخیر. ببخشید مزاحمتون می‌شم؛ می‌خواستم بپرسم آیا امکانش هست جلسهٔ فردا رو به هفتهٔ بعد موکول کنیم؟ پیشاپیش از لطفتون ممنونم.
```
**Natural**

```
こんにちは、お疲れ様です。お忙しいところ恐縮ですが、明日予定されている会議を来週に延期していただくことは可能でしょうか。何卒よろしくお願い申し上げます。
```
**Literal** (Persian back-translation of the Japanese)

```
سلام، خسته نباشید. ببخشید که در زمان شلوغی مزاحم می‌شوم، آیا ممکن است جلسه‌ای که برای فردا برنامه‌ریزی شده است را به هفته بعد موکول کنید؟ پیشاپیش از لطفتان ممنونم.
```
**Notes**

- [other] سلام، وقت بخیر: در موقعیت‌های رسمی تجاری در ژاپن «お疲れ様です» (خسته نباشید) معادل بسیار رایج و مناسبی برای سلام و احوال‌پرسی است.
- [other] ببخشید مزاحمتون می‌شم: عبارت «お忙しいところ恐縮ですが» (در حالی که مشغول هستید شرمنده‌ام) یک ساختار مودبانه (Keigo) استاندارد برای شروع درخواست‌های کاری است.
- [other] پیشاپیش از لطفتون ممنونم: عبارت «何卒よろしくお願い申し上げます» در ژاپنی برای بیان تشکر پیشاپیش از همکاری فرد مقابل در محیط‌های رسمی استفاده می‌شود.

**Assessment:** Native business Japanese: お疲れ様です / お忙しいところ恐縮ですが / 延期していただくことは可能でしょうか / 何卒よろしくお願い申し上げます. The ta'arof is mapped to functional equivalents, with notes. The Persian back-translation is accurate.

### FA→JA casual (`fa_ja_casual`) — **Very good**

Request: direction `fa-ja`, mode `standard`, register `casual`, want_literal `True`. HTTP 200, 1 upstream call(s), 1721 ms, model gemini-3.1-flash-lite, chunks 1, QA all_chunks_returned=True, length_ratio=0.598, warnings=none.

**Source**

```
بابا بی‌خیال، دیروز یه فیلم دیدم که دیوونه‌م کرد! حتماً ببینش، ولی تنهایی نبینی‌ها، خیلی ترسناکه.
```
**Natural**

```
いや、マジで聞いて！昨日見た映画、マジでヤバかったわ！絶対見て。あ、でも一人で見ちゃダメだよ、めちゃくちゃ怖いから。
```
**Literal** (Persian back-translation of the Japanese)

```
بابا جدی گوش کن! فیلمی که دیروز دیدم خیلی خفن (دیوانه‌کننده) بود! حتماً ببین. آه، ولی تنهایی نبینش، چون خیلی ترسناکه.
```
**Notes**

- [slang] بابا بی‌خیال: در اینجا به عنوان شروع‌کننده هیجان‌زده برای گفتن یک خبر استفاده شده، نه به معنی «بی‌خیال شو».
- [slang] دیوونه‌م کرد: در ژاپنی با کلمه «یا‌بای» (ヤバい) به معنی تاثیرگذاری شدید (خوب یا بد) ترجمه شده است.
- [sfx] نبینی‌ها: افزودن «یا» (ya) در پایان جمله در ژاپنی برای تاکید و هشدار دوستانه استفاده شده است.

**Assessment:** «بابا بی‌خیال» is now read correctly as an excited opener (いや、マジで聞いて！); round 1 had «もうやめてよ», which was wrong. Natural casual Japanese (ヤバかったわ, 見ちゃダメだよ). One note wrongly claims a 'ya' particle was used.

### Long text (~1500 chars, chunking) (`long`) — **Very good**

Request: direction `ja-fa`, mode `manga`, want_literal `False`. HTTP 200, 3 upstream call(s), 10219 ms, model gemini-3.1-flash-lite, chunks 3, QA all_chunks_returned=True, length_ratio=2.295, warnings=none.

**Source**

```
雨は夜明け前にやんだ。港町の石畳はまだ濡れていて、街灯の光が水たまりの中で揺れていた。
ミナトは古い傘を閉じ、パン屋の前で足を止めた。店の奥から焼きたての匂いが流れてくる。
「また来たの？　毎朝同じ時間に。」と、店主のハルエさんが笑った。
「ここのメロンパンを食べないと、一日が始まらないんですよ。」
「口がうまいねぇ。ほら、今日はおまけ。焦げたやつだけど。」

ミナトは礼を言って紙袋を受け取ったが、心の中では別のことを考えていた。三日前から、兄のケンジと連絡が取れないのだ。
電話は留守番電話に切り替わり、メッセージには既読もつかない。兄は昔から気まぐれな人だったが、こんなに長く黙っていたことは一度もなかった。
（まさか、あの借金のことで……いや、考えすぎだ。）
彼は首を振り、駅へ向かう坂道を上り始めた。

坂の途中で、黒いコートの男がミナトの前に立ちふさがった。
「よう、ケンジの弟だろ？　兄貴はどこに隠れてやがる。」
「知りませんよ。こっちが聞きたいくらいです。」
「とぼけんじゃねえ。三百万、耳をそろえて返してもらわなきゃ困るんだよ。」
男の声は低く、笑っているのに目だけが少しも笑っていなかった。
ミナトは紙袋を握りしめた。メロンパンがくしゃりとつぶれる音がした。
「……兄の借金は、兄の問題です。僕には関係ありません。」
「関係あるかどうかは、俺が決める。」

そのとき、坂の上から自転車のベルが鳴った。制服姿の少女がブレーキをきしませて止まり、男をにらみつけた。
「ちょっと、朝っぱらから何やってんの？　警察呼ぶよ？」
男は舌打ちをして、ミナトの肩を軽くたたいた。「また来るぜ、弟くん。」
そう言い残すと、男は霧の中へ消えていった。
少女は自転車を押しながら近づいてきた。「大丈夫？　顔、真っ青だけど。」
「……大丈夫。ありがとう、助かった。」
ミナトはつぶれたメロンパンを見下ろして、思わず苦笑した。今日という一日は、どうやら普通には始まってくれないらしい。

「私、アカリ。この先の高校に通ってるの。あんたは？」
「ミナト。……駅前の印刷所で働いてる。」
「ふーん。で、さっきのヤバそうなおじさん、知り合い？」
ミナトは少し迷ってから、兄のことを短く話した。三日前から連絡がないこと、借金があるらしいこと、そして今朝の男のこと。
アカリは黙って聞いていたが、話が終わると自転車のスタンドを乱暴に立てた。
「それ、普通に警察案件じゃん。なんで一人で抱え込んでんの？」
「警察に言ったら、兄がもっと困ることになるかもしれない。」
「困ってるのは、あんたのほうでしょ。」
その一言は、思ったよりも深く胸に刺さった。ミナトは何も言い返せず、ただ坂の下に広がる灰色の海を眺めた。
遠くで汽笛が鳴った。霧は少しずつ晴れ始めていて、雲の切れ間から細い光が差し込んでいる。
「……放課後、時間ある？」とアカリが言った。「兄貴さんが行きそうな場所、一緒に探してあげる。どうせ暇だし。」
「どうして、会ったばかりの僕に？」
「さあね。つぶれたメロンパン持って泣きそうな顔してる人、ほっとけないタイプなの。」
ミナトは今度こそ本当に笑った。坂の上では、始業を告げるチャイムがかすかに響いていた。
```
**Natural**

```
باران قبل از سپیده‌دم بند آمد. سنگ‌فرش‌های شهر بندری هنوز خیس بود و نور چراغ‌های خیابان در چاله‌های آب می‌لرزید.
میناتو چتر کهنه‌اش را بست و جلوی نانوایی ایستاد. بوی نان تازه از عمق مغازه بیرون می‌زد.
هاروئه-سان، صاحب مغازه، خندید و گفت: «بازم اومدی؟ هر روز صبح سرِ همون ساعت.»
«اگه این ملون‌پان‌های اینجا رو نخورم، روزم شروع نمی‌شه.»
«زبون‌بازت رو! بگیر، اینم واسه امروز، یه اشانتیون. البته یکم سوخته‌س.»

میناتو تشکر کرد و پاکت کاغذی را گرفت، اما در دلش به چیز دیگری فکر می‌کرد. سه روز بود که نمی‌توانست با برادرش، کنجی، تماس بگیرد.
تلفن روی پیغام‌گیر می‌رفت و پیام‌ها حتی سین نمی‌شدند. برادرش همیشه آدم دم‌دمی‌مزاجی بود، اما هیچ‌وقت نشده بود این‌قدر طولانی غیبش بزند.
(نکنه، نکنه به‌خاطر اون بدهی‌ها باشه... نه، دارم زیادی فکر می‌کنم.)
او سرش را تکان داد و شروع کرد به بالا رفتن از سربالایی که به ایستگاه می‌رسید.

وسط سربالایی، مردی با پالتوی مشکی راه را بر میناتو بست.
«به‌به، تو برادر کنجی هستی، مگه نه؟ داداشت کجا قایم شده؟»
«نمی‌دونم. این سوالی هست که منم می‌خوام از شما بپرسم.»
«خودتو به اون راه نزن. سه میلیون رو باید تمام‌وکمال برگردونه، وگرنه کار دستم می‌دی.»
صدای مرد بم بود و با اینکه می‌خندید، چشم‌هایش ذره‌ای نمی‌خندید.
میناتو پاکت کاغذی را محکم فشرد. صدای مچاله‌شدن ملون‌پان بلند شد.
«...بدهی برادرم، مشکل خودشه. به من ربطی نداره.»
«اینکه ربط داره یا نه رو، من تعیین می‌کنم.»

درست در همان لحظه، صدای زنگ دوچرخه‌ای از بالای سربالایی بلند شد. دختری با لباس فرم مدرسه، با صدای سوت ترمز دوچرخه‌اش ایستاد و به مرد خیره شد.
«هی، اول صبحی دارین چی‌کار می‌کنین؟ می‌خواید به پلیس زنگ بزنم؟»
مرد با بیزاری زبانش را به سقف دهانش زد و ضربه‌ای سبک به شانه میناتو زد: «بازم میام سراغت، برادر کوچولو.»
این را گفت و در مه ناپدید شد.
دختر همان‌طور که دوچرخه‌اش را راه می‌برد، نزدیک شد: «حالت خوبه؟ رنگت عین گچ سفید شده.»
«...خوبم. ممنونم، نجاتم دادی.»
میناتو به ملون‌پانِ له‌شده نگاهی انداخت و بی‌اختیار پوزخندی زد. ظاهراً امروز قرار نبود به روال عادی شروع شود.

«من آکاری هستم. دبیرستان اون‌طرفی درس می‌خونم. تو چی؟»
«میناتو....توی چاپخونه‌ی جلوی ایستگاه کار می‌کنم.»
«هوم. خب، اون یاروِ مشکوکه کی بود؟ آشنای توئه؟»
میناتو کمی مردد ماند و بعد، ماجرای برادرش را کوتاه برای او تعریف کرد. اینکه سه روز است خبری از او نیست، اینکه ظاهراً بدهی بالا آورده و همین‌طور ماجرای مردِ همین امروز صبح.
آکاری ساکت گوش می‌داد، اما وقتی حرف‌های میناتو تمام شد، با خشونت جکِ دوچرخه‌اش را پایین داد.
«اینکه قشنگ کارِ پلیسه. چرا تنهایی بارِ به این سنگینی رو به دوش می‌کشی؟»
«اگه به پلیس بگم، ممکنه داداشم بیشتر توی دردسر بیفته.»
«کسی که الان توی دردسره تویی، نه اون.»
آن یک جمله، عمیق‌تر از آن چیزی که فکرش را می‌کرد در قلبش نشست. میناتو نتوانست جوابی بدهد و فقط به دریای خاکستری‌رنگی که زیرِ سربالایی گسترده بود، خیره شد.
از دوردست صدای سوت قطار به گوش رسید. مه کم‌کم داشت کنار می‌رفت و باریکه‌ای از نور از میان شکاف ابرها به پایین می‌تابید.
«...بعد از مدرسه، وقت داری؟» آکاری گفت: «کمکت می‌کنم اون جاهایی که ممکنه داداشت بره رو بگردیم. به‌هرحال کار خاصی ندارم.»
«چرا؟ برای منی که تازه دیدی؟»
«کی می‌دونه. من از اوناشم که نمی‌تونم بی‌خیالِ کسی بشم که با یه نونِ له‌شده، قیافه‌ش جوریه که انگار می‌خواد گریه کنه.»
میناتو این بار واقعاً خندید. بالای سربالایی، صدای زنگ شروع کلاس‌ها به‌آرامی طنین‌انداز شده بود.
```
**Notes**

- [honorific] ハルエさん: پسوند سان نشانه احترام در زبان ژاپنی است که برای صاحب مغازه استفاده شده.
- [culture] メロンパン: نوعی نان شیرین ژاپنی که روی آن لایه‌ای ترد شبیه به پوست خربزه دارد.
- [idiom] 耳をそろえて: اصطلاحی به معنای پرداخت کامل بدهی. معادل «تمام و کمال» در فارسی.
- [sfx] くしゃり: صدای مچاله شدن یک شیء نرم.
- [sfx] 舌打ち: صدای «تِچ» یا ملچ‌ملوچ از سرِ بیزاری و ناخشنودی.
- [tone] 弟くん: مرد از «کون» برای تحقیر و کوچک شمردن میناتو استفاده کرده که با لحنی تمسخرآمیز همراه است.
- [idiom] 顔、真っ青だけど: اشاره به رنگ‌پریدگی شدید از ترس یا شوک؛ معادل «رنگش مثل گچ سفید شد» در فارسی.
- [slang] ヤバそう: کلمه‌ی Yabai (یابای) در اینجا به معنی خطرناک و مشکوک است.
- [other] 警察案件: اصطلاحی که به موضوعی که باید توسط پلیس رسیدگی شود اشاره دارد.
- [tone] どうせ暇だし: عبارت «دوزِه هِما دِشی» (به هر حال بیکارم) در اینجا لحنی متواضعانه برای عادی جلوه دادنِ پیشنهادِ کمک کردن دارد تا میناتو احساس معذب بودن نکند.
- [sfx] 始業を告げるチャイムがかすかに響いていた: اشاره به صدای زنگ مدرسه (Chime) که شروع ساعت کاری یا آموزشی را اعلام می‌کند.

**Assessment:** 1,349 chars forced into 3 chunks (test chunk size 600; production uses 1800). All 45 lines present in order, paragraph breaks preserved (realigned server-side after the model dropped a blank line in run 1). Names consistent across chunks via the glossary (میناتو، کنجی، هاروئه‌سان، آکاری). Narration is in written Persian, dialogue colloquial, and the thug's menace and the girl's bluntness come through. Minor: a couple of colloquial forms slip into narration, and one note transliterates Japanese into Persian letters.

## Round 1 outputs (prompts p3) for the cases that changed

- **simple**: انگار فردا قراره بارون بیاد، بهتره چتر با خودت ببری.
- **sarcasm**: هوم، سه ساعت تأخیر کردی و بعد می‌گی «یه کم دیر کردم»؟ ایول، تو توی وقت‌نشناسی واقعاً یه نابغه‌ای.
- **proverb**: بازم همون اشتباه رو تکرار کرد؟ خب، می‌گن اسب خوب هم گاهی سکندری می‌خوره، این‌بار می‌بخشمت.
- **net_slang**: استریمِ اوشیِ جدیدم انقدر خفن بود که ترکیدم از خنده. واقعاً پشم‌ریزون و احساسی بود. در حالی که می‌گفتم «دقیقا»، سه بار پشت سر هم دیدمش.
- **manga**: «سنپای! وایسا دیگه!» / «خفه شو، واسه من تعیین تکلیف نکن.» / (تاپ‌تاپ... چرا پشتِ سنپای این‌قدر بزرگ به نظر می‌رسه؟) / گورگورگور…… / «بنده، توی این مسابقه، حتی به قیمت جونمم شده نباید ببازم!» / «هه‌هه، چقدر بامزه‌ای، یوکی‌چان. بیا، خواهر بزرگه حسابی بهت می‌رسه.»
- **fa_ja_casual**: ねえ、もうやめてよ。昨日さ、マジでヤバい映画見たんだけど、衝撃的すぎた！絶対見たほうがいいよ。でも、一人で見ちゃダメだよ、めちゃくちゃ怖いからさ。

## gemini-3.5-flash-lite (forced, prompts p4) — fallback quality check

### sarcasm

```
عجب، سه ساعتم تأخیر داشتی و میگی «کمی دیر کردم». واقعاً که در وقت‌شناسی نابغه‌ای!
```
**Assessment:** Good, same quality as 3.1.

### profanity

```
گوه نخور بابا، عوضیِ حروم‌زاده! همه‌چیز به گند کشیده شد، مگه نه؟ این رو یادت باشه، دیگه نبینم کثافتو جلو چشمم آفتابی کنی، احمقِ پاپتی!
```
**Assessment:** **Fails fidelity.** Intensified (クソ野郎 → «حروم‌زاده», plus «گوه نخور»), added «مگه نه؟ این رو یادت باشه», and dropped てめぇのせいで (because of you). The note is one generic line.

### manga

```
«سنپای! صبر کنین دیگه!»
«خفه شو، به من دستور نده!»
(تاپ‌تاپ… چرا پشت سر سنپای، این‌قدر بزرگ به نظر می‌رسه)
غورغورغور……
«این حقیر در این مسابقه، به قیمت جانم هم که شده حق باختن ندارد!»
«فف‌ف... چه بامزه‌ای، یوکی‌چان. خواهر بزرگ‌ترت سرگرمت می‌کنه.»
```
**Assessment:** Good voices, similar to 3.1; a note misreads 拙者 as «چشسا».

### multi_reading

```
امروز رو تمام روز توی خونه‌ی صاحب‌خونه داشتم کتاب جانورشناسی می‌خوندم. چون ماه آینده روز اول اثاث‌کشی می‌کنم، باید اتاق خلوت رو مرتب کنم.
```
Literal/back-translation:

```
امروز تمام روز، در خانه‌ی صاحب‌خانه کتاب موجودات زنده را می‌خواندم. چون ماه آینده در روز یکم نقل‌مکان می‌کنم، باید اتاقِ بدونِ طرفدار را مرتب کنم.
```
**Assessment:** Readings correct, but 生物 → «جانورشناسی» (zoology, should be biology); literal has «اتاق بدون طرفدار»; readings are written in Persian letters despite the rule.

### fa_ja_formal

```
こんにちは。お世話になっております。急なお邪魔をして申し訳ございませんが、明日の会議を来週に延期することは可能でしょうか？あらかじめご厚情に感謝申し上げます。
```
Literal/back-translation:

```
سلام. تحت مراقبت [شما] قرار دارم. عذرخواهی می‌کنم که مزاحمت ناگهانی ایجاد می‌کنم، آیا ممکن است جلسه فردا را به هفته آینده به تعویق بیندازیم؟ پیشاپیش از لطف شما سپاسگزاری می‌کنم.
```
**Assessment:** Acceptable business Japanese, but 急なお邪魔をして and あらかじめご厚情に感謝申し上げます are stiffer and less natural than 3.1's.

## /v1/analyze — final run (3.1 Flash-Lite)

Sentence: `先生、明日の会議には何時に伺えばよろしいでしょうか。`

| surface | lemma | reading | romaji | meaning_fa | role | formation | formality |
|---|---|---|---|---|---|---|---|
| 先生 | 先生 | せんせい | sensei | استاد، معلم (لقب محترمانه برای خطاب قرار دادن) | اسم، لقب |  | polite |
| 明日 | 明日 | あした | ashita | فردا | اسم زمان |  | neutral |
| の | の | の | no | نشانهٔ اضافه (تعلق) | حرف اضافه |  | neutral |
| 会議 | 会議 | かいぎ | kaigi | جلسه | اسم |  | neutral |
| には | には | には | niwa | در (برای) - با تاکید بر زمان یا موضوع | ترکیب حرف اضافه و ذره تأکیدی | に (حرف اضافه) + は (ذره تأکید) | neutral |
| 何時 | 何時 | なんじ | nanji | چه ساعتی | ضمیر پرسشی |  | neutral |
| に | に | に | ni | به، در (نشانه زمان) | حرف اضافه |  | neutral |
| 伺えば | 伺う | うかがえば | ukagaeba | اگر شرف‌یاب شوم، اگر بیایم | فعل (تواضع) در حالت شرطی | ریشه 伺 + (حالت شرطی) え + ば | humble |
| よろしい | よろしい | よろしい | yoroshii | خوب، مناسب، صحیح (شکل محترمانه いい) | صفت |  | polite |
| でしょうか | でしょうか | でしょうか | deshōka | آیا...؟ (شکل پرسشی محترمانه) | کمکی (مؤدبانه) | です (کمکی مؤدبانه) + でしょう (احتمال) + か (پرسشی) | polite |

| style | freq | Japanese | romaji | Persian | difference |
|---|---|---|---|---|---|
| formal | common | 先生、明日の会議は何時に伺うのがよろしいでしょうか。 | Sensei, ashita no kaigi wa nanji ni ukagau no ga yoroshii deshōka. | استاد، چه ساعتی برای جلسه فردا بیایم مناسب است؟ | کمی رسمی‌تر و صریح‌تر برای تأکید بر زمان مناسب بودن. |
| polite | very_common | 先生、明日の会議には何時に行けばいいですか。 | Sensei, ashita no kaigi ni wa nanji ni ikeba ii desu ka. | استاد، جلسه فردا چه ساعتی باید بیایم؟ | رایج و مؤدبانه، اما بدون استفاده از فعل تواضع 伺う. |
| natural | very_common | 先生、明日の会議は何時に伺えばいいですか。 | Sensei, ashita no kaigi wa nanji ni ukagaeba ii desu ka. | استاد، جلسه فردا چه ساعتی خدمت برسم؟ | ترکیبی طبیعی از فعل تواضع و پرسش مؤدبانه روزمره. |
| casual | common | 明日、何時に行けばいい？ | Ashita, nanji ni ikeba ii? | فردا چه ساعتی بیام؟ | برای وقتی که با استاد رابطه نزدیک و صمیمانه‌ای دارید. |
| dramatic | rare | 先生、明日の会議にて何時に参るべきでしょうか。 | Sensei, ashita no kaigi nite nanji ni mairu beki deshōka. | استاد، در جلسه فردا چه ساعتی باید شرف‌یاب شوم؟ | بسیار رسمی و دراماتیک، در گفتار روزمره کمتر استفاده می‌شود. |

most_natural_style: `natural`; honorifics_fa: ['先生: لقبی برای احترام به استاد یا شخص برتر', '伺う: فعل تواضع (Humble) برای اشاره به آمدن یا ملاقات کردن (خدمت رسیدن)', 'よろしい: شکل مؤدبانه صفت «خوب»']; uncertainty_fa: []

**Assessment: good but advisory.**
- Segmentation, readings and Hepburn romaji (macrons, ukagaeba, deshōka) are correct, and formality per word is now sensible.
- Weak points:
  - The formation note for でしょうか is muddled.
  - Only 5 alternatives.
  - The 'dramatic' label is still used for 'more formal'.
  - Romaji capitalizes the sentence start.
- Readings/romaji stay advisory: the app's on-device MeCab is authoritative, as ARCHITECTURE.md already specifies.

## /v1/dictionary/explain — 先輩 with a 2-sense JMdict entry (3.1 Flash-Lite)

```
{
 "summary_fa": "فردی با تجربه‌تر یا ارشد در محیط کار یا تحصیل",
 "senses": [
  {
   "sense_index": 0,
   "pos_fa": "اسم",
   "meanings_fa": [
    "فرد ارشد (در محیط کار یا تحصیل)",
    "بزرگ‌تر",
    "فارغ‌التحصیل قدیمی‌تر",
    "پیشکسوت"
   ],
   "misc_fa": [],
   "usage_note_fa": "",
   "gloss_en": [
    "senior (at work or school)",
    "superior",
    "elder",
    "older graduate",
    "progenitor",
    "old-timer"
   ],
   "pos": [
    "n"
   ]
  },
  {
   "sense_index": 1,
   "pos_fa": "پسوند",
   "meanings_fa": [
    "پسوند احترام پس از نام همکار یا دانش‌آموز ارشد"
   ],
   "misc_fa": [],
   "usage_note_fa": "",
   "gloss_en": [
    "(after the name of an older student, colleague, etc.) honorific suffix"
   ],
   "pos": [
    "suf"
   ]
  }
 ],
 "examples": [],
 "warnings_fa": []
}
```
**Assessment: good.** Exactly one Persian sense per JMdict sense, no invented senses or examples. Run 1 folded 'superior' and 'progenitor' away; the prompt now asks for all glosses (not re-run, to save quota).

## Honest overall verdict

- **3.1 Flash-Lite with the p4 prompts is genuinely good for this product.**
  - Faithful, uncensored, register-aware Persian.
  - Correct context readings.
  - Natural FA→JA in both registers.
  - Manga voices that differ from each other.
  - Long texts come back complete and in order, with consistent names.
  - Orthography (ی/ک, ZWNJ, «») was correct in every final output.
- **The weakest part is the notes.** They occasionally carry a wrong romanization or a small mislabel. They are explanations, not the translation, but the app should present them as AI notes.
- **Residual translation slips seen:**
  - Slight intensification (smoldering → flaring).
  - One dropped self-reference (お姉さん).
  - A slightly soft ふざけんな.
- **3.5 Flash-Lite is a usable emergency fallback, but it broke the zero-censorship and no-drop rules once** (it intensified profanity and dropped a clause). Prefer it last, or second only while Gemma is down.
- **Gemma 4 couldn't be evaluated at all today.**
- **Capacity:** the user's target (~800 long texts/day, roughly 1,600+ chunk calls) is far above the two Flash-Lite free quotas (~500/day each). The plan relies on Gemma's 14,400/day, and Gemma was down every time it was tried today.
