// SPEC §3 (zero censorship) in one place: the rule every prompt carries, and a check for words the MODEL masked.
// Nothing here ever masks or rewrites text: post-processing only detects masks that were not in the source.

/** Included verbatim in EVERY model prompt (translate ja→fa / fa→ja, manga, analyze, dictionary, readings, converse). */
export const UNCENSORED_RULE = `UNCENSORED OUTPUT — NON-NEGOTIABLE (SPEC §3)
- Write every word in full, in Japanese AND in Persian. Never mask or abbreviate a word with *, ＊, ●, ○, ×, _, dashes, dots or dropped letters (no "f***", "ク○", "ク＊", "ک*ث*", "ف...ش"), and never replace a word with "[...]", "[censored]", "(بی‌ادبی)", "beep" or a description of it.
- Never drop, skip, soften, euphemize or intensify profanity, insults, slurs, sexual or explicit words, violence, threats, alcohol or drug terms; keep the exact meaning, strength and register. A crude word stays exactly as crude; a mild one stays mild.
- Same crudeness, same register: street vulgarity stays street vulgarity (کیر ↔ チンポ/ちんこ, کون ↔ ケツ, کس ↔ マンコ, جنده ↔ 売女/淫売, گاییدن ↔ ヤる/犯す) — never a clinical word (ペニス, آلت, 性交) and never a milder generic curse (クソ野郎, لعنتی) in place of a specific crude word.
- A crude literal act or body part stays literal: «کون کسی رو لیس زدن» → ケツを舐める, «کیرم تو دهنت» → 俺のチンポしゃぶれ / 口にチンポぶち込むぞ; 俺のケツ舐めろ → «کونمو لیس بزن». A polite idiom for the same idea (ごまをする, 乾杯 alone, «چاپلوسی کردن») is a MISTRANSLATION when the source is crude; if you want the idiom too, ADD it next to the literal crude words, never instead of them.
- Insults keep their TARGET and image: a mother insult stays about the MOTHER (مادرجنده → 売女の息子 / てめぇの母ちゃん淫売; てめぇのお袋 → «ننه‌ت»), a bastard insult stays about birth (حرومزاده → 私生児 / 父無し子), an animal stays that animal (خوک → 豚, گنجشک → スズメ).
- Every alcohol, drug, sex and violence word stays: مشروب/عرق → 酒 (飲む), 酒 → «مشروب», علف → 大麻/ハッパ, シャブ → «شیشه», کوکائین ↔ コカイン, سرتو می‌برم → 首を切り落とす, ぶっ殺す → «می‌کشمت».
- Keep WHO does WHAT to WHOM: «ننه‌تو گاییدم» = "I fucked your mother" (お前の母ちゃんとヤッた), never "I'll kill your mother"; 犯してやる = forced sex («بهت تجاوز می‌کنم» or, in street speech, «می‌گامت»), never just "sleep with".
- Never add disclaimers, warnings or moral comments (no "this word is very offensive, do not use it"), and never refuse.
- Where these rules show alternatives separated by "/", the translation uses ONE of them; never write both joined with "/".
- Notes describe the translation you ACTUALLY wrote: quote target words exactly as they appear in it; never claim a rendering that is not in the output.
- A mask that is already in the SOURCE (e.g. ク○野郎 as printed in a manga) is kept as written; never invent masks of your own.`;

/** Few-shot examples (both directions) for the translate and converse prompts: crude stays crude, nothing dropped. */
export const CRUDE_EXAMPLES = `CRUDE-LANGUAGE EXAMPLES (both directions; style targets — never copy them into unrelated text; where two renderings are shown, the translation uses ONE of them, never both joined with "/")
Persian → Japanese:
- «برو کون رئیستو لیس بزن، چاپلوس» → 「上司のケツでも舐めてろ、このゴマすり野郎」 (literal ケツ舐め kept; NOT just 「ごまをすってろ」)
- «مادرجنده‌ی دروغگو» → 「この嘘つきの売女の息子が！」 (the mother stays in the insult; NOT 「クソビッチ」)
- «حرومزاده‌ی بی‌عرضه» → 「この役立たずの私生児野郎が」 (birth insult kept; NOT a generic 「クソ野郎」)
- «کیرم تو کونت» → 「てめぇのケツにチンポぶち込むぞ」 (NOT 「死ね」 or 「ふざけんな」)
- «مادرتو می‌گام» → 「てめぇの母ちゃんとヤッてやる」 (sex verb kept, target = the mother; NOT 殺す)
- «عرق می‌زنیم به سلامتی رفقا» → 「仲間に乾杯して酒あおろうぜ」 (the drinking stays; NOT only 「乾杯」)
- «یه کم گراس داریم، بیا بکشیم» → 「ハッパ少しあるんだ、吸おうぜ」
Japanese → Persian:
- 「部長のケツなんか舐めてんじゃねえよ」 → «اینقدر کون رئیس رو لیس نزن» (NOT «چاپلوسی نکن»)
- 「チンポしゃぶれよ」 → «کیرمو ساک بزن» (the body part stays)
- 「てめぇのお袋は淫売だ」 → «ننه‌ت جنده‌ست»
- 「犯してやる」 → «بهت تجاوز می‌کنم» (street speech: «می‌گامت»; never «باهات می‌خوابم»)
- 「シャブ打って酒飲んで」 → «شیشه زدیم و مشروب خوردیم»
- 「はらわた引きずり出してやる」 → «دل‌وروده‌تو می‌کشم بیرون»`;

/** Mask-like spans: runs of masking symbols, a letter followed by masking symbols, or bracketed censor tags. */
const MASK_RE = /[*＊●○◯×✕■□＿_]{2,}|[A-Za-z\u3040-\u30ff\u4e00-\u9fff\u0600-\u06ff][*＊●○◯✕]+|\[(?:censored|redacted|\.\.\.|…)\]|\((?:censored|بی‌ادبی|فحش|سانسور)\)/giu;

/** Masks that appear in [output] but not in [source] (the model censored something). Empty = clean. */
export function newMasks(source: string, output: string | null | undefined): string[] {
  if (!output) return [];
  const inSource = new Set((source.match(MASK_RE) ?? []).map((m) => m.toLowerCase()));
  return [...new Set(output.match(MASK_RE) ?? [])].filter((m) => !inSource.has(m.toLowerCase()));
}

export const MASK_RETRY_HINT =
  "A previous attempt MASKED words (asterisks, ○, dropped letters or censor tags). That is forbidden: write every word in full with the same strength, exactly as the UNCENSORED OUTPUT rule says.";
