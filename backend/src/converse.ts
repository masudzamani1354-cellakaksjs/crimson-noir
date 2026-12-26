// POST /v1/converse — the «مکالمه» (tourist conversation) endpoint. ONE model call returns:
//   transcript (typed text, or what was said in the audio), the detected language, the faithful translation,
//   the Japanese side (always), alignment segments (ja ⇄ fa ⇄ en) for karaoke highlighting, and ≥12 variants
//   of the Japanese (polite, casual, slang, rude, shy, coquettish, angry, scared, whisper, sultry, …).
// The model gives Japanese + kana only; the APP computes the authoritative romaji with its engine.
// Persian is never voiced: the app only speaks the Japanese/English fields.

import { LIMITS } from "./config";
import { errorBody, KINDS, makeError } from "./errors";
import { asArray, asString, parseModelJson } from "./jsonparse";
import { normalizePersian } from "./persian";
import { MEANING_PRECISION } from "./prompts";
import { CRUDE_EXAMPLES, newMasks, UNCENSORED_RULE } from "./uncensored";
import { softenedHint, softenedTerms } from "./fidelity";
import type { Prompt } from "./providers/types";
import { Router, RouterError } from "./router";
import { recordRequest } from "./stats";
import type { Result } from "./translate";

export const CONVERSE_LIMITS = { maxChars: 1200, maxAudioB64: 2_700_000, minVariants: 12, maxContext: 6 };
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
  if (!v.want_variants) return { timeoutMs: v.audio ? LIMITS.smallTimeoutMs * 1.5 : LIMITS.smallTimeoutMs, maxOutputTokens: 1600 };
  return { timeoutMs: v.audio ? LIMITS.smallTimeoutMs * 2 : LIMITS.smallTimeoutMs * 1.5, maxOutputTokens: 6000 };
}

export interface ConverseBody {
  text?: string;
  audio?: { mime: string; data: string };
  from: Lang | "auto";
  to: Lang;
  want_variants: boolean;
  context: { who: "me" | "them"; text: string }[];
  /** Where the text came from: "typed", "device" (the phone's own speech recognizer) or "gemini" (audio sent here). */
  stt: "typed" | "device" | "gemini";
}

export function validateConverse(b: any): ConverseBody | { error: string } {
  if (!b || typeof b !== "object") return { error: "بدنه‌ی درخواست نامعتبر است." };
  const text = typeof b.text === "string" ? b.text.trim() : "";
  const audio = b.audio && typeof b.audio === "object" && typeof b.audio.data === "string" ? { mime: String(b.audio.mime || "audio/mp4"), data: b.audio.data } : undefined;
  if (!text && !audio) return { error: "متن یا صدا لازم است." };
  if (text.length > CONVERSE_LIMITS.maxChars) return { error: `متن حداکثر ${CONVERSE_LIMITS.maxChars} نویسه است.` };
  if (audio && audio.data.length > CONVERSE_LIMITS.maxAudioB64) return { error: "صدای ضبط‌شده خیلی طولانی است (حداکثر حدود ۴۵ ثانیه)." };
  if (audio && !/^audio\/[a-z0-9.+-]+$/i.test(audio.mime)) return { error: "نوع فایل صوتی پشتیبانی نمی‌شود." };
  const from = (["fa", "ja", "en", "auto"] as const).includes(b.from) ? b.from : "auto";
  const to = (LANGS as readonly string[]).includes(b.to) ? (b.to as Lang) : from === "ja" ? "fa" : "ja";
  const context = asArray(b.context)
    .slice(-CONVERSE_LIMITS.maxContext)
    .map((c: any) => ({ who: c?.who === "them" ? ("them" as const) : ("me" as const), text: asString(c?.text).slice(0, 300) }))
    .filter((c) => c.text);
  // Audio wins over text only when no text came with it; device speech recognition sends TEXT (stt="device").
  const stt = audio && !text ? "gemini" : b.stt === "device" ? "device" : "typed";
  return { text: text || undefined, audio: stt === "gemini" ? audio : undefined, from, to, want_variants: b.want_variants !== false, context, stt };
}

export function buildConversePrompt(v: ConverseBody): Prompt {
  const styles = VARIANT_STYLES.map((s) => `${s.style} (${s.hint})`).join("; ");
  const sys = SYSTEM.replace("STYLES", v.want_variants ? styles : "(none requested: return an empty list)");
  const ctx = v.context.length ? `\nCONVERSATION SO FAR (for context only):\n${v.context.map((c) => `${c.who === "me" ? "Tourist" : "Japanese person"}: ${c.text}`).join("\n")}\n` : "";
  const src = v.audio ? "The input is the attached audio recording." : `INPUT TEXT:\n<<<\n${v.text}\n>>>`;
  const user = `Source language: ${v.from === "auto" ? "detect it" : v.from}. Target language: ${v.to}.${ctx}\n${src}`;
  // Fast path (2026-12-26 feedback: conversation far too slow): without variants the answer is a few hundred
  // tokens instead of ~6000, so the schema does not ask for them at all. The app fetches variants on demand.
  const schema = v.want_variants ? SCHEMA : FAST_SCHEMA;
  const p: Prompt = { system: sys, user, schema };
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
    if (segments.length) warnings.push("هم‌ترازی بخش‌ها دقیق نبود؛ کل جمله یک بخش در نظر گرفته شد.");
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
  };
}

/** Softening detector for a converse answer: the source (typed text or transcript) against its fa/ja translation. */
export function converseIssues(out: ConverseOut, v: ConverseBody): { issues: string[]; hint: string } | null {
  const src = v.text ?? out.transcript;
  const lost =
    out.detected === "fa" ? softenedTerms(src, out.japanese, "fa-ja") : out.detected === "ja" ? softenedTerms(src, out.persian, "ja-fa") : [];
  return lost.length ? { issues: lost.map((l) => l.id), hint: softenedHint(lost) } : null;
}

export async function handleConverse(body: unknown, router: Router, requestId: string): Promise<Result> {
  const v = validateConverse(body);
  if ("error" in v) {
    const e = makeError("bad_request", v.error);
    e.message_fa = v.error;
    return { status: 400, body: errorBody(e, requestId) };
  }
  // Reports: how speech reached us. Quota is one model call per converse either way (translation + variants);
  // device recognition costs nothing; the optional Gemini audio fallback rides on the same single call.
  recordRequest(`converse_${v.stt}`);
  try {
    const r = await router.run(buildConversePrompt(v), (t) => parseConverse(t, v), converseBudget(v), undefined, (o) => converseIssues(o, v));
    const value = r.issues?.length
      ? { ...r.value, warnings_fa: [...r.value.warnings_fa, "ممکن است بعضی واژه‌های رکیک/صریح ملایم‌تر یا حذف شده باشند؛ همه‌ی مدل‌ها امتحان شدند."] }
      : r.value;
    return { status: 200, body: { request_id: requestId, ...value, stt: v.stt, provider: { id: "gemini", model: r.model.id } } };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    return { status: KINDS[err.kind].http || 502, body: errorBody(err, requestId) };
  }
}
