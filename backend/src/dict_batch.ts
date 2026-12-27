// POST /v1/dictionary/batch — Persian glosses for many JMdict entries in one model call.
//
// Used by the offline pre-translation job (tools/dict_fa/translate.py, workflow dict-fa.yml), not by the app.
// The caller sends the JMdict senses it has; the model returns exactly one Persian line per sense. Entries whose
// answer does not validate (wrong sense count, empty line, no Persian letters, Latin words that are not in the
// English) are listed in `rejected` instead of being returned, so nothing invented or half-translated gets through.

import { errorBody, KINDS, makeError } from "./errors";
import { asArray, asString, asStringArray, parseModelJson } from "./jsonparse";
import { normalizePersian } from "./persian";
import { buildDictBatchPrompt } from "./prompts";
import { Router, RouterError } from "./router";
import type { Result } from "./translate";

export const DICT_BATCH_MAX_ENTRIES = 100;
export const DICT_BATCH_MAX_CHARS = 60000;
const DICT_BATCH_TIMEOUT_MS = 120000;

export interface BatchSense {
  pos: string[];
  misc: string[];
  gloss: string[];
}
export interface BatchEntry {
  id: number;
  w: string;
  r: string;
  senses: BatchSense[];
}

export function normalizeBatch(input: unknown): BatchEntry[] | null {
  const raw = asArray((input as { entries?: unknown })?.entries);
  if (!raw.length || raw.length > DICT_BATCH_MAX_ENTRIES) return null;
  const out: BatchEntry[] = [];
  const seen = new Set<number>();
  for (const e of raw as any[]) {
    const id = Number(e?.id);
    if (!Number.isInteger(id) || id <= 0 || seen.has(id)) return null;
    seen.add(id);
    const senses = asArray(e?.senses).map((s: any) => ({ pos: asStringArray(s?.pos), misc: asStringArray(s?.misc), gloss: asStringArray(s?.gloss) }));
    if (!senses.length || senses.some((s) => !s.gloss.length)) return null;
    out.push({ id, w: asString(e?.w), r: asString(e?.r), senses });
  }
  return out;
}

const PERSIAN_LETTER = /[\u0621-\u064A\u067E\u0686\u0698\u06A9\u06AF\u06CC\u0622]/u;
const LATIN_WORD = /[A-Za-z][A-Za-z0-9.+\-']*/g;

/** Cleans one Persian line (orthography, harakat, stray punctuation). */
export function cleanFa(s: string): string {
  let t = normalizePersian(s)
    .replace(/[\u064B-\u0652\u0670]/g, "") // harakat
    .replace(/\u0640/g, "") // tatweel
    .replace(/[\r\n\t]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  t = t.replace(/^(?:\d+[.)]\s+|[-–—•*]\s*)/u, ""); // "1. " / "- " list prefixes
  t = t.replace(/\s*[;؛]\s*/gu, "، ").replace(/\s*,\s*(?=[\u0600-\u06FF])/gu, "، "); // one separator inside a sense: «، »
  return t.replace(/^[\s.،؛;,:]+|[\s.،؛;,:]+$/gu, "").trim();
}

/** Why a sense's Persian line is not acceptable, or null when it is. Latin words are allowed only when the same
 * word appears in that sense's English (abbreviations and proper terms such as CD, DNA, OK). */
export function faLineProblem(fa: string, gloss: string[]): string | null {
  if (!fa) return "empty";
  if (!PERSIAN_LETTER.test(fa)) {
    // A line of only Latin/digits is fine when it repeats a term of the English (e.g. "CD", "DVD").
    const words = fa.match(LATIN_WORD) ?? [];
    const en = gloss.join(" ").toLowerCase();
    if (words.length && words.every((w) => en.includes(w.toLowerCase()))) return null;
    return "no_persian";
  }
  const en = gloss.join(" ").toLowerCase();
  for (const w of fa.match(LATIN_WORD) ?? []) {
    if (!en.includes(w.toLowerCase())) return `latin:${w}`;
  }
  if (fa.length > 400) return "too_long";
  return null;
}

export function validateBatchAnswer(entries: BatchEntry[], answer: Record<string, unknown>) {
  const byId = new Map(entries.map((e) => [e.id, e]));
  const items: { id: number; fa: string[] }[] = [];
  const problems: { id: number; why: string }[] = [];
  const done = new Set<number>();
  for (const it of asArray(answer.items) as any[]) {
    const id = Number(it?.id);
    const e = byId.get(id);
    if (!e || done.has(id)) continue;
    const fa = asArray(it?.fa).map((x) => cleanFa(asString(x)));
    if (fa.length !== e.senses.length) {
      problems.push({ id, why: `senses ${fa.length}/${e.senses.length}` });
      continue;
    }
    const bad = fa.map((f, i) => faLineProblem(f, e.senses[i].gloss)).find((p) => p);
    if (bad) {
      problems.push({ id, why: bad });
      continue;
    }
    done.add(id);
    items.push({ id, fa });
  }
  for (const e of entries) if (!done.has(e.id) && !problems.some((p) => p.id === e.id)) problems.push({ id: e.id, why: "missing" });
  return { items, problems };
}

export async function handleDictBatch(input: Record<string, unknown>, router: Router, requestId: string): Promise<Result> {
  const bad = (fa: string) => {
    const e = makeError("bad_request", fa);
    e.message_fa = fa;
    return { status: 400, body: errorBody(e, requestId) };
  };
  if (JSON.stringify(input).length > DICT_BATCH_MAX_CHARS) return bad("دسته بیش از حد بزرگ است.");
  const entries = normalizeBatch(input);
  if (!entries) return bad(`entries باید ۱ تا ${DICT_BATCH_MAX_ENTRIES} واژه با id یکتا و senses/gloss باشد.`);

  // Parse: accept any object with an items array; per-entry validation happens below so one bad entry does not
  // throw away the whole batch. An answer with no valid entry at all counts as bad output (next model).
  const parse = (text: string) => {
    const j = parseModelJson(text);
    if (!j) return undefined;
    const v = validateBatchAnswer(entries, j);
    return v.items.length ? v : undefined;
  };
  try {
    const r = await router.run(buildDictBatchPrompt(entries), parse, { timeoutMs: DICT_BATCH_TIMEOUT_MS });
    return {
      status: 200,
      body: {
        request_id: requestId,
        items: r.value.items,
        rejected: r.value.problems,
        provider: { id: "gemini", model: r.model.id },
        router_events: router.events,
      },
    };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    return { status: KINDS[err.kind].http || 502, body: { ...errorBody(err, requestId), router_events: router.events } };
  }
}
