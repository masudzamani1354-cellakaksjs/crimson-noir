// POST /v1/pron_feedback — optional AI pronunciation feedback «بازخورد هوش مصنوعی» / 「AIのフィードバック」.
// The learner's recording (16 kHz mono WAV from the app, ≤ ~15 s) + the target sentence go to a Gemini TEXT model
// with audio input (never a TTS model; Gemma models cannot take audio and are skipped by the router). The model
// says what it heard and gives concrete tips per part (sounds, length, pitch/stress). It is labelled AI on screen:
// the app's own on-device check (mora/letter match, F0 pitch line, DTW durations) stays the main result.
//
//   in:  { target, lang: "ja"|"fa" (language of the sentence), side: "fa"|"ja" (answer language),
//          audio: { mime: "audio/wav", data: base64 } }
//   out: { heard, overall: 0..100 | null, tips: [{ part: "sounds"|"length"|"pitch"|"stress"|"other", text }],
//          summary, ai: true, label, provider }
// Not cached (each recording is new; keeps the KV write budget). Quota exhausted → 429 with reset_at (same as
// /v1/assistant).
import { LIMITS } from "./config";
import { errorBody, KINDS, makeError } from "./errors";
import { asArray, asString, parseModelJson } from "./jsonparse";
import { normalizePersian } from "./persian";
import type { Prompt } from "./providers/types";
import { Router, RouterError } from "./router";
import type { Result } from "./translate";
import { nextPacificMidnight } from "./util";

export const PRON_LIMITS = {
  maxTargetChars: 200,
  maxAudioB64: 700_000, // ≈ 16 s of 16 kHz mono 16-bit WAV
  maxTips: 6,
  maxOutputTokens: 1200,
} as const;

export const PRON_LABEL = {
  fa: "بازخورد هوش مصنوعی — ممکن است اشتباه باشد",
  ja: "AIのフィードバック（まちがいの可能性あり）",
} as const;

type Lang = "fa" | "ja";
export type PronPart = "sounds" | "length" | "pitch" | "stress" | "other";
const PARTS: PronPart[] = ["sounds", "length", "pitch", "stress", "other"];

export interface PronInput {
  target: string;
  lang: Lang;
  side: Lang;
  audio: { mime: string; data: string };
}

export function validatePron(b: Record<string, unknown>): PronInput | { error: string; fa: string } {
  const target = asString(b.target).trim();
  if (!target) return { error: "target required", fa: "جمله‌ی هدف خالی است." };
  if (target.length > PRON_LIMITS.maxTargetChars) return { error: "target too long", fa: `جمله حداکثر ${PRON_LIMITS.maxTargetChars} نویسه است.` };
  const lang: Lang = b.lang === "fa" ? "fa" : "ja";
  if (b.lang !== undefined && b.lang !== "fa" && b.lang !== "ja") return { error: "lang must be fa or ja", fa: "lang باید fa یا ja باشد." };
  const side: Lang = b.side === "ja" ? "ja" : "fa";
  const a = b.audio && typeof b.audio === "object" ? (b.audio as Record<string, unknown>) : null;
  const data = a ? asString(a.data) : "";
  const mime = a ? asString(a.mime) || "audio/wav" : "";
  if (!data) return { error: "audio required", fa: "صدای ضبط‌شده لازم است." };
  if (!/^audio\/[a-z0-9.+-]+$/i.test(mime)) return { error: "bad audio mime", fa: "نوع فایل صوتی پشتیبانی نمی‌شود." };
  if (data.length > PRON_LIMITS.maxAudioB64) return { error: "audio too long", fa: "صدا خیلی طولانی است (حداکثر حدود ۱۵ ثانیه)." };
  if (!/^[A-Za-z0-9+/=\s]+$/.test(data.slice(0, 2000))) return { error: "audio must be base64", fa: "صدا باید base64 باشد." };
  return { target, lang, side, audio: { mime, data } };
}

export function buildPronPrompt(v: PronInput): Prompt {
  const answerLang = v.side === "fa"
    ? "Write every text field in plain, everyday Persian a teenager understands (short sentences). Quote Japanese sounds in kana and romaji."
    : "Write every text field in plain, easy Japanese (short sentences, kana for hard words). Quote Persian sounds in Persian script and Latin letters.";
  const focus = v.lang === "ja"
    ? "Check Japanese: each mora, long vowels (ー/おう/えい), small っ (a full mora of silence), ん as a full mora, devoiced vowels (す/し/く between voiceless consonants), r/l, つ/ず, and the Tokyo pitch accent (which mora is high, where it falls)."
    : "Check Persian: long vowels (آ/ا, و = u, ی = i) versus short vowels (a/e/o), ق/غ, خ (not h/k), ح/ه, ژ, ezafe (-e/-ye between words where it is needed), word stress (normally on the last syllable of nouns/adjectives; verbs with prefixes stress the prefix), and natural sentence intonation.";
  const system = `You are a strict but kind pronunciation coach inside Crimson Noir, a Japanese ⇄ Persian learning app.
You get the learner's recording and the TARGET sentence they tried to say (${v.lang === "ja" ? "Japanese" : "Persian"}).
1) "heard": write exactly what you heard, in the target language's script, even if it is wrong. If the recording is silent, noise or another sentence, say so in "summary", give "overall": 0 and no tips.
2) ${focus}
3) "tips": at most ${PRON_LIMITS.maxTips} concrete tips, each about ONE place in the sentence (name the mora/word), what you heard and how to fix it (mouth, length, high/low). "part" is one of: sounds, length, pitch, stress, other. No generic advice.
4) "overall": 0–100 for how close it was. Be honest; do not praise a poor take.
${answerLang}
Return JSON only.`;
  return {
    system,
    user: `TARGET (${v.lang}): ${v.target}\nThe learner's recording is attached.`,
    inline: [{ mimeType: v.audio.mime, data: v.audio.data.replace(/\s+/g, "") }],
    schema: {
      type: "OBJECT",
      properties: {
        heard: { type: "STRING" },
        overall: { type: "NUMBER" },
        summary: { type: "STRING" },
        tips: { type: "ARRAY", items: { type: "OBJECT", properties: { part: { type: "STRING" }, text: { type: "STRING" } }, required: ["part", "text"] } },
      },
      required: ["heard", "overall", "summary", "tips"],
    },
  };
}

export interface PronAnswer {
  heard: string;
  overall: number | null;
  summary: string;
  tips: { part: PronPart; text: string }[];
}

export function parsePron(v: PronInput, text: string): PronAnswer | undefined {
  const j = parseModelJson(text);
  if (!j) return undefined;
  const heard = asString(j.heard).trim().slice(0, 400);
  let summary = asString(j.summary).trim().slice(0, 600);
  const n = typeof j.overall === "number" && Number.isFinite(j.overall) ? Math.round(Math.max(0, Math.min(100, j.overall))) : null;
  const tips: PronAnswer["tips"] = [];
  for (const t of asArray(j.tips)) {
    if (!t || typeof t !== "object") continue;
    const o = t as Record<string, unknown>;
    let tx = asString(o.text).trim().slice(0, 400);
    if (!tx) continue;
    if (v.side === "fa") tx = normalizePersian(tx);
    const part = PARTS.includes(o.part as PronPart) ? (o.part as PronPart) : "other";
    tips.push({ part, text: tx });
    if (tips.length >= PRON_LIMITS.maxTips) break;
  }
  if (!summary && !tips.length) return undefined;
  // the answer must be in the side's language
  const want = v.side === "fa" ? /[\u0600-\u06ff]/ : /[\u3040-\u30ff\u3400-\u9fff]/;
  const all = summary + tips.map((t) => t.text).join(" ");
  if (!want.test(all)) return undefined;
  if (v.side === "fa") summary = normalizePersian(summary);
  return { heard, overall: n, summary, tips };
}

export async function handlePronFeedback(body: Record<string, unknown>, router: Router, requestId: string): Promise<Result> {
  const v = validatePron(body);
  if ("error" in v) {
    const e = makeError("bad_request", v.error);
    e.message_fa = v.fa;
    return { status: 400, body: errorBody(e, requestId) };
  }
  const head = { ai: true, label: PRON_LABEL[v.side], label_fa: PRON_LABEL.fa, label_ja: PRON_LABEL.ja, lang: v.lang, side: v.side };
  try {
    const r = await router.run(buildPronPrompt(v), (t) => parsePron(v, t), { timeoutMs: LIMITS.smallTimeoutMs * 1.5, maxOutputTokens: PRON_LIMITS.maxOutputTokens });
    return { status: 200, body: { ...r.value, ...head, provider: { id: "gemini", model: r.model.id }, request_id: requestId } };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    const b = errorBody(err, requestId) as ReturnType<typeof errorBody> & { error: Record<string, unknown> };
    if (err.kind === "quota_exhausted") {
      const allDay = err.detail === "all_skipped" || err.detail === "per_day";
      if (allDay) {
        const reset = nextPacificMidnight();
        b.error.reset_at = reset;
        b.error.reset_at_iso = new Date(reset).toISOString();
        b.error.message_fa = "سهمیه‌ی امروز هوش مصنوعی تمام شد.";
        b.error.message_ja = "今日のAI利用上限に達しました。";
      } else {
        b.error.message_fa = "الان درخواست‌ها زیاد بوده؛ یک دقیقه صبر کنید و دوباره بفرستید.";
        b.error.message_ja = "いま利用《りよう》が多すぎます。1分ほど待《ま》ってからもう一度送ってください。";
      }
    }
    return { status: KINDS[err.kind].http || 502, body: b };
  }
}
