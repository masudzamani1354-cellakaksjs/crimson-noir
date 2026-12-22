# Romaji accuracy (Crimson Noir)

The engine never guesses a reading. What it does, in order:

1. **kuromoji / IPADIC** segments the text and gives each morpheme its dictionary reading.
2. **Numeral + counter** compounds take their reading from JMdict (`counter_readings.g.dart`, `gen_counter_readings.py`):
   一人 hitori, 三日 mikka, 一日中 ichinichijū. A spelling with two or more frequency-marked readings
   (一日 いちにち / ついたち) keeps all of them.
3. **Morpheme boundaries** from JmdictFurigana (`furigana.py`, `boundaryReadings` in `reading_tables.g.dart`):
   no long vowel across a boundary — 小売 kouri (not kōri), 子牛 koushi, 湖 mizuumi; 夕方 stays yūgata.
   The dictionary's romaji column uses the same marks (`build_dict.py`).
4. **Ambiguity table** (`ambiguousReadings`, `gen_reading_tables.py`): a kanji form with two or more JMdict
   readings where both the spelling and the reading carry a priority tag (ke_pri + re_pri; not ok/ik/rk/sk).
   Readings are filtered by part of speech (人 as a noun is hito; as a suffix jin/nin). Conjugated words are
   looked up by dictionary form (開いた → あいた / ひらいた). All candidates are kept.
5. **Certain rules only** (each unit-tested in `app/test/romaji_rules_test.dart`):
   何 + counter → nan (何人 nannin; 何本 like 三本 → nanbon); 何 before だ/です/の/と/ど → nan (not 何と何);
   〈number〉月 + 一日 → tsuitachi; 何で stays ambiguous (nande / nani de); 行った is never yutta;
   compound particles are separate words (によっては ni yotte wa);
   **fixed-expression-only verb readings** (`idiomOnlyReadings`, generated): JMdict marks 入る いる as
   "mainly used in fixed expressions", so a standalone 入る / 入って / 入った / 入ります is certain
   (hairu / haitte, rule `idiom-only:入る`). いる stays a candidate only right after a verb stem or after the
   start of a JMdict expression that reads 入 as い (堂に, 悦に, 鬼籍に … plus 念の / 念が / 佳境に, which JMdict
   lacks). Idioms IPADIC keeps whole (気に入る, 恐れ入る, 寝入る, 聞き入る) keep their own いる reading.
   The generator fails if JMdict's set of such readings changes (reviewed, not absorbed). Audit of all
   255 ambiguous forms (2026-12-20): 入る いる is the only reading JMdict marks this way; other readings whose
   senses carry arch/uk/suffix tags (一時 ひととき, 人 じん, 眼 まなこ …) are real readings and stay.
6. **Context choice**: the app asks the AI (inside the translation call, or `POST /v1/readings`) which candidate fits;
   the server rejects anything that is not a candidate. Offline every candidate is shown.

## Golden test (`data/golden/romaji_golden.json`, 103 sentences)

Checked against JMdict + `hepburn.py` by `data/check_golden.py` (78 JMdict pairs, 43 ambiguity sets: ok, apart from 5 boundary checks that need the JmdictFurigana cache; words the
engine flags with an unmarked second reading — 人気 ひとけ, 金, 術, 何時, 日本人 … — are checked against all JMdict
readings of the spelling) and run against the engine by `app/test/romaji_golden_test.dart`, which now fails on any
drop in reachable / exact / first-candidate lines.

| Metric (2026-12-21) | Value |
|---|---|
| Correct line reachable (every certain word right; the right reading among the candidates) | 100 % (103/103) |
| Exact with nothing chosen (offline) | 60.2 % (62/103) |
| Taking the first (most frequent) candidate everywhere | 82.5 % (85/103) |
| Ambiguity flags: precision / recall vs golden | 100 % (44/44) / 100 % (44/44) |
| Live AI choice (gemini-3.1-flash-lite via /v1/readings; 66-sentence set, 2026-12-20) | 100 % (27/27) |

Fixed (65b5c67 + fix/writing-romaji): 三回薬 sankai kusuri; 三日間 mikkakan (number+counter module, 日間); 人気 always
offered as ninki / hitoke (人気のない → hitoke chosen by context online); every ambiguous morpheme of a word gets its
candidates (combinations, capped at 8), not only the first; a noun IPADIC glues to number + counter as a suffix is a
word of its own (三日間雨 mikkakan ame — was "mikkakan'u" —, 三日間水 mizu, 二回酒 sake; 風邪薬 kazegusuri, 雷雨 raiu,
炭酸水 tansansui unchanged). Added 2026-12-21 (#87–98): those cases plus 今日明日 (two ambiguous words side by side).
Candidate order (#99–103): sentence-initial 金 (IPADIC: surname キム) offers kane / kin first and the surname Kimu
last (first with a name suffix: 金さん Kimu-san), lower-case for the noun readings; the prefix 本 before a whole noun
is its own word (本日本人 hon nihonjin, with the other parse honjitsu honnin as a candidate; 本研究 hon kenkyū); 字 offers ji before the rare aza.

Known, not fixed: frequency-marked readings also flag words most readers consider settled (本 moto/hon, 私
watashi/atashi/watakushi, 言う iu/yuu, 今日 kyō/konnichi, 字 ji/aza — ji first): shown honestly, resolved by the AI when online.
IPADIC misparses that stay: 這入る ハイイル (should be はいる); 本日本人 is read hon nihonjin, and since
2026-12-22 its other parse 本日 本人 (honjitsu honnin, "today the person himself") is offered as a candidate; 金正恩
(and 金正日, 金日成, 金与正) is read as a Korean name, Kimu Jon'un first with the on'yomi Kin Shōon as a candidate
(romaji_core.dart multiWordReadings).

Earlier (2026-12-20, #67–71): 冷蔵庫に入っていた生物を食べた (haitte certain, 生物 open), 冷蔵庫の生物を食べた,
堂に入っている (haitte / itte open), 風呂に入ります, 気に入った. #52 部屋に入った is certain (haitta).

## Meaning precision (prompt p6)

Translate and reading prompts share `MEANING_PRECISION` (`backend/src/prompts.ts`): keep the dictionary meaning
exactly, never intensify or shift it (perishable ≠ spoiled); `gloss_fa` must be a faithful translation of the JMdict
glosses the app sends. Live check `backend/test/live_meaning.ts` (3 calls, gemini-3.1-flash-lite): 冷蔵庫の生物を食べた →
«خوراکی‌های فاسدشدنیِ توی یخچال رو خوردم.»; 冷蔵庫に入っていた生物を食べた → «خوراکی خامِ توی یخچال را خوردم.»;
gloss_fa なまもの = «خوراکی خام؛ فاسدشدنی» in all three; なまもの chosen with high confidence each time.
