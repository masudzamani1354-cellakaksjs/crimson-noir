// POST /v1/tts-neural — OPTIONAL "more natural" online Japanese voices: Microsoft Edge's read-aloud neural voices,
// reached through the same unofficial, free websocket endpoint as edge-tts. FREE BUT UNOFFICIAL: Microsoft can
// change or close it at any time; the app labels it so and falls back to its own voices automatically.
//   body: {text, voice?: "ja-JP-NanamiNeural" | "ja-JP-KeitaNeural" | "fa-IR-DilaraNeural" | "fa-IR-FaridNeural", rate?: -50..100 (%)}
//         boundaries?: true (1.7.6) — also return Edge's own word timings (karaoke): words: [[text, startMs, endMs], …]
//   →     {audio_b64 (MP3 24 kHz mono), mime: "audio/mpeg", voice, cached, provider: "edge", unofficial: true, words?}
// Only Nanami and Keita exist on this endpoint (its voice list, checked 2026-12-26); Aoi, Daichi, Mayu, Naoki and
// Shiori are Azure-only and answer with no audio, so they are refused here with a clear Persian message.
// The text is spoken EXACTLY as sent: nothing is filtered, masked or dropped (it is only XML-escaped for SSML).
// Persian: only the two fa-IR voices (Dilara, Farid; checked 2026-12-27) speak it; a Japanese voice never reads
// Persian text. The fa-IR voices have NO speaking styles on this endpoint (an mstts:express-as request is closed
// with code 1007), so no emotion is offered for them. Results are cached in KV for 30 days.

import { errorBody, makeError } from "./errors";
import { secMsGec, SEC_MS_GEC_VERSION, TRUSTED_CLIENT_TOKEN, CHROMIUM_FULL_VERSION } from "./edge_gec";
import type { KVLike } from "./env";
import { sha256Hex } from "./util";

export const NEURAL_VOICES = ["ja-JP-NanamiNeural", "ja-JP-KeitaNeural", "fa-IR-DilaraNeural", "fa-IR-FaridNeural"] as const;
export const FA_NEURAL_VOICES = ["fa-IR-DilaraNeural", "fa-IR-FaridNeural"];
export const AZURE_ONLY = ["ja-JP-AoiNeural", "ja-JP-DaichiNeural", "ja-JP-MayuNeural", "ja-JP-NaokiNeural", "ja-JP-ShioriNeural"];
export const NEURAL_LIMITS = { maxChars: 1000, timeoutMs: 15000, cacheTtl: 30 * 86400 };
const PERSIAN = /[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]/;
const HOST = "speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1";

/** The websocket the handler talks to (a Worker's fetch-upgrade socket, or a fake in tests). */
export interface NeuralSocket {
  send(data: string): void;
  close(): void;
  onMessage(cb: (data: string | ArrayBuffer) => void): void;
  onClose(cb: () => void): void;
}
export type Connect = (url: string, headers: Record<string, string>) => Promise<NeuralSocket>;

export interface NeuralBody {
  text: string;
  voice: (typeof NEURAL_VOICES)[number];
  rate: number;
  /** Pitch in % (−20 … +20; 0 = the voice as designed). Absent from old apps → 0 (cache keys unchanged). */
  pitch?: number;
  /** Ask Edge for its WordBoundary events (word-level karaoke). Absent → old behaviour and old cache keys. */
  boundaries?: boolean;
}

/** One spoken word as Edge reports it: the word's text and its time in the MP3 (ms). */
export type NeuralWord = [string, number, number];

export function validateNeural(b: any): NeuralBody | { error: string } {
  const text = typeof b?.text === "string" ? b.text.trim() : "";
  if (!text) return { error: "متنی برای خواندن نیست." };
  if (text.length > NEURAL_LIMITS.maxChars) return { error: `حداکثر ${NEURAL_LIMITS.maxChars} نویسه.` };
  const v = typeof b?.voice === "string" ? b.voice : NEURAL_VOICES[0];
  if (AZURE_ONLY.includes(v)) return { error: `صدای ${v} در سرویس رایگان Edge نیست (ژاپنی: فقط نانامی و کیتا).` };
  if (!(NEURAL_VOICES as readonly string[]).includes(v)) return { error: "صدای ناشناخته." };
  if (PERSIAN.test(text) && !FA_NEURAL_VOICES.includes(v)) return { error: "متن فارسی با صدای ژاپنی خوانده نمی‌شود؛ صدای دلارا یا فرید را انتخاب کنید." };
  const rate = typeof b?.rate === "number" && isFinite(b.rate) ? Math.max(-50, Math.min(100, Math.round(b.rate))) : 0;
  const pitch = typeof b?.pitch === "number" && isFinite(b.pitch) ? Math.max(-20, Math.min(20, Math.round(b.pitch))) : 0;
  return { text, voice: v as NeuralBody["voice"], rate, ...(pitch ? { pitch } : {}), ...(b?.boundaries === true ? { boundaries: true } : {}) };
}

/** XML-escapes the text for SSML. Every character is kept: no word is filtered or masked. */
export function escapeSsml(t: string): string {
  return t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&apos;");
}

export function buildSsml(v: NeuralBody): string {
  const rate = `${v.rate >= 0 ? "+" : ""}${v.rate}%`;
  const p = v.pitch ?? 0;
  const pitch = p ? `${p > 0 ? "+" : ""}${p}%` : "+0Hz";
  return (
    `<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='${v.voice.slice(0, 5)}'>` +
    `<voice name='${v.voice}'><prosody pitch='${pitch}' rate='${rate}' volume='+0%'>${escapeSsml(v.text)}</prosody></voice></speak>`
  );
}

const hex32 = () => {
  const a = new Uint8Array(16);
  crypto.getRandomValues(a);
  return [...a].map((b) => b.toString(16).padStart(2, "0")).join("");
};

function stamp(): string {
  return new Date().toUTCString().replace("GMT", "GMT+0000 (Coordinated Universal Time)");
}

/** Word timings from one Edge `Path:audio.metadata` text frame (Offset/Duration are 100 ns ticks). */
export function parseWordBoundaries(frame: string): NeuralWord[] {
  const i = frame.indexOf("\r\n\r\n");
  if (i < 0) return [];
  try {
    const j = JSON.parse(frame.slice(i + 4));
    const out: NeuralWord[] = [];
    for (const m of j?.Metadata ?? []) {
      if (m?.Type !== "WordBoundary") continue;
      const d = m.Data ?? {};
      const t = String(d.text?.Text ?? "");
      const o = Number(d.Offset), du = Number(d.Duration);
      if (!t || !isFinite(o) || !isFinite(du)) continue;
      out.push([t, Math.round(o / 10000), Math.round((o + du) / 10000)]);
    }
    return out;
  } catch {
    return [];
  }
}

/** Synthesises [v] over the Edge websocket; resolves with the MP3 bytes. */
export async function synthEdge(v: NeuralBody, connect: Connect, now = Date.now()): Promise<Uint8Array> {
  return (await synthEdgeWords(v, connect, now)).audio;
}

/** Synthesises [v]; with v.boundaries also collects Edge's word timings. */
export async function synthEdgeWords(v: NeuralBody, connect: Connect, now = Date.now()): Promise<{ audio: Uint8Array; words: NeuralWord[] }> {
  const url =
    `https://${HOST}?TrustedClientToken=${TRUSTED_CLIENT_TOKEN}&Sec-MS-GEC=${secMsGec(now / 1000)}` +
    `&Sec-MS-GEC-Version=${SEC_MS_GEC_VERSION}&ConnectionId=${hex32()}`;
  const major = CHROMIUM_FULL_VERSION.split(".")[0];
  const ws = await connect(url, {
    Upgrade: "websocket",
    Pragma: "no-cache",
    "Cache-Control": "no-cache",
    Origin: "chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold",
    "User-Agent": `Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/${major}.0.0.0 Safari/537.36 Edg/${major}.0.0.0`,
    "Accept-Language": "en-US,en;q=0.9",
    Cookie: `muid=${hex32().toUpperCase()};`,
  });
  return new Promise<{ audio: Uint8Array; words: NeuralWord[] }>((resolve, reject) => {
    const parts: Uint8Array[] = [];
    const words: NeuralWord[] = [];
    let done = false;
    const finish = (err?: Error) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      try {
        ws.close();
      } catch {
        /* closed */
      }
      if (err) return reject(err);
      const n = parts.reduce((s, p) => s + p.length, 0);
      if (n === 0) return reject(new Error("edge: no audio"));
      const out = new Uint8Array(n);
      let o = 0;
      for (const p of parts) {
        out.set(p, o);
        o += p.length;
      }
      resolve({ audio: out, words });
    };
    const timer = setTimeout(() => finish(new Error("edge: timeout")), NEURAL_LIMITS.timeoutMs);
    ws.onMessage((data) => {
      if (typeof data === "string") {
        if (data.includes("Path:turn.end")) finish();
        else if (v.boundaries && data.includes("Path:audio.metadata")) words.push(...parseWordBoundaries(data));
        return;
      }
      const b = new Uint8Array(data);
      if (b.length < 2) return;
      const hl = (b[0] << 8) | b[1];
      const head = new TextDecoder().decode(b.subarray(2, 2 + hl));
      if (head.includes("Path:audio")) parts.push(b.subarray(2 + hl));
    });
    ws.onClose(() => finish(parts.length ? undefined : new Error("edge: closed")));
    const ts = stamp();
    ws.send(
      `X-Timestamp:${ts}\r\nContent-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n` +
        `{"context":{"synthesis":{"audio":{"metadataoptions":{"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"${v.boundaries ? "true" : "false"}"},"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}\r\n`,
    );
    ws.send(`X-RequestId:${hex32()}\r\nContent-Type:application/ssml+xml\r\nX-Timestamp:${ts}Z\r\nPath:ssml\r\n\r\n${buildSsml(v)}`);
  });
}

/** The Worker's outbound websocket (fetch with Upgrade). */
export const workerConnect: Connect = async (url, headers) => {
  const res: any = await fetch(url, { headers });
  const ws = res.webSocket;
  if (!ws) throw new Error(`edge: HTTP ${res.status}`);
  ws.accept();
  return {
    send: (d) => ws.send(d),
    close: () => ws.close(),
    onMessage: (cb) => ws.addEventListener("message", (e: any) => cb(e.data)),
    onClose: (cb) => ws.addEventListener("close", () => cb()),
  };
};

function b64(bytes: Uint8Array): string {
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}

export async function handleTtsNeural(body: unknown, kv: KVLike, requestId: string, connect: Connect = workerConnect): Promise<{ status: number; body: unknown }> {
  const v = validateNeural(body);
  if ("error" in v) {
    const e = makeError("bad_request", v.error);
    e.message_fa = v.error;
    return { status: 400, body: errorBody(e, requestId) };
  }
  // with boundaries the cache holds {a, w} JSON under its own prefix; plain requests keep the old keys and values
  const prefix = v.boundaries ? "ttsnw:" : "ttsn:";
  const key = `${prefix}${await sha256Hex([v.voice, v.rate, ...(v.pitch ? [`p${v.pitch}`] : []), v.text].join("|"))}`;
  const hit = await kv.get(key);
  if (hit) {
    if (!v.boundaries) return { status: 200, body: { audio_b64: hit, mime: "audio/mpeg", voice: v.voice, cached: true, provider: "edge", unofficial: true } };
    try {
      const j = JSON.parse(hit);
      return { status: 200, body: { audio_b64: j.a, mime: "audio/mpeg", voice: v.voice, cached: true, provider: "edge", unofficial: true, words: j.w ?? [] } };
    } catch {
      /* a broken entry: synthesise again */
    }
  }
  try {
    const { audio, words } = await synthEdgeWords(v, connect);
    const a = b64(audio);
    try {
      await kv.put(key, v.boundaries ? JSON.stringify({ a, w: words }) : a, { expirationTtl: NEURAL_LIMITS.cacheTtl });
    } catch {
      /* cache is best effort */
    }
    return { status: 200, body: { audio_b64: a, mime: "audio/mpeg", voice: v.voice, cached: false, provider: "edge", unofficial: true, ...(v.boundaries ? { words } : {}) } };
  } catch (err) {
    const e = makeError("upstream_unreachable", String(err));
    e.message_fa = FA_NEURAL_VOICES.includes(v.voice)
      ? "صدای آنلاین فارسی (Edge) الان جواب نمی‌دهد؛ دوباره بزنید یا صدای آفلاین Piper را از «بسته‌های دانلودی» بگیرید."
      : "صدای طبیعی آنلاین (Edge) در دسترس نیست؛ برنامه خودش صدای دیگری پخش می‌کند.";
    return { status: 502, body: errorBody(e, requestId) };
  }
}
