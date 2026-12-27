// POST /v1/translate — chunking, context carry-over, QA, reassembly. Never drops a chunk silently.

import { KV_KEYS, LIMITS, MODEL_CATALOG, PROMPT_VERSION } from "./config";
import { MASK_RETRY_HINT, newMasks } from "./uncensored";
import { noteContradicts, softenedHint, softenedTerms } from "./fidelity";
import type { KVLike } from "./env";
import { type ClassifiedError, errorBody, KINDS, makeError } from "./errors";
import { alignLineStructure, chunkText, countNonEmptyLines, joinSeparator, type Chunk } from "./chunker";
import { detectLanguage, type Lang } from "./detect";
import { asArray, asString, parseModelJson } from "./jsonparse";
import { normalizePersianDeep } from "./persian";
import { buildTranslatePrompt, type TranslateTask } from "./prompts";
import { parseReadingAnswers, validateTranslateQueries, withReadingQueries, type ReadingAnswer, type ReadingQuery } from "./readings";
import { Router, RouterError } from "./router";
import { recordCacheHit, recordKvWrite, kvWritesToday } from "./stats";
import { clipEnd, sha256Hex } from "./util";
import { explainLangOf, say, TRANSLATE_EXPLAIN, withExplainLang } from "./explain_lang";

export interface Note {
  type: string;
  span: string;
  note_fa: string;
}
export interface Uncertainty {
  span: string;
  possible_meanings_fa: string[];
  chosen: string;
  reason_fa: string;
}
interface Gloss {
  source: string;
  target: string;
}

interface PieceOut {
  translation: string;
  literal: string | null;
  notes: Note[];
  uncertainty: Uncertainty[];
  glossary: Gloss[];
  model: string;
  readings?: ReadingAnswer[];
  /** Softening-detector issue ids still present (every model softened). */
  issues?: string[];
}

export interface ChunkOut {
  index: number;
  source: string;
  translation_natural: string | null;
  translation_literal: string | null;
  notes_fa: string[];
  notes: Note[];
  model: string | null;
  error: { kind: string; message_fa: string; fix_fa: string } | null;
}

export interface TranslateBody {
  text?: unknown;
  direction?: unknown;
  mode?: unknown;
  register?: unknown;
  want_literal?: unknown;
  /** Ambiguous words from the app's romaji engine, answered in the same model call (see readings.ts). */
  reading_queries?: unknown;
  want_gloss_fa?: unknown;
  /** "ja" = explanations (notes, uncertainty reasons, warnings) in Japanese, for the Japanese-speaker side. Default "fa". */
  explain_lang?: unknown;
  learner?: unknown;
}

export interface Result {
  status: number;
  body: unknown;
}

function bad(msg: string, requestId: string): Result {
  const e = makeError("bad_request", msg);
  e.message_fa = msg;
  return { status: 400, body: errorBody(e, requestId) };
}

/** Turn raw model JSON into a validated piece, or undefined (→ router retries). */
export function parseTranslation(text: string, wantLiteral: boolean, direction: "ja-fa" | "fa-ja"): Omit<PieceOut, "model"> | undefined {
  const j = parseModelJson(text);
  if (!j) return undefined;
  const translation = asString(j.translation ?? j.translation_natural ?? j.japanese).trim();
  if (!translation) return undefined;
  const litKey = direction === "ja-fa" ? "literal" : "back_translation_fa";
  const literalRaw = asString(j[litKey] ?? j.translation_literal ?? "").trim();
  const notes: Note[] = asArray(j.notes)
    .map((n: any) => (typeof n === "string" ? { type: "other", span: "", note_fa: n } : { type: asString(n?.type || "other"), span: asString(n?.span), note_fa: asString(n?.note_fa ?? n?.note) }))
    .filter((n) => n.note_fa.trim());
  const uncertainty: Uncertainty[] = asArray(j.uncertainty)
    .map((u: any) => ({
      span: asString(u?.span),
      possible_meanings_fa: asArray(u?.possible_meanings_fa).map(asString).filter(Boolean),
      chosen: asString(u?.chosen),
      reason_fa: asString(u?.reason_fa ?? u?.reason),
    }))
    .filter((u) => u.span || u.possible_meanings_fa.length);
  const glossary: Gloss[] = asArray(j.glossary)
    .map((g: any) => ({ source: asString(g?.source), target: asString(g?.target) }))
    .filter((g) => g.source && g.target);
  // The Persian fixer runs on Persian fields only. In fa→ja the translation and the glossary targets are Japanese
  // (its punctuation rule would eat spaces before "!"/":"/")" in mixed text); in ja→fa the glossary sources are.
  const fa = <T>(v: T): T => normalizePersianDeep(v);
  const literal = wantLiteral ? literalRaw || null : null;
  if (direction === "fa-ja") {
    return {
      translation,
      literal: literal && fa(literal),
      notes: fa(notes),
      uncertainty: fa(uncertainty),
      glossary: glossary.map((g) => ({ source: fa(g.source), target: g.target })),
    };
  }
  return {
    translation: fa(translation),
    literal: literal && fa(literal),
    notes: fa(notes),
    uncertainty: fa(uncertainty),
    glossary: glossary.map((g) => ({ source: g.source, target: fa(g.target) })),
  };
}

/** Drops notes that claim a rendering the translation does not contain (e.g. a note saying «اسب‌احمق» for スズメ). */
export function truthfulNotes(notes: Note[], source: string, translation: string, literal: string | null, direction: "ja-fa" | "fa-ja"): Note[] {
  return notes.filter((n) => !noteContradicts(n.note_fa, source, translation, literal, direction));
}

function ratioBounds(direction: "ja-fa" | "fa-ja"): [number, number] {
  return direction === "ja-fa" ? [0.7, 6] : [0.15, 1.6];
}

/** Content-loss suspicion for one piece. */
function qaPiece(source: string, translation: string, direction: "ja-fa" | "fa-ja") {
  const src = countNonEmptyLines(source);
  const tr = countNonEmptyLines(translation);
  const ratio = translation.length / Math.max(1, source.length);
  const [lo, hi] = ratioBounds(direction);
  const linesShort = src >= 2 && tr < src;
  const severe = (src >= 3 && tr < src * 0.7) || (source.length >= 40 && ratio < lo);
  return { src, tr, ratio, linesShort, ratioOff: source.length >= 40 && (ratio < lo || ratio > hi), severe };
}

export interface TranslateDeps {
  kv: KVLike;
  router: Router;
  requestId: string;
  kvWriteBudget: number;
}

export async function handleTranslate(input: TranslateBody, d: TranslateDeps): Promise<Result> {
  const t0 = Date.now();
  // ---------- validate ----------
  if (typeof input.text !== "string" || !input.text.trim()) return bad("متن خالی است.", d.requestId);
  const text = input.text;
  if (text.length > LIMITS.maxTextChars) return bad(`متن بیش از ${LIMITS.maxTextChars} نویسه است؛ آن را در چند بخش بفرستید.`, d.requestId);
  const dirIn = (input.direction ?? "auto") as string;
  if (!["auto", "ja-fa", "fa-ja"].includes(dirIn)) return bad("direction باید auto، ja-fa یا fa-ja باشد.", d.requestId);
  const mode = ((input.mode ?? "standard") as string) === "manga" ? "manga" : "standard";
  if (input.mode !== undefined && !["standard", "manga"].includes(input.mode as string)) return bad("mode باید standard یا manga باشد.", d.requestId);
  const register = input.register === "casual" ? "casual" : "formal";
  const wantLiteral = input.want_literal === true;
  let readingQueries: ReadingQuery[] = [];
  if (input.reading_queries !== undefined) {
    const v = validateTranslateQueries(input.reading_queries, typeof input.text === "string" ? input.text : "");
    if ("error" in v) return bad(v.error, d.requestId);
    readingQueries = v.queries;
  }
  const wantGlossFa = input.want_gloss_fa === true;
  const ex = explainLangOf(input);

  const detected: Lang | null = detectLanguage(text);
  const warnings: string[] = [];
  let direction: "ja-fa" | "fa-ja";
  if (dirIn === "auto") {
    if (!detected) return bad("زبان متن تشخیص داده نشد. فقط ژاپنی و فارسی پشتیبانی می‌شود.", d.requestId);
    direction = detected === "ja" ? "ja-fa" : "fa-ja";
  } else {
    direction = dirIn as "ja-fa" | "fa-ja";
    const expected = direction === "ja-fa" ? "ja" : "fa";
    if (detected && detected !== expected) warnings.push(say(ex, `به نظر می‌رسد متن ${detected === "ja" ? "ژاپنی" : "فارسی"} است ولی جهت ترجمه ${direction} انتخاب شده است.`, `文は${detected === "ja" ? "日本語" : "ペルシア語"}のようですが、翻訳の向きは ${direction} になっています。`));
  }
  const target: "fa" | "ja" = direction === "ja-fa" ? "fa" : "ja";

  // ---------- cache ----------
  const cacheKey = KV_KEYS.cachePrefix + (await sha256Hex(`${PROMPT_VERSION}|${direction}|${mode}|${direction === "fa-ja" ? register : "-"}|${wantLiteral ? 1 : 0}|${ex === "ja" ? "xja|" : ""}${text}`));
  try {
    const hit = await d.kv.get(cacheKey);
    if (hit) {
      recordCacheHit();
      const body = JSON.parse(hit);
      return { status: 200, body: { ...body, readings: cachedReadings(body.readings, readingQueries), request_id: d.requestId, cached: true } };
    }
  } catch {
    /* cache miss */
  }

  // ---------- chunk + translate ----------
  const chunks = chunkText(text, wantLiteral ? LIMITS.chunkCharsWithLiteral : LIMITS.chunkChars);
  const long = chunks.length > 1;
  const glossary = new Map<string, string>();
  const out: ChunkOut[] = [];
  const uncertainty: Uncertainty[] = [];
  const modelsUsed: Record<string, number> = {};
  let fatal: ClassifiedError | null = null;
  let softenedLeft = false;
  let prev: { source: string; translation: string } | null = null;
  const errors: ClassifiedError[] = [];

  // Each reading query rides with the chunk that contains its sentence (else the first chunk).
  const queriesFor = (source: string, first: boolean) =>
    readingQueries.filter((q) => source.includes(q.sentence) || (first && !chunks.some((c) => c.source.includes(q.sentence))));
  const readingAnswers = new Map<string, ReadingAnswer>();
  const translatePiece = async (source: string, retryHint: string | undefined, depth: number, queries: ReadingQuery[] = []): Promise<PieceOut> => {
    const task: TranslateTask = {
      direction, mode, register, wantLiteral, source,
      isPartOfLongText: long || depth > 0,
      contextSource: prev ? clipEnd(prev.source, LIMITS.contextChars) : undefined,
      contextTranslation: prev ? clipEnd(prev.translation, Math.round(LIMITS.contextChars * 1.6)) : undefined,
      glossary: [...glossary].slice(0, 40).map(([s, t]) => ({ source: s, target: t })),
      retryHint,
    };
    try {
      const r = await d.router.run(
        withExplainLang(withReadingQueries(buildTranslatePrompt(task), queries, wantGlossFa), ex, TRANSLATE_EXPLAIN.fields, TRANSLATE_EXPLAIN.keep),
        (txt) => {
          const p = parseTranslation(txt, wantLiteral, direction);
          return p && { ...p, readings: parseReadingAnswers(txt, queries, wantGlossFa).answers };
        },
        { timeoutMs: LIMITS.translateTimeoutMs },
        undefined,
        (p) => {
          const lost = softenedTerms(source, p.translation, direction);
          return lost.length ? { issues: lost.map((l) => l.id), hint: softenedHint(lost) } : null;
        },
      );
      const v = r.value;
      return {
        ...v,
        notes: truthfulNotes(v.notes, source, v.translation, v.literal, direction),
        issues: r.issues,
        translation: alignLineStructure(source, v.translation),
        literal: v.literal === null ? null : alignLineStructure(source, v.literal),
        model: r.model.id,
      };
    } catch (e) {
      // Output too long for the model → split this piece in two and translate the halves.
      if (e instanceof RouterError && e.final.detail === "truncated" && depth < 2 && source.length > 200) {
        const halves = chunkText(source, Math.ceil(source.length / 2) + 20);
        const parts: PieceOut[] = [];
        for (const h of halves) parts.push(await translatePiece(h.source, retryHint, depth + 1, queries.filter((q) => h.source.includes(q.sentence))));
        const sepT = (i: number) => (i === 0 ? "" : joinSeparator(halves[i].sep_before, target));
        return {
          translation: parts.map((p, i) => sepT(i) + p.translation).join(""),
          literal: wantLiteral ? parts.map((p, i) => (i === 0 ? "" : joinSeparator(halves[i].sep_before, "fa")) + (p.literal ?? "")).join("") : null,
          notes: parts.flatMap((p) => p.notes),
          uncertainty: parts.flatMap((p) => p.uncertainty),
          glossary: parts.flatMap((p) => p.glossary),
          readings: parts.flatMap((p) => p.readings ?? []),
          issues: parts.flatMap((p) => p.issues ?? []),
          model: parts[0].model,
        };
      }
      throw e;
    }
  };

  for (const c of chunks) {
    if (fatal) {
      out.push(failedChunk(c, fatal));
      continue;
    }
    try {
      const cq = queriesFor(c.source, c.index === 0);
      let piece = await translatePiece(c.source, undefined, 0, cq);
      let qa = qaPiece(c.source, piece.translation, direction);
      if (qa.severe) {
        // One corrective retry; keep whichever attempt is more complete.
        try {
          const hint = `A previous attempt returned only ${qa.tr} lines for ${qa.src} source lines (or was far too short). Translate EVERY line of SOURCE completely; one output line per source line.`;
          const again = await translatePiece(c.source, hint, 0, cq);
          const qa2 = qaPiece(c.source, again.translation, direction);
          if (qa2.tr > qa.tr || (qa2.tr === qa.tr && again.translation.length > piece.translation.length)) {
            piece = again;
            qa = qa2;
          }
        } catch {
          /* keep first attempt */
        }
      }
      // SPEC §3: a translation with words the model masked (ク○, f***) gets one corrective retry.
      const masked = (pc: PieceOut) => newMasks(c.source, pc.translation).length + newMasks(c.source, pc.literal).length;
      if (masked(piece)) {
        try {
          const again = await translatePiece(c.source, MASK_RETRY_HINT, 0, cq);
          if (masked(again) < masked(piece)) piece = again;
        } catch {
          /* keep first attempt */
        }
        if (masked(piece)) warnings.push(say(ex, `بخش ${c.index + 1}: مدل بعضی واژه‌ها را با علامت پوشانده بود (سانسور)؛ این خلاف قاعده‌ی برنامه است. دوباره امتحان کنید یا مدل دیگری را اول بگذارید.`, `${c.index + 1}番目の部分：モデルが一部の言葉を記号でかくしました（検閲）。このアプリのルールに反します。もう一度ためすか、別のモデルを先にしてください。`));
      }
      if (piece.issues?.length) softenedLeft = true;
      if (piece.issues?.length) warnings.push(say(ex, `بخش ${c.index + 1}: ممکن است بعضی واژه‌های رکیک/صریح ملایم‌تر یا حذف شده باشند (${piece.issues.join("، ")})؛ همه‌ی مدل‌ها امتحان شدند و کامل‌ترین ترجمه آمده است.`, `${c.index + 1}番目の部分：下品な言葉や露骨な言葉が弱められたり、ぬけたりしているかもしれません（${piece.issues.join("、")}）。すべてのモデルをためし、いちばん完全な翻訳を出しています。`));
      if (qa.linesShort) warnings.push(say(ex, `بخش ${c.index + 1}: تعداد خطوط ترجمه (${qa.tr}) کمتر از متن اصلی (${qa.src}) است؛ ممکن است خطی ادغام یا جا افتاده باشد. متن اصلی را با ترجمه مقایسه کنید.`, `${c.index + 1}番目の部分：翻訳の行数（${qa.tr}）が元の文（${qa.src}）より少ないです。行がまとめられたか、ぬけたかもしれません。元の文とくらべてください。`));
      if (qa.ratioOff) warnings.push(say(ex, `بخش ${c.index + 1}: طول ترجمه نسبت به متن اصلی غیرعادی است (نسبت ${qa.ratio.toFixed(2)})؛ احتمال جاافتادگی یا افزوده شدن مطلب هست.`, `${c.index + 1}番目の部分：元の文とくらべて翻訳の長さがふつうではありません（比 ${qa.ratio.toFixed(2)}）。ぬけや付け足しがあるかもしれません。`));
      modelsUsed[piece.model] = (modelsUsed[piece.model] ?? 0) + 1;
      for (const g of piece.glossary) if (!glossary.has(g.source)) glossary.set(g.source, g.target);
      uncertainty.push(...piece.uncertainty);
      for (const a of piece.readings ?? []) if (!readingAnswers.has(a.id) || readingAnswers.get(a.id)!.reading === null) readingAnswers.set(a.id, a);
      out.push({
        index: c.index,
        source: c.source,
        translation_natural: piece.translation,
        translation_literal: piece.literal,
        notes_fa: piece.notes.map((n) => (n.span ? `${n.span}: ${n.note_fa}` : n.note_fa)),
        notes: piece.notes,
        model: piece.model,
        error: null,
      });
      prev = { source: c.source, translation: piece.translation };
    } catch (e) {
      const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
      errors.push(err);
      out.push(failedChunk(c, err));
      prev = null;
      if (!KINDS[err.kind].try_next || err.detail === "budget") fatal = err;
    }
  }

  // ---------- assemble ----------
  const okCount = out.filter((c) => c.translation_natural !== null).length;
  for (const c of out) if (c.translation_natural === null) warnings.push(say(ex, `بخش ${c.index + 1} ترجمه نشد (${c.error?.message_fa ?? "خطا"}). متن اصلی این بخش در خروجی هست و می‌توانید دوباره امتحان کنید.`, `${c.index + 1}番目の部分は翻訳できませんでした（${c.error?.kind ?? "エラー"}）。この部分の元の文は結果に入っています。もう一度ためせます。`));

  if (okCount === 0) {
    const err = errors[0] ?? makeError("unknown", "no chunk translated");
    return { status: KINDS[err.kind].http || 502, body: { ...errorBody(err, d.requestId), chunks: out } };
  }

  const join = (pick: (c: ChunkOut) => string | null, lang: "fa" | "ja") =>
    out.map((c, i) => (i === 0 ? "" : joinSeparator(chunks[i].sep_before, lang)) + (pick(c) ?? say(ex, `⟦بخش ${c.index + 1} ترجمه نشد⟧`, `⟦${c.index + 1}番目の部分は未翻訳⟧`))).join("");
  const natural = join((c) => c.translation_natural, target);
  // literal is Persian in both directions (fa-ja: literal Persian back-translation of the Japanese)
  const literal = wantLiteral ? join((c) => (c.translation_natural === null ? null : c.translation_literal ?? ""), "fa") : null;
  const srcLen = out.filter((c) => c.translation_natural !== null).reduce((a, c) => a + c.source.length, 0);
  const trLen = out.reduce((a, c) => a + (c.translation_natural?.length ?? 0), 0);
  const primary = Object.entries(modelsUsed).sort((a, b) => b[1] - a[1])[0]?.[0] ?? null;

  const body = {
    request_id: d.requestId,
    ...(ex === "ja" ? { explain_lang: "ja" } : {}),
    detected: detected ?? (direction === "ja-fa" ? "ja" : "fa"),
    direction,
    mode,
    register: direction === "fa-ja" ? register : null,
    source_text: text,
    chunks: out,
    translation_natural: natural,
    translation_literal: literal,
    japanese_text: direction === "ja-fa" ? text : natural,
    uncertainty,
    // Answers to reading_queries (null reading = not answered or rejected: not one of the candidates).
    readings: readingQueries.map((q) => readingAnswers.get(q.id) ?? { id: q.id, reading: null, confidence: "low", reason_fa: "", gloss_fa: {} }),
    qa: {
      all_chunks_returned: okCount === out.length,
      chunks_total: out.length,
      chunks_ok: okCount,
      length_ratio: Number((trLen / Math.max(1, srcLen)).toFixed(3)),
      warnings_fa: warnings,
    },
    provider: { id: "gemini", model: primary, label_fa: MODEL_CATALOG.find((m) => m.id === primary)?.label_fa ?? primary },
    providers_used: modelsUsed,
    router_events: d.router.events,
    cached: false,
    elapsed_ms: Date.now() - t0,
  };

  // ---------- cache (only complete results; respects the free-plan KV write budget) ----------
  // A softened answer (every model euphemized something) is not cached, so a later request tries again.
  if (okCount === out.length && !softenedLeft) {
    try {
      if ((await kvWritesToday(d.kv)) < d.kvWriteBudget) {
        await d.kv.put(cacheKey, JSON.stringify(body), { expirationTtl: LIMITS.cacheTtlSec });
        recordKvWrite();
      }
    } catch {
      /* KV full or write limit: skip caching */
    }
  }
  return { status: 200, body };
}

/** Readings stored with a cached translation, for the queries of this request (same id and candidates). */
function cachedReadings(stored: unknown, queries: ReadingQuery[]): ReadingAnswer[] {
  const arr = Array.isArray(stored) ? (stored as ReadingAnswer[]) : [];
  return queries.map((q) => {
    const a = arr.find((x) => x && x.id === q.id && x.reading !== null && q.candidates.some((c) => c.reading === x.reading));
    return a ?? { id: q.id, reading: null, confidence: "low", reason_fa: "", gloss_fa: {} };
  });
}

function failedChunk(c: Chunk, err: ClassifiedError): ChunkOut {
  return {
    index: c.index,
    source: c.source,
    translation_natural: null,
    translation_literal: null,
    notes_fa: [],
    notes: [],
    model: null,
    error: { kind: err.kind, message_fa: err.message_fa, fix_fa: err.fix_fa },
  };
}
