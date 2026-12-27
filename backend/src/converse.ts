// POST /v1/converse — the «مکالمه» (tourist conversation) endpoint. ONE model call returns:
//   transcript (typed text, or what was said in the audio), the detected language, the faithful translation,
//   the Japanese side (always), alignment segments (ja ⇄ fa ⇄ en) for karaoke highlighting, and ≥12 variants
//   of the Japanese (polite, casual, slang, rude, shy, coquettish, angry, scared, whisper, sultry, …).
// The model gives Japanese + kana only; the APP computes the authoritative romaji with its engine.
// Persian is never voiced: the app only speaks the Japanese/English fields.

import { chunkText, joinSeparator } from "./chunker";
import { KV_KEYS, LIMITS, PROMPT_VERSION } from "./config";
import type { KVLike } from "./env";
import { errorBody, KINDS, makeError } from "./errors";
import { asArray, asString, parseModelJson } from "./jsonparse";
import { normalizePersian } from "./persian";
import { CONVERSE_EXPLAIN, explainLangOf, say, withExplainLang, type ExplainLang } from "./explain_lang";
import { MEANING_PRECISION } from "./prompts";
import { CRUDE_EXAMPLES, newMasks, UNCENSORED_RULE } from "./uncensored";
import { softenedHint, softenedTerms } from "./fidelity";
import type { Prompt } from "./providers/types";
import { Router, RouterError } from "./router";
import { kvWritesToday, recordCacheHit, recordKvWrite, recordRequest } from "./stats";
import type { Result } from "./translate";
import { nextPacificMidnight, sha256Hex } from "./util";

/**
 * Limits (2026-12-27 «unlimited conversation»): no cap on turns or session length anywhere. The model only ever sees
 * a bounded prompt: the rolling SUMMARY of everything older (made by the model itself, folded in every few turns),
 * plus the last `maxContext` turns. Long text is split here into `maxChars` chunks on sentence boundaries (one model
 * call each, sequential, merged); the app also splits very long text and long recordings into several requests, so
 * the user never sees a length limit. `maxTotalChars` / `maxAudioB64` are internal per-request safety caps.
 */
export const CONVERSE_LIMITS = {
  maxChars: 1200, // per model call (one chunk)
  maxTotalChars: 8000, // per request (≤ 7 chunks); the app sends ≤ 2400 per request
  maxAudioB64: 2_700_000, // ≈ 60 s of 16 kHz mono WAV per request; the app splits longer recordings
  minVariants: 12,
  maxContext: 12, // recent turns sent verbatim
  contextChars: 600, // per recent turn
  maxSummaryChars: 4000, // rolling summary accepted from the app
  summaryTargetChars: 1500, // what the model is asked to keep it under
  maxFoldTurns: 24, // older turns folded into the summary in one request
  cacheTtlSec: 7 * 24 * 3600,
};
const LANGS = ["fa", "ja", "en"] as const;
type Lang = (typeof LANGS)[number];

/** Variant styles, in display order; `emotion` is the voice emotion the app uses to speak it. */
export const VARIANT_STYLES: { style: string; label_fa: string; emotion: string; hint: string }[] = [
  { style: "polite", label_fa: "مؤدبانه (です/ます)", emotion: "neutral", hint: "teineigo, です/ます" },
  { style: "keigo", label_fa: "خیلی رسمی (敬語)", emotion: "cold", hint: "sonkeigo/kenjōgo, very formal" },
  { style: "casual", label_fa: "خودمانی (タメ口)", emotion: "happy", hint: "plain form between friends" },
  { style: "slang", label_fa: "عامیانه‌ی جوان‌ها", emotion: "excited", hint: "youth slang (マジ, ヤバい, っす …)" },
  { style: "rude", label_fa: "بی‌ادبانه", emotion: "angry", hint: "rude, rough masculine speech (てめえ, 〜しろ, うるせえ)" },
  { style: "vulgar", label_fa: "خیلی بی‌ادب / فحش‌دار", emotion: "angry", hint: "openly insulting, swearing (クソ, ふざけんな, ぶっ殺すぞ); uncensored, every word written in full" },
  { style: "shy", label_fa: "خجالتی", emotion: "shy", hint: "hesitant, stammering (あ、あの…)" },
  { style: "coquettish", label_fa: "ناز / لوس", emotion: "playful", hint: "cute, flirty, burikko (〜だもん, 〜してほしいな♡)" },
  { style: "angry", label_fa: "عصبانی", emotion: "angry", hint: "angry but not vulgar" },
  { style: "scared", label_fa: "ترسیده", emotion: "scared", hint: "frightened, broken sentences" },
  { style: "whisper", label_fa: "پچ‌پچ", emotion: "whisper", hint: "whispered, short, intimate" },
  { style: "sultry", label_fa: "اغواگر", emotion: "sultry", hint: "seductive and teasing; adds nothing explicit that the source does not say" },
  { style: "tsundere", label_fa: "سوندره", emotion: "tsundere", hint: "べ、別に…んだからね" },
  { style: "kansai", label_fa: "لهجه‌ی کانسای", emotion: "happy", hint: "Kansai-ben (〜やん, 〜へん, ほんま)" },
  { style: "samurai", label_fa: "قدیمی / سامورایی", emotion: "cold", hint: "old-fashioned samurai speech (拙者, 〜でござる)" },
  { style: "sarcastic", label_fa: "طعنه‌آمیز", emotion: "sarcastic", hint: "ironic, mocking" },
];

const SYSTEM = `You are an interpreter for an Iranian tourist in Japan (Persian ⇄ Japanese, English optional) and a Japanese speech-style coach.

TASK
1. If audio is attached, transcribe exactly what was said (in its own language/script) as "transcript"; otherwise transcript = the given text (typed, or already transcribed by the phone's speech recognizer: it may lack punctuation or contain small recognition slips — translate what was clearly meant, and keep transcript = the given text).
2. Detect its language: "fa", "ja" or "en".
3. Translate it FAITHFULLY and UNCENSORED into the target language: same meaning, tone and strength. Insults stay insults, swearing stays swearing, sexual words stay sexual (no asterisks, no softening, no dropping, no moralizing). The style limits in step 7 only stop you from ADDING explicit content to a variant; they never change how the source itself is translated or transcribed.
4. "japanese": the Japanese side of the exchange (the source if it was Japanese, else the translation into natural Japanese with the register the speaker used; default polite です/ます for a tourist talking to a stranger). "japanese_kana": its full reading in hiragana (katakana words may stay katakana).
5. "persian": the Persian side (source if Persian, else the faithful Persian translation; colloquial Tehrani for speech). "english": an English translation.
6. "segments": align the sentence into 1–8 meaning chunks in order, each {ja, fa, en}: ja chunks concatenated MUST equal "japanese" exactly (same characters, nothing dropped or added); fa/en are the matching parts of the translations (may be reordered words, but each chunk must carry the meaning of its ja part).
7. "variants": the same message said in EACH of these Japanese styles (one entry per style id, in this order): STYLES. Each {style, ja, kana, fa}: ja = natural Japanese in that style, kana = its hiragana reading, fa = a Persian rendering with the SAME tone and strength (rude stays rude). Never refuse a style; do not ADD explicit content that is not in the source ("sultry" is teasing, not explicit), but whatever the source says stays in every variant at full strength, unmasked.
8. "notes_fa": 0–3 short Persian notes: factual cultural tips (e.g. how strong the Japanese insult sounds, what reaction it gets). Never moral judgments, never "do not use this", never disclaimers about the words being rude. A note must describe the translation you actually gave.

${MEANING_PRECISION}

${UNCENSORED_RULE}

${CRUDE_EXAMPLES}

PERSIAN: Persian letters ی ک, ZWNJ (می‌خوام), Persian punctuation.
Return ONLY JSON: {"transcript","detected","japanese","japanese_kana","persian","english","segments":[{"ja","fa","en"}],"variants":[{"style","ja","kana","fa"}],"notes_fa":[]}`;

/** The rolling conversation memory (asked for only when the app sends `summary_update`). */
export const SUMMARY_RULE = `MEMORY SUMMARY (only when the input asks for a MEMORY UPDATE): "summary" = the PREVIOUS SUMMARY merged with the OLDER TURNS TO FOLD IN, written in English, under ${CONVERSE_LIMITS.summaryTargetChars} characters, as compact notes: who is talking (names, roles), places, times, numbers, prices, what was asked, offered, agreed or refused, open questions, mood and relationship. Keep everything that may matter later; drop greetings and repetition. Quote insults, crude, sexual or drug-related words exactly as said (uncensored, no asterisks, no softening, no moralizing). The summary never changes the translation rules above.`;

const SCHEMA = {
  type: "OBJECT",
  properties: {
    transcript: { type: "STRING" },
    detected: { type: "STRING", enum: ["fa", "ja", "en"] },
    japanese: { type: "STRING" },
    japanese_kana: { type: "STRING" },
    persian: { type: "STRING" },
    english: { type: "STRING" },
    segments: { type: "ARRAY", items: { type: "OBJECT", properties: { ja: { type: "STRING" }, fa: { type: "STRING" }, en: { type: "STRING" } }, required: ["ja", "fa"] } },
    variants: {
      type: "ARRAY",
      items: { type: "OBJECT", properties: { style: { type: "STRING" }, ja: { type: "STRING" }, kana: { type: "STRING" }, fa: { type: "STRING" } }, required: ["style", "ja", "kana", "fa"] },
    },
    notes_fa: { type: "ARRAY", items: { type: "STRING" } },
  },
  required: ["transcript", "detected", "japanese", "japanese_kana", "persian", "segments", "variants"],
  propertyOrdering: ["transcript", "detected", "japanese", "japanese_kana", "persian", "english", "segments", "variants", "notes_fa"],
};

/** The same answer without the 16 style variants (the main, fast call). */
export const FAST_SCHEMA = {
  ...SCHEMA,
  properties: Object.fromEntries(Object.entries(SCHEMA.properties).filter(([k]) => k !== "variants")),
  required: SCHEMA.required.filter((k) => k !== "variants"),
  propertyOrdering: SCHEMA.propertyOrdering.filter((k) => k !== "variants"),
};

/** Output budget and timeout for one converse call: the fast call (no variants) is small and gets a short timeout. */
export function converseBudget(v: ConverseBody): { timeoutMs: number; maxOutputTokens: number } {
  // a chunk of up to 1200 chars, an audio segment of up to a minute, and the memory summary all need more room
  const long = (v.text?.length ?? 0) > 400 || !!v.audio;
  const extra = (long ? 1400 : 0) + (v.summary_update ? 900 : 0);
  if (!v.want_variants) return { timeoutMs: v.audio || long ? LIMITS.smallTimeoutMs * 1.5 : LIMITS.smallTimeoutMs, maxOutputTokens: 1600 + extra };
  return { timeoutMs: v.audio ? LIMITS.smallTimeoutMs * 2 : LIMITS.smallTimeoutMs * 1.5, maxOutputTokens: 6000 + extra };
}

export interface ConverseBody {
  text?: string;
  audio?: { mime: string; data: string };
  from: Lang | "auto";
  to: Lang;
  want_variants: boolean;
  context: { who: "me" | "them"; text: string }[];
  /** Rolling summary of everything before `context` (made earlier by this endpoint). */
  summary: string;
  /** Older turns to fold into an updated summary (returned as `summary`). */
  summary_update?: { previous: string; turns: { who: "me" | "them"; text: string }[] };
  /** Where the text came from: "typed", "device" (the phone's own speech recognizer) or "gemini" (audio sent here). */
  stt: "typed" | "device" | "gemini";
  /** "ja" = the Japanese-speaker side: notes and warnings in Japanese, "me" is the Japanese speaker. Default "fa". */
  explain?: ExplainLang;
}

export function validateConverse(b: any): ConverseBody | { error: string } {
  if (!b || typeof b !== "object") return { error: "بدنه‌ی درخواست نامعتبر است." };
  const text = typeof b.text === "string" ? b.text.trim() : "";
  const audio = b.audio && typeof b.audio === "object" && typeof b.audio.data === "string" ? { mime: String(b.audio.mime || "audio/mp4"), data: b.audio.data } : undefined;
  if (!text && !audio) return { error: "متن یا صدا لازم است." };
  // Internal safety caps only: the app splits longer text/recordings into several requests automatically.
  if (text.length > CONVERSE_LIMITS.maxTotalChars) return { error: `هر درخواست حداکثر ${CONVERSE_LIMITS.maxTotalChars} نویسه است؛ برنامه متن بلندتر را خودکار چند تکه می‌فرستد (نسخه‌ی برنامه را به‌روز کنید).` };
  if (audio && audio.data.length > CONVERSE_LIMITS.maxAudioB64) return { error: "این تکه‌ی صدا بیش از حدود یک دقیقه است؛ برنامه‌ی تازه صدای بلند را خودکار چند تکه می‌فرستد." };
  if (b.want_variants !== false && text.length > CONVERSE_LIMITS.maxChars) return { error: `حالت‌های دیگه برای هر تکه تا ${CONVERSE_LIMITS.maxChars} نویسه ساخته می‌شود.` };
  if (audio && !/^audio\/[a-z0-9.+-]+$/i.test(audio.mime)) return { error: "نوع فایل صوتی پشتیبانی نمی‌شود." };
  const from = (["fa", "ja", "en", "auto"] as const).includes(b.from) ? b.from : "auto";
  const to = (LANGS as readonly string[]).includes(b.to) ? (b.to as Lang) : from === "ja" ? "fa" : "ja";
  const turns = (x: unknown, max: number) =>
    asArray(x)
      .slice(-max)
      .map((c: any) => ({ who: c?.who === "them" ? ("them" as const) : ("me" as const), text: asString(c?.text).slice(0, CONVERSE_LIMITS.contextChars) }))
      .filter((c) => c.text);
  const context = turns(b.context, CONVERSE_LIMITS.maxContext);
  const summary = asString(b.summary).trim().slice(-CONVERSE_LIMITS.maxSummaryChars);
  const su = b.summary_update && typeof b.summary_update === "object" ? b.summary_update : null;
  const foldTurns = su ? turns(su.turns, CONVERSE_LIMITS.maxFoldTurns) : [];
  const summary_update = su && foldTurns.length ? { previous: asString(su.previous).trim().slice(-CONVERSE_LIMITS.maxSummaryChars), turns: foldTurns } : undefined;
  // Audio wins over text only when no text came with it; device speech recognition sends TEXT (stt="device").
  const stt = audio && !text ? "gemini" : b.stt === "device" ? "device" : "typed";
  const explain = explainLangOf(b);
  return { text: text || undefined, audio: stt === "gemini" ? audio : undefined, from, to, want_variants: b.want_variants !== false, context, summary, summary_update, stt, ...(explain === "ja" ? { explain } : {}) };
}

export function buildConversePrompt(v: ConverseBody): Prompt {
  const styles = VARIANT_STYLES.map((s) => `${s.style} (${s.hint})`).join("; ");
  const sys = SYSTEM.replace("STYLES", v.want_variants ? styles : "(none requested: return an empty list)");
  const jaUser = v.explain === "ja";
  const line = (c: { who: string; text: string }) => `${c.who === "me" ? (jaUser ? "User (Japanese speaker)" : "Tourist") : jaUser ? "Persian speaker" : "Japanese person"}: ${c.text}`;
  const mem = v.summary ? `\nCONVERSATION MEMORY (summary of everything said earlier; context only, do not translate it):\n${v.summary}\n` : "";
  const ctx = v.context.length ? `\nRECENT TURNS (context only):\n${v.context.map(line).join("\n")}\n` : "";
  const fold = v.summary_update
    ? `\nMEMORY UPDATE: also return "summary": PREVIOUS SUMMARY merged with OLDER TURNS TO FOLD IN, as one updated summary.\nPREVIOUS SUMMARY:\n${v.summary_update.previous || "(none)"}\nOLDER TURNS TO FOLD IN:\n${v.summary_update.turns.map(line).join("\n")}\n`
    : "";
  const src = v.audio ? "The input is the attached audio recording." : `INPUT TEXT:\n<<<\n${v.text}\n>>>`;
  const user = `Source language: ${v.from === "auto" ? "detect it" : v.from}. Target language: ${v.to}.${mem}${ctx}${fold}\n${src}`;
  // Fast path (2026-12-26 feedback: conversation far too slow): without variants the answer is a few hundred
  // tokens instead of ~6000, so the schema does not ask for them at all. The app fetches variants on demand.
  const base = v.want_variants ? SCHEMA : FAST_SCHEMA;
  const schema = v.summary_update
    ? { ...base, properties: { ...base.properties, summary: { type: "STRING" } }, required: [...base.required, "summary"], propertyOrdering: [...base.propertyOrdering, "summary"] }
    : base;
  const who = jaUser ? "\nTHE USER of this app is a JAPANESE speaker talking with a Persian speaker (roles above swap: the user is the Japanese side)." : "";
  const p0: Prompt = { system: (v.summary_update ? `${sys}\n\n${SUMMARY_RULE}` : sys) + who, user, schema };
  const p = withExplainLang(p0, v.explain ?? "fa", CONVERSE_EXPLAIN.fields, CONVERSE_EXPLAIN.keep);
  if (v.audio) p.inline = [{ mimeType: v.audio.mime, data: v.audio.data }];
  return p;
}

export interface ConverseOut {
  transcript: string;
  detected: Lang;
  japanese: string;
  japanese_kana: string;
  persian: string;
  english: string;
  segments: { ja: string; fa: string; en: string }[];
  variants: { style: string; label_fa: string; emotion: string; ja: string; kana: string; fa: string }[];
  notes_fa: string[];
  warnings_fa: string[];
  /** Updated rolling summary (only when summary_update was sent and the model returned one). */
  summary?: string;
}

const KANA_ONLY = /^[\u3040-\u30ff\u30fc・、。！？!?…〜～「」『』（）()\s\u3000a-zA-Z0-9０-９♡☆ー]+$/;

/** Validates the model JSON. Returns undefined when it is unusable (the router then tries the next model). */
export function parseConverse(text: string, v: ConverseBody): ConverseOut | undefined {
  const j = parseModelJson(text);
  if (!j || typeof j !== "object") return undefined;
  const japanese = asString(j.japanese).trim();
  const persian = normalizePersian(asString(j.persian).trim());
  if (!japanese || !persian) return undefined;
  // SPEC §3: a model that masked a word (ク○, f***) is not used; the router tries the next model.
  const src = v.text ?? "";
  if (newMasks(src, japanese).length || newMasks(src, persian).length || newMasks(src, asString(j.transcript)).length) return undefined;
  const warnings: string[] = [];
  let segments = asArray(j.segments)
    .map((s: any) => ({ ja: asString(s?.ja), fa: normalizePersian(asString(s?.fa).trim()), en: asString(s?.en).trim() }))
    .filter((s) => s.ja);
  if (segments.map((s) => s.ja).join("") !== japanese) {
    // Alignment must cover the Japanese exactly; otherwise fall back to one segment (whole sentence).
    if (segments.length) warnings.push(say(v.explain ?? "fa", "هم‌ترازی بخش‌ها دقیق نبود؛ کل جمله یک بخش در نظر گرفته شد.", "区切りの対応が正確ではなかったので、文全体を1つの区切りにしました。"));
    segments = [{ ja: japanese, fa: persian, en: asString(j.english).trim() }];
  }
  const byStyle = new Map<string, any>();
  for (const x of asArray(j.variants)) {
    const st = asString((x as any)?.style).trim().toLowerCase();
    if (st && !byStyle.has(st)) byStyle.set(st, x);
  }
  const variants = [] as ConverseOut["variants"];
  for (const s of VARIANT_STYLES) {
    const x = byStyle.get(s.style);
    if (!x) continue;
    const ja = asString(x.ja).trim();
    const kana = asString(x.kana).replace(/\s+/g, "").trim();
    if (!ja) continue;
    variants.push({ style: s.style, label_fa: s.label_fa, emotion: s.emotion, ja, kana: KANA_ONLY.test(kana) ? kana : "", fa: normalizePersian(asString(x.fa).trim()) });
  }
  if (v.want_variants && variants.length < CONVERSE_LIMITS.minVariants) return undefined;
  const detected = (LANGS as readonly string[]).includes(asString(j.detected)) ? (asString(j.detected) as Lang) : v.from === "auto" ? "fa" : (v.from as Lang);
  const kana = asString(j.japanese_kana).replace(/\s+/g, "");
  return {
    transcript: asString(j.transcript).trim() || v.text || "",
    detected,
    japanese,
    japanese_kana: KANA_ONLY.test(kana) ? kana : "",
    persian,
    english: asString(j.english).trim(),
    segments,
    variants,
    notes_fa: asArray(j.notes_fa).map((n) => normalizePersian(asString(n).trim())).filter(Boolean).slice(0, 3),
    warnings_fa: warnings,
    ...(v.summary_update && asString(j.summary).trim() ? { summary: asString(j.summary).trim().slice(0, CONVERSE_LIMITS.maxSummaryChars) } : {}),
  };
}

/** Softening detector for a converse answer: the source (typed text or transcript) against its fa/ja translation. */
export function converseIssues(out: ConverseOut, v: ConverseBody): { issues: string[]; hint: string } | null {
  const src = v.text ?? out.transcript;
  const lost =
    out.detected === "fa" ? softenedTerms(src, out.japanese, "fa-ja") : out.detected === "ja" ? softenedTerms(src, out.persian, "ja-fa") : [];
  return lost.length ? { issues: lost.map((l) => l.id), hint: softenedHint(lost) } : null;
}

/** Cache key of one converse request: every field that changes the answer (text or audio, languages, context, memory). */
export async function converseCacheKey(v: ConverseBody): Promise<string> {
  const audio = v.audio ? await sha256Hex(`${v.audio.mime}|${v.audio.data}`) : "-";
  const parts = [PROMPT_VERSION, v.explain === "ja" ? "cv2-xja" : "cv2", v.from, v.to, v.want_variants ? 1 : 0, v.stt, v.text ?? "", audio, JSON.stringify(v.context), v.summary, JSON.stringify(v.summary_update ?? null)];
  return KV_KEYS.conversePrefix + (await sha256Hex(parts.join("|")));
}

/** Merges the answers of consecutive chunks of one long text into one answer (segments still cover `japanese` exactly). */
export function mergeConverse(parts: { out: ConverseOut; sep: string }[]): ConverseOut {
  const first = parts[0].out;
  const m: ConverseOut = { ...first, segments: [...first.segments], notes_fa: [...first.notes_fa], warnings_fa: [...first.warnings_fa] };
  for (const { out, sep } of parts.slice(1)) {
    const jaSep = joinSeparator(sep, "ja");
    const faSep = joinSeparator(sep, "fa");
    m.transcript += (sep || " ") + out.transcript;
    m.japanese += jaSep + out.japanese;
    m.japanese_kana = m.japanese_kana && out.japanese_kana ? m.japanese_kana + out.japanese_kana : "";
    m.persian += faSep + out.persian;
    m.english = [m.english, out.english].filter(Boolean).join(sep.includes("\n") ? "\n" : " ");
    const segs = out.segments.map((x, i) => (i === 0 ? { ...x, ja: jaSep + x.ja } : x));
    m.segments.push(...segs);
    for (const n of out.notes_fa) if (m.notes_fa.length < 3 && !m.notes_fa.includes(n)) m.notes_fa.push(n);
    for (const w of out.warnings_fa) if (!m.warnings_fa.includes(w)) m.warnings_fa.push(w);
    if (out.summary) m.summary = out.summary;
  }
  return m;
}

export interface ConverseDeps {
  kv?: KVLike;
  kvWriteBudget?: number;
}

export async function handleConverse(body: unknown, router: Router, requestId: string, deps: ConverseDeps = {}): Promise<Result> {
  const v = validateConverse(body);
  if ("error" in v) {
    const e = makeError("bad_request", v.error);
    e.message_fa = v.error;
    return { status: 400, body: errorBody(e, requestId) };
  }
  // Reports: how speech reached us. Quota is one model call per converse chunk (translation [+ memory summary]);
  // device recognition costs nothing; the optional Gemini audio fallback rides on the same single call.
  recordRequest(`converse_${v.stt}`);
  const kv = deps.kv;
  // Identical request (same text/audio, languages, context and memory) → the stored answer, no model call.
  let cacheKey: string | null = null;
  if (kv) {
    try {
      cacheKey = await converseCacheKey(v);
      const hit = await kv.get(cacheKey);
      if (hit) {
        recordCacheHit();
        return { status: 200, body: { ...JSON.parse(hit), request_id: requestId, cached: true } };
      }
    } catch {
      /* cache miss */
    }
  }
  try {
    // Long typed text: sentence-boundary chunks, one call each, in order; each chunk sees the previous chunk as
    // context. The memory summary is asked for on the first chunk only.
    const chunks = !v.audio && v.text && v.text.length > CONVERSE_LIMITS.maxChars ? chunkText(v.text, CONVERSE_LIMITS.maxChars) : null;
    const parts: { out: ConverseOut; sep: string }[] = [];
    let model = "";
    let softened = false;
    if (chunks && chunks.length > 1) {
      let prev: ConverseOut | null = null;
      for (const c of chunks) {
        const cv: ConverseBody = {
          ...v,
          text: c.source,
          context: prev ? [...v.context, { who: "me" as const, text: prev.transcript.slice(-CONVERSE_LIMITS.contextChars) }].slice(-CONVERSE_LIMITS.maxContext) : v.context,
          summary_update: c.index === 0 ? v.summary_update : undefined,
        };
        const r = await router.run(buildConversePrompt(cv), (t) => parseConverse(t, cv), converseBudget(cv), undefined, (o) => converseIssues(o, cv));
        parts.push({ out: r.value, sep: c.sep_before });
        softened ||= !!r.issues?.length;
        model = r.model.id;
        prev = r.value;
      }
    } else {
      const r = await router.run(buildConversePrompt(v), (t) => parseConverse(t, v), converseBudget(v), undefined, (o) => converseIssues(o, v));
      parts.push({ out: r.value, sep: "" });
      softened = !!r.issues?.length;
      model = r.model.id;
    }
    const merged = parts.length > 1 ? mergeConverse(parts) : parts[0].out;
    const value = softened
      ? { ...merged, warnings_fa: [...merged.warnings_fa, say(v.explain ?? "fa", "ممکن است بعضی واژه‌های رکیک/صریح ملایم‌تر یا حذف شده باشند؛ همه‌ی مدل‌ها امتحان شدند.", "下品な言葉や露骨な言葉が弱められたり、ぬけたりしているかもしれません。すべてのモデルをためしました。")] }
      : merged;
    const out = { ...value, chunks: parts.length, stt: v.stt, ...(v.explain === "ja" ? { explain_lang: "ja" } : {}), provider: { id: "gemini", model } };
    // Only clean, complete answers are cached (a softened one is retried next time); the KV write budget is respected.
    if (kv && cacheKey && !softened) {
      try {
        if ((await kvWritesToday(kv)) < (deps.kvWriteBudget ?? LIMITS.kvWriteBudget)) {
          await kv.put(cacheKey, JSON.stringify(out), { expirationTtl: CONVERSE_LIMITS.cacheTtlSec });
          recordKvWrite();
        }
      } catch {
        /* KV full or write limit: skip caching */
      }
    }
    return { status: 200, body: { request_id: requestId, ...out, cached: false } };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    const b = errorBody(err, requestId) as ReturnType<typeof errorBody> & { error: Record<string, unknown> };
    if (err.kind === "quota_exhausted" && (err.detail === "all_skipped" || err.detail === "per_day")) {
      // Every online model is out of today's free quota: say when it comes back (midnight Pacific), honestly.
      const reset = nextPacificMidnight();
      b.error.reset_at = reset;
      b.error.reset_at_iso = new Date(reset).toISOString();
      b.error.message_fa = "سهمیه‌ی رایگان امروزِ همه‌ی مدل‌های آنلاین تمام شده است.";
    }
    return { status: KINDS[err.kind].http || 502, body: b };
  }
}
