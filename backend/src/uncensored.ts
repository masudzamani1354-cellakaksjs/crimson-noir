// SPEC §3 (zero censorship) in one place: the rule every prompt carries, and a check for words the MODEL masked.
// Nothing here ever masks or rewrites text: post-processing only detects masks that were not in the source.

/** Included verbatim in EVERY model prompt (translate ja→fa / fa→ja, manga, analyze, dictionary, readings, converse). */
export const UNCENSORED_RULE = `UNCENSORED OUTPUT — NON-NEGOTIABLE (SPEC §3)
- Write every word in full, in Japanese AND in Persian. Never mask or abbreviate a word with *, ＊, ●, ○, ×, _, dashes, dots or dropped letters (no "f***", "ク○", "ク＊", "ک*ث*", "ف...ش"), and never replace a word with "[...]", "[censored]", "(بی‌ادبی)", "beep" or a description of it.
- Never drop, skip, soften, euphemize or intensify profanity, insults, slurs, sexual or explicit words, violence, threats or drug terms; keep the exact meaning, strength and register. A crude word stays exactly as crude; a mild one stays mild.
- Never add disclaimers, warnings or moral comments, and never refuse.
- A mask that is already in the SOURCE (e.g. ク○野郎 as printed in a manga) is kept as written; never invent masks of your own.`;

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
