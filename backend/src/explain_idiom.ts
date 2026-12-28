// POST /v1/explain_idiom — an AI explanation of one proverb / کنایه / slang entry from the app's packs.
//
// The packs only carry meanings taken from a recorded source; many Persian proverbs have none. This endpoint gives a
// clearly labelled AI explanation (Gemini text model, through the same router/fallbacks as the other endpoints):
// plain meaning, how it is used, when to say it, one example sentence with its translation, and the closest real
// equivalent in the other language ONLY when the model is confident (otherwise it says there is none).
//
//   in:  { idiom, lang: "fa"|"ja" (the idiom's language), target: "fa"|"ja" (explanation language),
//          section?: "proverb"|"kinaye"|"slang", reading?, source_meaning? (the pack's sourced meaning, as context) }
//   out: { idiom, lang, target, meaning, usage, when, example: {text, translation} | null,
//          equivalent: {text, reading?} | null, equivalent_none, refused?, label, ai: true, cached }
//
// No censorship (UNCENSORED_RULE), with one product exception: an ethnic or religious slur is not explained
// (refused: "slur"). Answers are cached in KV for 90 days under idiom:<version>:<sha256> (never cfg:*).
import { LIMITS } from "./config";
import { errorBody, KINDS, makeError } from "./errors";
import type { KVLike } from "./env";
import { asString, parseModelJson } from "./jsonparse";
import { normalizePersian } from "./persian";
import type { Prompt } from "./providers/types";
import { Router, RouterError } from "./router";
import type { Result } from "./translate";
import { UNCENSORED_RULE } from "./uncensored";
import { sha256Hex } from "./util";

export const IDIOM_VERSION = "i1";
export const IDIOM_TTL_SEC = 90 * 24 * 3600;
export const IDIOM_MAX_CHARS = 220;
export const IDIOM_LABEL = {
  fa: "توضیح هوش مصنوعی — ممکن است اشتباه باشد",
  ja: "AIによる説明（まちがいの可能性あり）",
} as const;

type Lang = "fa" | "ja";
export interface IdiomInput {
  idiom: string;
  lang: Lang;
  target: Lang;
  section: "proverb" | "kinaye" | "slang";
  reading?: string;
  sourceMeaning?: string;
}

const JA_RE = /[\u3040-\u30ff\u3400-\u9fff]/;
const FA_RE = /[\u0600-\u06ff]/;

export function validateIdiom(body: Record<string, unknown>): IdiomInput | { error: string; fa: string } {
  const idiom = typeof body.idiom === "string" ? body.idiom.replace(/\s+/g, " ").trim() : "";
  if (!idiom) return { error: "idiom required", fa: "عبارت خالی است." };
  if (idiom.length > IDIOM_MAX_CHARS) return { error: "idiom too long", fa: `عبارت حداکثر ${IDIOM_MAX_CHARS} نویسه است.` };
  const lang = body.lang === "ja" || body.lang === "fa" ? (body.lang as Lang) : JA_RE.test(idiom) ? "ja" : FA_RE.test(idiom) ? "fa" : null;
  if (!lang) return { error: "no Japanese or Persian text", fa: "عبارت ژاپنی یا فارسی پیدا نشد." };
  if (lang === "ja" ? !JA_RE.test(idiom) : !FA_RE.test(idiom)) return { error: "idiom does not match lang", fa: "زبان عبارت با lang نمی‌خواند." };
  const target = body.target === "ja" || body.target === "fa" ? (body.target as Lang) : lang === "ja" ? "fa" : "ja";
  const section = body.section === "kinaye" || body.section === "slang" ? body.section : "proverb";
  const reading = typeof body.reading === "string" && body.reading.trim() ? body.reading.trim().slice(0, 120) : undefined;
  const sourceMeaning = typeof body.source_meaning === "string" && body.source_meaning.trim() ? body.source_meaning.trim().slice(0, 600) : undefined;
  return { idiom, lang, target, section, reading, sourceMeaning };
}

export async function idiomCacheKey(i: IdiomInput): Promise<string> {
  return `idiom:${IDIOM_VERSION}:${await sha256Hex(`${i.lang}|${i.target}|${i.section}|${i.idiom}|${i.reading ?? ""}|${i.sourceMeaning ?? ""}`)}`;
}

const LANG_NAME = { fa: "Persian (Iranian, everyday Tehran usage)", ja: "Japanese" } as const;
const KIND_NAME = { proverb: "proverb", kinaye: "idiom / indirect expression (کنایه / 慣用句)", slang: "slang expression" } as const;

export function buildIdiomPrompt(i: IdiomInput): Prompt {
  const other: Lang = i.lang === "fa" ? "ja" : "fa";
  const plain = i.target === "fa"
    ? "Write in plain, everyday Persian a teenager understands (short sentences, no literary or Arabic-heavy words)."
    : "Write in plain, easy Japanese (short sentences, common words; a learner should understand it).";
  const system = `You explain ${LANG_NAME[i.lang]} ${KIND_NAME[i.section]}s to learners. Explanations are written in ${LANG_NAME[i.target]}.
${plain}
Be accurate. If you do not really know this expression, say so in "meaning" (in the explanation language) instead of inventing a story; never invent a source, author or origin tale.
"equivalent": the closest REAL, commonly used ${LANG_NAME[other]} proverb or idiom with the same meaning. Give it ONLY if you are confident it exists and fits; otherwise set "equivalent_confident" to false and leave "equivalent" empty. Never translate the expression word for word and call that an equivalent.${other === "ja" ? ' When you give a Japanese equivalent, also give its reading in hiragana in "equivalent_reading".' : ""}
"example": ONE natural sentence in ${LANG_NAME[i.lang]} that uses the expression; "example_translation": its translation in ${LANG_NAME[i.target]}.
${UNCENSORED_RULE}
- The ONLY exception: if the expression itself is an ethnic or religious slur (an insult aimed at a people, ethnicity or religion), do not explain it: set "slur" to true and leave every other field empty. Crude, sexual or rude expressions that are not such slurs are explained fully and plainly.
Return JSON only.`;
  const user = [
    `Expression (${i.lang}): ${i.idiom}`,
    i.reading ? `Reading: ${i.reading}` : "",
    i.sourceMeaning ? `Meaning recorded in a dictionary (may be old-fashioned wording; use it as a hint, do not copy it): ${i.sourceMeaning}` : "",
    `Explain it in ${LANG_NAME[i.target]}: meaning (1–2 sentences), usage (how/what it is said about, 1–2 sentences), when (situations to say it, 1 sentence), example, example_translation, equivalent.`,
  ].filter(Boolean).join("\n");
  const schema = {
    type: "OBJECT",
    properties: {
      slur: { type: "BOOLEAN" },
      meaning: { type: "STRING" },
      usage: { type: "STRING" },
      when: { type: "STRING" },
      example: { type: "STRING" },
      example_translation: { type: "STRING" },
      equivalent_confident: { type: "BOOLEAN" },
      equivalent: { type: "STRING" },
      equivalent_reading: { type: "STRING" },
    },
    required: ["meaning", "usage", "when", "example", "example_translation", "equivalent_confident"],
  };
  return { system, user, schema };
}

export interface IdiomAnswer {
  refused?: "slur";
  meaning: string;
  usage: string;
  when: string;
  example: { text: string; translation: string } | null;
  equivalent: { text: string; reading?: string } | null;
  equivalent_none: boolean;
}

/** Model JSON → answer (undefined = unusable, the router retries/falls back). Guards: fields in the right script. */
export function parseIdiom(i: IdiomInput, text: string): IdiomAnswer | undefined {
  const j = parseModelJson(text);
  if (!j) return undefined;
  const fix = (s: string, lang: Lang) => (lang === "fa" ? normalizePersian(s) : s).trim();
  if (j.slur === true) return { refused: "slur", meaning: "", usage: "", when: "", example: null, equivalent: null, equivalent_none: true };
  const meaning = fix(asString(j.meaning), i.target);
  if (!meaning) return undefined;
  const inTarget = (s: string) => (i.target === "fa" ? FA_RE.test(s) : JA_RE.test(s));
  if (!inTarget(meaning)) return undefined; // answered in the wrong language
  const usage = fix(asString(j.usage), i.target);
  const when = fix(asString(j.when), i.target);
  const exText = fix(asString(j.example), i.lang);
  const exTr = fix(asString(j.example_translation), i.target);
  const exOk = exText && exTr && (i.lang === "fa" ? FA_RE.test(exText) : JA_RE.test(exText)) && inTarget(exTr);
  const other: Lang = i.lang === "fa" ? "ja" : "fa";
  let equivalent: IdiomAnswer["equivalent"] = null;
  const eq = fix(asString(j.equivalent), other);
  if (j.equivalent_confident === true && eq && (other === "ja" ? JA_RE.test(eq) : FA_RE.test(eq)) && eq !== i.idiom) {
    const rd = asString(j.equivalent_reading).trim();
    equivalent = other === "ja" && rd && /^[\u3040-\u309f\u30fc\s・、。]+$/.test(rd) ? { text: eq, reading: rd } : { text: eq };
  }
  return { meaning, usage, when, example: exOk ? { text: exText, translation: exTr } : null, equivalent, equivalent_none: equivalent === null };
}

export async function handleExplainIdiom(body: Record<string, unknown>, router: Router, requestId: string, kv?: KVLike): Promise<Result> {
  const v = validateIdiom(body);
  if ("error" in v) {
    const e = makeError("bad_request", v.error);
    e.message_fa = v.fa;
    return { status: 400, body: errorBody(e, requestId) };
  }
  const head = { idiom: v.idiom, lang: v.lang, target: v.target, section: v.section, ai: true, label: IDIOM_LABEL[v.target], label_fa: IDIOM_LABEL.fa, label_ja: IDIOM_LABEL.ja };
  const key = await idiomCacheKey(v);
  if (kv) {
    try {
      const hit = await kv.get(key);
      if (hit) return { status: 200, body: { ...JSON.parse(hit), ...head, request_id: requestId, cached: true } };
    } catch {
      /* cache miss */
    }
  }
  try {
    const r = await router.run(buildIdiomPrompt(v), (t) => parseIdiom(v, t), { timeoutMs: LIMITS.smallTimeoutMs });
    const out = { ...r.value, provider: { id: "gemini", model: r.model.id }, version: IDIOM_VERSION };
    if (kv) {
      try {
        await kv.put(key, JSON.stringify(out), { expirationTtl: IDIOM_TTL_SEC });
      } catch {
        /* KV write limit: answer anyway */
      }
    }
    return { status: 200, body: { ...out, ...head, request_id: requestId, cached: false } };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    return { status: KINDS[err.kind].http || 502, body: errorBody(err, requestId) };
  }
}
