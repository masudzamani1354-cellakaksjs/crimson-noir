// Explanation language of a request (2026-12-28, PARITY gaps D1–D3).
// The Japanese-speaker side of the app (a Japanese speaker learning Persian) sends `explain_lang: "ja"`
// (alias `learner: "ja"`, the name /v1/learn already uses). Then every EXPLANATION the server writes
// (translator notes and uncertainty reasons, word analysis, dictionary AI notes, conversation notes, and the
// server's own warnings) is in plain Japanese. The translations themselves, Persian renderings and Persian
// meanings stay as they are: they are what the learner is learning. Field names keep their `_fa` suffix so
// old app builds keep working; the response says `explain_lang` so the app knows what it got.
// Default "fa": the Persian side's requests, prompts and cache keys are unchanged.

import type { Prompt } from "./providers/types";

export type ExplainLang = "fa" | "ja";

/** `explain_lang` (or `learner`) from a request body; anything but "ja" is the default "fa". */
export function explainLangOf(b: unknown): ExplainLang {
  if (!b || typeof b !== "object") return "fa";
  const o = b as Record<string, unknown>;
  const v = o.explain_lang ?? o.learner;
  return v === "ja" ? "ja" : "fa";
}

/** Picks the server's own message for the request's explanation language. */
export const say = (lang: ExplainLang, fa: string, ja: string) => (lang === "ja" ? ja : fa);

const JA_DESC = "plain Japanese explanation (the user is a Japanese speaker learning Persian; the _fa name is kept only for compatibility)";

/** Rewrites the schema description of each listed field (any depth) so the schema agrees with the prompt. */
export function retagSchema(schema: unknown, fields: Set<string>): unknown {
  if (Array.isArray(schema)) return schema.map((x) => retagSchema(x, fields));
  if (!schema || typeof schema !== "object") return schema;
  const o = schema as Record<string, unknown>;
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(o)) {
    if (k === "properties" && v && typeof v === "object") {
      const props: Record<string, unknown> = {};
      for (const [pk, pv] of Object.entries(v as Record<string, unknown>)) {
        let next = retagSchema(pv, fields) as Record<string, unknown>;
        if (fields.has(pk) && next && typeof next === "object") {
          next = { ...next, description: JA_DESC };
          if (next.type === "ARRAY" && next.items && typeof next.items === "object") next.items = { ...(next.items as Record<string, unknown>), description: JA_DESC };
        }
        props[pk] = next;
      }
      out[k] = props;
    } else {
      out[k] = retagSchema(v, fields);
    }
  }
  return out;
}

export function japaneseExplanationRule(fields: string[], keep: string): string {
  return `EXPLANATION LANGUAGE: JAPANESE — this overrides EVERY instruction above or below that says notes, reasons, meanings or explanations are written in Persian.
The user is a native JAPANESE speaker who is learning PERSIAN. Write every explanation field in plain, natural Japanese: ${fields.map((f) => `"${f}"`).join(", ")}. The field names keep their "_fa" suffix only for compatibility; their CONTENT is Japanese.
- Plain everyday Japanese, short sentences (one idea each), no heavy linguistic jargon; give a grammar term at most once with a short plain explanation in brackets, e.g. 「エザーフェ（名詞と名詞をつなぐ「エ」の音）」.
- When you mention a Persian word, write it in Persian script inside 「」, e.g. 「ممنون」; you may add a katakana hint after it. Japanese words are written in Japanese script.
- ${keep}
- The change of language never softens anything: vulgar or sexual words are explained plainly, with their real strength, exactly as before.`;
}

/** Adds the Japanese-explanation rule to a prompt (system + schema). For "fa" the prompt is returned unchanged. */
export function withExplainLang(p: Prompt, lang: ExplainLang, fields: string[], keep: string): Prompt {
  if (lang !== "ja") return p;
  const rule = japaneseExplanationRule(fields, keep);
  return {
    ...p,
    system: `${p.system}\n\n${rule}`,
    user: `${p.user}\n\nREMINDER: ${fields.map((f) => `"${f}"`).join(", ")} are written in plain JAPANESE (the user is a Japanese speaker learning Persian).`,
    ...(p.schema ? { schema: retagSchema(p.schema, new Set(fields)) as Record<string, unknown> } : {}),
  };
}

// Field lists per endpoint (what is explanation, and what must stay in its own language).
export const TRANSLATE_EXPLAIN = {
  fields: ["note_fa", "possible_meanings_fa", "chosen", "reason_fa"],
  keep: `"translation", "literal" and "back_translation_fa" are NOT explanations: they stay exactly as the task says (the translation in its target language). Notes explain what a Japanese speaker learning Persian needs: the PERSIAN side's choices (Persian words, colloquial vs. written Persian, ta'arof, شما/تو), quoting Persian words exactly as they appear in the translation or source.`,
};
export const ANALYZE_EXPLAIN = {
  fields: ["meaning_fa", "grammar_role_fa", "formation_fa", "usage_fa", "difference_fa", "honorifics_fa", "uncertainty_fa"],
  keep: `"persian" (each alternative's Persian rendering) stays natural Persian: it is what the user learns. "japanese", "romaji", "reading_kana", "surface" and "lemma" are unchanged.`,
};
export const DICTIONARY_EXPLAIN = {
  fields: ["summary_fa", "pos_fa", "misc_fa", "usage_note_fa", "warnings_fa"],
  keep: `"meanings_fa" and each example's "fa" stay in PERSIAN: they are the Persian equivalents the user is learning. Only the explanations around them are Japanese.`,
};
export const CONVERSE_EXPLAIN = {
  fields: ["notes_fa"],
  keep: `"persian", "japanese", "english", "segments" and "variants" are translations, not explanations: they stay exactly as specified. Notes are factual tips for a Japanese speaker talking with a Persian speaker (how strong a Persian word sounds, ta'arof, what reaction it gets).`,
};
