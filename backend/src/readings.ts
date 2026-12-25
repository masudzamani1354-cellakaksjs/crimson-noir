// POST /v1/readings — pick the reading an ambiguous word has in its sentence.
//
// The app's on-device romaji engine never guesses: a word with two or more frequency-marked JMdict
// readings (生物 せいぶつ / なまもの, 開いた ひらいた / あいた) comes with ALL of them as candidates.
// This endpoint asks the model which candidate fits the sentence. The model may only choose among
// the candidates the app sent; any other answer is rejected (reading: null), never passed on.
// Optionally (want_gloss_fa) it also renders each candidate's JMdict English glosses, as sent by the
// app, into a short Persian gloss — nothing beyond those glosses.
//
// The same queries can ride along a translation (reading_queries in /v1/translate) so they cost no
// extra model call; see withReadingQueries / parseReadingAnswers.

import { LIMITS } from "./config";
import { errorBody, KINDS, makeError } from "./errors";
import { asArray, asString, parseModelJson } from "./jsonparse";
import { normalizePersian } from "./persian";
import { MEANING_PRECISION } from "./prompts";
import { UNCENSORED_RULE } from "./uncensored";
import type { Prompt } from "./providers/types";
import { Router, RouterError } from "./router";
import type { Result } from "./translate";

export const READINGS_LIMITS = {
  maxSentences: 20,
  maxQueriesPerSentence: 12,
  /** reading_queries riding along one /v1/translate request */
  maxTranslateQueries: 40,
  maxCandidates: 6,
  minCandidates: 2,
  maxSentenceChars: 600,
  maxContextChars: 300,
  maxGlosses: 8,
  maxGlossChars: 200,
  maxGlossFaChars: 120,
};

export interface CandidateIn {
  reading: string; // hiragana (katakana accepted, normalized)
  romaji?: string;
  glosses?: string[];
}
export interface ReadingQuery {
  id: string;
  sentence: string;
  surface: string;
  context?: string;
  candidates: CandidateIn[];
}
export interface ReadingAnswer {
  id: string;
  reading: string | null;
  confidence: "high" | "medium" | "low";
  reason_fa: string;
  /** candidate reading -> short Persian gloss of the English glosses the app sent */
  gloss_fa: Record<string, string>;
}

const KANA = /^[\u3041-\u3096\u30a1-\u30fa\u30fc\u30fd\u30fe\u309d\u309e]+$/;

export function toHiragana(s: string): string {
  return s.replace(/[\u30a1-\u30f6]/g, (c) => String.fromCharCode(c.charCodeAt(0) - 0x60));
}

/** Validates one query; returns an error text (Persian) or the cleaned query. */
function cleanQuery(q: any, sentence: string, context: string | undefined, seen: Set<string>): ReadingQuery | string {
  const id = asString(q?.id).trim();
  if (!id || id.length > 40) return "هر پرسش خوانش باید id کوتاه داشته باشد.";
  if (seen.has(id)) return `id تکراری: ${id}`;
  seen.add(id);
  const surface = asString(q?.surface).trim();
  if (!surface || surface.length > 30) return `واژهٔ پرسش ${id} خالی یا بیش از حد بلند است.`;
  if (!sentence.includes(surface)) return `واژهٔ «${surface}» در جملهٔ پرسش ${id} نیست.`;
  const raw = asArray(q?.candidates);
  if (raw.length < READINGS_LIMITS.minCandidates || raw.length > READINGS_LIMITS.maxCandidates) {
    return `پرسش ${id} باید ${READINGS_LIMITS.minCandidates} تا ${READINGS_LIMITS.maxCandidates} خوانش داشته باشد.`;
  }
  const candidates: CandidateIn[] = [];
  for (const c of raw) {
    const reading = toHiragana(asString((c as any)?.reading).trim());
    if (!KANA.test(reading)) return `خوانش‌های پرسش ${id} باید کانا باشند.`;
    if (candidates.some((x) => x.reading === reading)) return `خوانش تکراری در پرسش ${id}.`;
    const glosses = asArray((c as any)?.glosses)
      .map((g) => asString(g).trim().slice(0, READINGS_LIMITS.maxGlossChars))
      .filter(Boolean)
      .slice(0, READINGS_LIMITS.maxGlosses);
    const romaji = asString((c as any)?.romaji).trim().slice(0, 40) || undefined;
    candidates.push({ reading, romaji, glosses: glosses.length ? glosses : undefined });
  }
  return { id, sentence, surface, context, candidates };
}

/** /v1/readings body: {items: [{sentence, context?, queries: [{id, surface, candidates}]}], want_gloss_fa?}. */
export function validateReadingsBody(body: any): { queries: ReadingQuery[]; wantGlossFa: boolean } | { error: string } {
  const items = asArray(body?.items);
  if (!items.length) return { error: "items خالی است." };
  if (items.length > READINGS_LIMITS.maxSentences) return { error: `حداکثر ${READINGS_LIMITS.maxSentences} جمله در هر درخواست.` };
  const seen = new Set<string>();
  const queries: ReadingQuery[] = [];
  for (const it of items) {
    const sentence = asString((it as any)?.sentence).trim();
    if (!sentence) return { error: "جملهٔ خالی." };
    if (sentence.length > READINGS_LIMITS.maxSentenceChars) return { error: `جمله بیش از ${READINGS_LIMITS.maxSentenceChars} نویسه است.` };
    const ctx = asString((it as any)?.context).trim().slice(-READINGS_LIMITS.maxContextChars) || undefined;
    const qs = asArray((it as any)?.queries);
    if (!qs.length) return { error: "هر جمله دست‌کم یک پرسش خوانش لازم دارد." };
    if (qs.length > READINGS_LIMITS.maxQueriesPerSentence) return { error: `حداکثر ${READINGS_LIMITS.maxQueriesPerSentence} پرسش در هر جمله.` };
    for (const q of qs) {
      const c = cleanQuery(q, sentence, ctx, seen);
      if (typeof c === "string") return { error: c };
      queries.push(c);
    }
  }
  return { queries, wantGlossFa: body?.want_gloss_fa === true };
}

/** reading_queries of /v1/translate: [{id, sentence, surface, candidates}] (flat; sentence ⊂ text). */
export function validateTranslateQueries(raw: unknown, text: string): { queries: ReadingQuery[] } | { error: string } {
  const arr = asArray(raw);
  if (arr.length > READINGS_LIMITS.maxTranslateQueries) return { error: `حداکثر ${READINGS_LIMITS.maxTranslateQueries} پرسش خوانش همراه ترجمه.` };
  const seen = new Set<string>();
  const queries: ReadingQuery[] = [];
  for (const q of arr) {
    const sentence = asString((q as any)?.sentence).trim();
    if (!sentence || sentence.length > READINGS_LIMITS.maxSentenceChars || !text.includes(sentence)) {
      return { error: "جملهٔ هر پرسش خوانش باید عیناً بخشی از متن ترجمه باشد." };
    }
    const c = cleanQuery(q, sentence, undefined, seen);
    if (typeof c === "string") return { error: c };
    queries.push(c);
  }
  return { queries };
}

function queryLines(queries: ReadingQuery[], wantGlossFa: boolean): string {
  return queries
    .map((q) => {
      const cands = q.candidates
        .map((c) => `${c.reading}${c.romaji ? ` (${c.romaji})` : ""}${wantGlossFa && c.glosses?.length ? ` — glosses: ${c.glosses.join("; ")}` : ""}`)
        .join(" | ");
      return `- id=${q.id}\n  sentence: ${q.sentence}${q.context ? `\n  previous text: ${q.context}` : ""}\n  word: ${q.surface}\n  candidates: ${cands}`;
    })
    .join("\n");
}

const RULES = `READING RULES
- Each query is a word whose written form has several dictionary readings (JMdict). Decide which reading the word has IN ITS SENTENCE (grammar, collocation, meaning, register, previous text).
- "reading" MUST be one of that query's candidates, copied exactly (hiragana). Never write any other reading, never combine candidates.
- confidence: "high" when the sentence makes it clear; "medium" when one reading is clearly more natural; "low" when the context genuinely allows several — still pick the most likely one and say in reason_fa what is missing.
- reason_fa: one short Persian sentence naming the contextual clue (Japanese words stay in Japanese script). When it states what the word means, use the dictionary meaning exactly (see MEANING PRECISION).

${MEANING_PRECISION}

${UNCENSORED_RULE}`;
const GLOSS_RULES = `- gloss_fa: for EVERY candidate that has glosses, a short Persian rendering (2–8 words) that is a FAITHFUL TRANSLATION of exactly those English glosses: same meaning, same strength, nothing added, nothing shifted (glosses "raw food; perishables" → «خوراکی خام؛ فاسدشدنی», never «فاسد» or «رو به خرابی»). Translate the glosses, not your idea of the word or of this sentence. Candidates without glosses get no gloss_fa entry.`;

function answerShape(wantGlossFa: boolean): string {
  return `{"id": "<query id>", "reading": "<one candidate>", "confidence": "high|medium|low", "reason_fa": "<short Persian reason>"${wantGlossFa ? ', "gloss_fa": [{"reading": "<candidate>", "fa": "<Persian gloss>"}]' : ""}}`;
}

function answerSchema(wantGlossFa: boolean): Record<string, unknown> {
  const props: Record<string, unknown> = {
    id: { type: "STRING" },
    reading: { type: "STRING" },
    confidence: { type: "STRING", enum: ["high", "medium", "low"] },
    reason_fa: { type: "STRING" },
  };
  if (wantGlossFa) {
    props.gloss_fa = {
      type: "ARRAY",
      items: { type: "OBJECT", properties: { reading: { type: "STRING" }, fa: { type: "STRING" } }, required: ["reading", "fa"] },
    };
  }
  return { type: "ARRAY", items: { type: "OBJECT", properties: props, required: ["id", "reading", "confidence", "reason_fa"], propertyOrdering: Object.keys(props) } };
}

export function buildReadingsPrompt(queries: ReadingQuery[], wantGlossFa: boolean): Prompt {
  const system = `You are an expert in Japanese readings (読み方) helping a Persian-speaking learner whose romaji tool shows every possible reading of a word.\n\n${RULES}${wantGlossFa ? "\n" + GLOSS_RULES : ""}`;
  const user = `QUERIES:\n${queryLines(queries, wantGlossFa)}\n\nReturn ONLY one JSON object, no markdown fences:\n{"readings": [${answerShape(wantGlossFa)}]}\nOne entry per query id.`;
  return {
    system,
    user,
    schema: { type: "OBJECT", properties: { readings: answerSchema(wantGlossFa) }, required: ["readings"] },
  };
}

/** Add reading queries to a translation prompt (answered in the same call, key "readings"). */
export function withReadingQueries(p: Prompt, queries: ReadingQuery[], wantGlossFa: boolean): Prompt {
  if (!queries.length) return p;
  const block = `\n\nREADING QUERIES (in addition to the translation)\n${RULES}${wantGlossFa ? "\n" + GLOSS_RULES : ""}\n${queryLines(queries, wantGlossFa)}\nAdd one more key to your JSON object: "readings": [${answerShape(wantGlossFa)}] — one entry per query id.`;
  let schema = p.schema;
  if (schema && typeof schema === "object" && (schema as any).properties) {
    const s = schema as any;
    schema = { ...s, properties: { ...s.properties, readings: answerSchema(wantGlossFa) }, propertyOrdering: [...(s.propertyOrdering ?? Object.keys(s.properties)), "readings"] };
  }
  return { ...p, user: p.user + block, schema };
}

/** Validate the model's answers against the queries. Non-candidate readings are rejected. */
export function checkAnswers(raw: unknown, queries: ReadingQuery[], wantGlossFa: boolean): { answers: ReadingAnswer[]; rejected: string[] } {
  const byId = new Map<string, any>();
  for (const a of asArray(raw)) {
    const id = asString((a as any)?.id).trim();
    if (id && !byId.has(id)) byId.set(id, a);
  }
  const rejected: string[] = [];
  const answers = queries.map((q): ReadingAnswer => {
    const a = byId.get(q.id);
    const cands = new Set(q.candidates.map((c) => c.reading));
    let reading: string | null = a ? toHiragana(asString(a.reading).trim()) : null;
    if (reading !== null && !cands.has(reading)) {
      rejected.push(q.id);
      reading = null;
    }
    const conf = asString(a?.confidence);
    const gloss_fa: Record<string, string> = {};
    if (wantGlossFa && a) {
      for (const g of asArray(a.gloss_fa)) {
        const r = toHiragana(asString((g as any)?.reading).trim());
        const fa = normalizePersian(asString((g as any)?.fa).trim()).slice(0, READINGS_LIMITS.maxGlossFaChars);
        const cand = q.candidates.find((c) => c.reading === r);
        if (cand?.glosses?.length && fa && !gloss_fa[r]) gloss_fa[r] = fa;
      }
    }
    return {
      id: q.id,
      reading,
      confidence: reading === null ? "low" : conf === "high" || conf === "medium" ? conf : "low",
      reason_fa: reading === null ? "" : normalizePersian(asString(a?.reason_fa).trim()).slice(0, 300),
      gloss_fa,
    };
  });
  return { answers, rejected };
}

/** Pull "readings" out of a translation's raw model text (undefined → none answered). */
export function parseReadingAnswers(text: string, queries: ReadingQuery[], wantGlossFa: boolean) {
  if (!queries.length) return { answers: [] as ReadingAnswer[], rejected: [] as string[] };
  const j = parseModelJson(text);
  return checkAnswers(j?.readings, queries, wantGlossFa);
}

export async function handleReadings(body: unknown, router: Router, requestId: string): Promise<Result> {
  const v = validateReadingsBody(body);
  if ("error" in v) {
    const e = makeError("bad_request", v.error);
    e.message_fa = v.error;
    return { status: 400, body: errorBody(e, requestId) };
  }
  const parse = (text: string) => {
    const j = parseModelJson(text);
    if (!j || !Array.isArray(j.readings)) return undefined;
    return checkAnswers(j.readings, v.queries, v.wantGlossFa);
  };
  try {
    const r = await router.run(buildReadingsPrompt(v.queries, v.wantGlossFa), parse, { timeoutMs: LIMITS.smallTimeoutMs });
    return {
      status: 200,
      body: {
        request_id: requestId,
        results: r.value.answers,
        rejected: r.value.rejected,
        ai: true,
        label_fa: "خوانش و معنی کوتاه با هوش مصنوعی انتخاب شده‌اند؛ فقط از میان خوانش‌های JMdict.",
        provider: { id: "gemini", model: r.model.id },
      },
    };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    return { status: KINDS[err.kind].http || 502, body: errorBody(err, requestId) };
  }
}
