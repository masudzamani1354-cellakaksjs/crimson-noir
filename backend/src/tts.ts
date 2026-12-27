// POST /v1/tts — optional online voices (Gemini 3.8 flash-tts / flash-lite-tts via /v1beta/interactions).
// The app uses this only for a character the user set to Gemini, or when no offline voice exists; bundled
// clips, on-device VOICEVOX and the phone's TTS come first, so the free daily quota lasts.
//   body: {text, voice?, style?, model?, lang?: "ja"|"en"}  →  {audio_b64 (WAV 24 kHz mono), mime, model, model_fallback, cached}
// Persian: only with lang "fa" and a fa-ir-* voice (the emotional Persian voice). Otherwise Arabic-script text is
// refused (400). Free tier is SMALL (live API, 2026-12-27: gemini-3.8-flash-tts 3 RPM / 10 requests per day per
// project), so Persian results are ALSO kept in KV for 30 days (a repeat costs no quota) and a quota error carries
// a Persian notice. The text is spoken exactly as sent (nothing filtered).
// Model fallback: the requested model, then the other TTS model. Quota/429 marks a model exhausted until
// the next Pacific midnight (per isolate). Results are cached in the Workers Cache API (no KV writes).

import { errorBody, KINDS, makeError, classifyHttp, classifyThrown } from "./errors";
import type { ClassifiedError } from "./errors";
import type { FetchLike } from "./providers/types";
import { recordCall, recordError } from "./stats";
import type { Result } from "./translate";
import { nextPacificMidnight, sha256Hex } from "./util";

export const TTS_MODELS = ["gemini-3.8-flash-tts", "gemini-3.8-flash-lite-tts"] as const;
export const TTS_LIMITS = { maxChars: 400, timeoutMs: 60000 };
const BASE = "https://generativelanguage.googleapis.com/v1beta/interactions";
const PERSIAN = /[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]/;
const exhausted = new Map<string, number>();
let modelFallbacks = 0;

export function ttsModelFallbacks() {
  return modelFallbacks;
}
export function resetTtsState() {
  exhausted.clear();
  modelFallbacks = 0;
}

export interface TtsBody {
  text: string;
  voice: string;
  style: string;
  model: string;
  lang: "ja" | "en" | "fa";
}

/** Persian voices of the Gemini voice library (GET /v1beta/voices, 2026-12-27: the only two with language fa-IR). */
export const FA_TTS_VOICES = ["fa-ir-techagent-1", "fa-ir-csagent-1"];
export const FA_TTS_CACHE_TTL = 30 * 86400;

export function validateTts(b: any): TtsBody | { error: string } {
  const text = typeof b?.text === "string" ? b.text.trim() : "";
  if (!text) return { error: "متنی برای خواندن نیست." };
  const lang = b?.lang === "en" ? "en" : b?.lang === "fa" ? "fa" : "ja";
  if (PERSIAN.test(text) && lang !== "fa") return { error: "متن فارسی خوانده نمی‌شود (فقط ژاپنی و انگلیسی)." };
  if (text.length > TTS_LIMITS.maxChars) return { error: `حداکثر ${TTS_LIMITS.maxChars} نویسه.` };
  const model = (TTS_MODELS as readonly string[]).includes(b?.model) ? b.model : TTS_MODELS[0];
  let voice = typeof b?.voice === "string" && /^[a-z0-9-]{2,40}$/i.test(b.voice) ? b.voice : lang === "fa" ? FA_TTS_VOICES[0] : "ja-jp-assistant-4";
  if (lang === "fa" && !FA_TTS_VOICES.includes(voice)) return { error: "برای فارسی فقط صداهای فارسی Gemini (fa-ir-techagent-1، fa-ir-csagent-1)." };
  const style = typeof b?.style === "string" ? b.style.slice(0, 120) : "";
  return { text, voice, style, model, lang };
}

export function buildTtsRequest(v: TtsBody, model: string) {
  const content: Record<string, unknown> = { type: "text", text: v.text };
  if (v.style) content.annotations = [{ type: "speech_metadata", style: v.style }];
  return {
    model,
    input: [{ type: "user_input", content: [content] }],
    response_format: { type: "audio" },
    generation_config: { speech_config: [{ voice: v.voice }] },
  };
}

/** Finds the audio part of an interactions response. */
export function extractAudio(d: any): { data: string; mime: string } | null {
  for (const s of d?.steps ?? []) {
    for (const c of s?.content ?? []) {
      if (typeof c?.data === "string" && c.data) return { data: c.data, mime: String(c.mime_type ?? "audio/wav") };
    }
  }
  const o = d?.output_audio;
  if (o && typeof o.data === "string") return { data: o.data, mime: String(o.mime_type ?? "audio/wav") };
  for (const o2 of d?.outputs ?? []) {
    if (typeof o2?.data === "string" && o2.data) return { data: o2.data, mime: String(o2.mime_type ?? "audio/wav") };
  }
  return null;
}

/** Wraps raw 16-bit PCM (audio/L16 or audio/pcm) in a WAV header; WAV is returned as is. */
export function toWavB64(b64: string, mime: string): string {
  if (/wav/i.test(mime)) return b64;
  const rate = Number(/rate=(\d+)/.exec(mime)?.[1] ?? 24000);
  const pcm = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  const h = new DataView(new ArrayBuffer(44));
  const w = (o: number, s: string) => [...s].forEach((ch, i) => h.setUint8(o + i, ch.charCodeAt(0)));
  w(0, "RIFF");
  h.setUint32(4, 36 + pcm.length, true);
  w(8, "WAVE");
  w(12, "fmt ");
  h.setUint32(16, 16, true);
  h.setUint16(20, 1, true);
  h.setUint16(22, 1, true);
  h.setUint32(24, rate, true);
  h.setUint32(28, rate * 2, true);
  h.setUint16(32, 2, true);
  h.setUint16(34, 16, true);
  w(36, "data");
  h.setUint32(40, pcm.length, true);
  const all = new Uint8Array(44 + pcm.length);
  all.set(new Uint8Array(h.buffer), 0);
  all.set(pcm, 44);
  let s = "";
  for (let i = 0; i < all.length; i += 0x8000) s += String.fromCharCode(...all.subarray(i, i + 0x8000));
  return btoa(s);
}

interface CacheLike {
  match(req: Request): Promise<Response | undefined>;
  put(req: Request, res: Response): Promise<void>;
}
function defaultCache(): CacheLike | null {
  try {
    return (globalThis as any).caches?.default ?? null;
  } catch {
    return null;
  }
}

/** KV store for Persian results (optional: absent in old callers/tests). */
export interface TtsKV {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, opts?: { expirationTtl?: number }): Promise<void>;
}

export const FA_QUOTA_MSG =
  "سهمیهٔ رایگان روزانهٔ صدای احساسی (Gemini) تمام شد؛ نیمه‌شب به وقت کالیفرنیا (حدود ۱۱:۳۰ تهران) دوباره باز می‌شود. صدای معمولی فارسی (Edge و Piper آفلاین) محدودیت ندارد.";

export const FA_RPM_MSG = "صدای احساسی (Gemini) رایگان فقط چند درخواست در دقیقه می‌پذیرد؛ یک دقیقهٔ دیگر دوباره بزنید.";

export async function handleTts(body: unknown, apiKey: string, requestId: string, fetchFn: FetchLike = (u, i) => fetch(u, i), cache: CacheLike | null = defaultCache(), kv: TtsKV | null = null): Promise<Result> {
  const v = validateTts(body);
  if ("error" in v) {
    const e = makeError("bad_request", v.error);
    e.message_fa = v.error;
    return { status: 400, body: errorBody(e, requestId) };
  }
  const key = await sha256Hex(JSON.stringify([v.text, v.voice, v.style, v.model, v.lang]));
  const cacheReq = new Request(`https://cn-tts-cache.invalid/${key}`);
  const kvKey = v.lang === "fa" && kv ? `ttsg:${key}` : null;
  if (kvKey) {
    try {
      const hit = await kv!.get(kvKey);
      if (hit) return { status: 200, body: { ...JSON.parse(hit), cached: true, request_id: requestId } };
    } catch {
      /* cache is best effort */
    }
  }
  if (cache) {
    try {
      const hit = await cache.match(cacheReq);
      if (hit) return { status: 200, body: { ...(await hit.json()), cached: true, request_id: requestId } };
    } catch {
      /* cache is best effort */
    }
  }
  const order = [v.model, ...TTS_MODELS.filter((m) => m !== v.model)];
  const errors: ClassifiedError[] = [];
  for (const [i, model] of order.entries()) {
    if ((exhausted.get(model) ?? 0) > Date.now()) {
      errors.push(makeError("quota_exhausted", `${model} skipped (daily quota exhausted)`, null, "skipped"));
      continue;
    }
    const ctrl = new AbortController();
    let timedOut = false;
    const timer = setTimeout(() => {
      timedOut = true;
      ctrl.abort();
    }, TTS_LIMITS.timeoutMs);
    const t0 = Date.now();
    try {
      const res = await fetchFn(BASE, {
        method: "POST",
        headers: { "content-type": "application/json", "x-goog-api-key": apiKey },
        body: JSON.stringify(buildTtsRequest(v, model)),
        signal: ctrl.signal,
      });
      const text = await res.text();
      if (!res.ok) {
        const err = classifyHttp(res.status, text);
        // a per-minute limit (free tier: 3 RPM) blocks the model for the delay Google gives, not the whole day
        if (err.kind === "quota_exhausted") exhausted.set(model, err.detail === "per_minute" ? Date.now() + (err.retry_after_ms ?? 60000) : nextPacificMidnight());
        recordCall(model, "tts", false, err, undefined, Date.now() - t0);
        errors.push(err);
        if (err.kind === "invalid_key" || err.kind === "region_blocked") break;
        continue;
      }
      const audio = extractAudio(JSON.parse(text));
      if (!audio) {
        const err = makeError("bad_output", "no audio in TTS response", 200);
        recordCall(model, "tts", false, err, undefined, Date.now() - t0);
        errors.push(err);
        continue;
      }
      recordCall(model, "tts", true, undefined, { input_tokens: v.text.length, output_tokens: 0 }, Date.now() - t0);
      if (i > 0) modelFallbacks++;
      const out = { audio_b64: toWavB64(audio.data, audio.mime), mime: "audio/wav", model, model_fallback: i > 0 };
      if (kvKey) {
        try {
          await kv!.put(kvKey, JSON.stringify(out), { expirationTtl: FA_TTS_CACHE_TTL });
        } catch {
          /* best effort */
        }
      }
      if (cache) {
        try {
          await cache.put(cacheReq, new Response(JSON.stringify(out), { headers: { "content-type": "application/json", "cache-control": "max-age=2592000" } }));
        } catch {
          /* best effort */
        }
      }
      return { status: 200, body: { ...out, cached: false, request_id: requestId } };
    } catch (e) {
      const err = classifyThrown(e, timedOut);
      recordCall(model, "tts", false, err, undefined, Date.now() - t0);
      errors.push(err);
    } finally {
      clearTimeout(timer);
    }
  }
  const final = errors.find((e) => e.http_status !== null) ?? errors[errors.length - 1] ?? makeError("unknown", "tts failed");
  recordError(null, "tts", final);
  if (v.lang === "fa" && final.kind === "quota_exhausted") final.message_fa = final.detail === "per_minute" ? FA_RPM_MSG : FA_QUOTA_MSG;
  return { status: KINDS[final.kind].http || 502, body: { ...errorBody(final, requestId), attempts: errors.map((e) => ({ kind: e.kind, http_status: e.http_status, message: e.message_raw })) } };
}
