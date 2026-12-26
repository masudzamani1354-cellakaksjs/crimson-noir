// /v1/tts (online Gemini voices) and /v1/converse (conversation) through the real request handler.
import { beforeEach, describe, expect, it } from "vitest";
import { handleRequest } from "../src/index";
import { readStats } from "../src/stats";
import { extractAudio, resetTtsState, toWavB64, validateTts } from "../src/tts";
import { CONVERSE_LIMITS, converseBudget, VARIANT_STYLES, validateConverse } from "../src/converse";
import { ctx, fakeGoogle, geminiBody, googleError, jsonResponse, makeEnv, noSleep, resetAll, userText } from "./helpers";

beforeEach(() => {
  resetAll();
  resetTtsState();
});

const BASE = "https://api.test";

async function call(env: any, fetchFn: any, path: string, body: unknown, token?: string) {
  const headers: Record<string, string> = { "content-type": "application/json" };
  if (token) headers["x-cn-token"] = token;
  const res = await handleRequest(new Request(BASE + path, { method: "POST", headers, body: JSON.stringify(body) }), env, ctx, { fetchFn, sleep: noSleep });
  await Promise.all(ctx.pending.splice(0));
  return { status: res.status, body: (await res.json()) as any };
}

async function setup(env: any, fetchFn: any) {
  const r = await call(env, fetchFn, "/v1/setup", { setup_code: "test-setup-code-123", gemini_key: "AIza" + "x".repeat(35) });
  expect(r.status).toBe(200);
  return r.body.access_token as string;
}

const PCM_B64 = btoa(String.fromCharCode(...new Uint8Array(480)));

/** Fake Google: generateContent answers with [converse] JSON, /interactions with [tts] audio or an error. */
function fake(opts: { converse?: (body: any) => unknown; tts?: (model: string, n: number) => Response } = {}) {
  const ttsModels: string[] = [];
  const f = fakeGoogle((_m, body) => jsonResponse(geminiBody(opts.converse ? opts.converse(body) : {})));
  const fetchFn = async (url: string, init?: RequestInit) => {
    if (url.includes("/interactions")) {
      const b = JSON.parse(String(init?.body));
      ttsModels.push(b.model);
      if (opts.tts) return opts.tts(b.model, ttsModels.length);
      return jsonResponse({ steps: [{ content: [{ type: "audio", data: PCM_B64, mime_type: "audio/L16;codec=pcm;rate=24000" }] }] });
    }
    return f.fetchFn(url, init);
  };
  return { fetchFn, calls: f.calls, ttsModels };
}

function converseReply(over: Record<string, unknown> = {}) {
  return {
    transcript: "سلام، ایستگاه کجاست؟",
    detected: "fa",
    japanese: "こんにちは、駅はどこですか。",
    japanese_kana: "こんにちは、えきはどこですか。",
    persian: "سلام، ایستگاه کجاست؟",
    english: "Hello, where is the station?",
    segments: [
      { ja: "こんにちは、", fa: "سلام،", en: "Hello," },
      { ja: "駅はどこですか。", fa: "ایستگاه کجاست؟", en: "where is the station?" },
    ],
    variants: VARIANT_STYLES.map((s) => ({ style: s.style, ja: `駅どこ(${s.style})`, kana: "えきどこ", fa: "ایستگاه کجاست" })),
    notes_fa: ["در ژاپن معمولاً اول «すみません» می‌گویند."],
    ...over,
  };
}

describe("/v1/tts", () => {
  it("validates: Persian is never voiced, empty and long text refused", () => {
    expect(validateTts({ text: "سلام" })).toHaveProperty("error");
    expect(validateTts({ text: "" })).toHaveProperty("error");
    expect(validateTts({ text: "あ".repeat(401) })).toHaveProperty("error");
    expect(validateTts({ text: "こんにちは" })).toMatchObject({ model: "gemini-3.8-flash-tts", lang: "ja" });
  });

  it("returns WAV (PCM wrapped in a RIFF header) and needs the access token", async () => {
    const env = makeEnv();
    const g = fake();
    const token = await setup(env, g.fetchFn);
    expect((await call(env, g.fetchFn, "/v1/tts", { text: "こんにちは" })).status).toBe(401);
    const r = await call(env, g.fetchFn, "/v1/tts", { text: "こんにちは", voice: "ja-jp-assistant-4" }, token);
    expect(r.status).toBe(200);
    expect(r.body).toMatchObject({ mime: "audio/wav", model: "gemini-3.8-flash-tts", model_fallback: false, cached: false });
    const bytes = atob(r.body.audio_b64);
    expect(bytes.slice(0, 4)).toBe("RIFF");
    expect(bytes.length).toBe(44 + 480);
  });

  it("falls back to the other TTS model on a 429 and reports it", async () => {
    const env = makeEnv();
    const g = fake({ tts: (m) => (m === "gemini-3.8-flash-tts" ? googleError(429, "Quota exceeded for requests per day", "RESOURCE_EXHAUSTED") : jsonResponse({ output_audio: { data: PCM_B64, mime_type: "audio/wav" } })) });
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "/v1/tts", { text: "駅はどこ" }, token);
    expect(r.status).toBe(200);
    expect(r.body).toMatchObject({ model: "gemini-3.8-flash-lite-tts", model_fallback: true });
    // the exhausted model is skipped next time (no second request to it)
    const before = g.ttsModels.filter((m) => m === "gemini-3.8-flash-tts").length;
    await call(env, g.fetchFn, "/v1/tts", { text: "駅はどこですか" }, token);
    expect(g.ttsModels.filter((m) => m === "gemini-3.8-flash-tts").length).toBe(before);
  });

  it("both models failing gives a classified error with the attempts", async () => {
    const env = makeEnv();
    const g = fake({ tts: () => googleError(503, "overloaded", "UNAVAILABLE") });
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "/v1/tts", { text: "はい" }, token);
    expect(r.status).toBeGreaterThanOrEqual(500);
    expect(r.body.error.kind).toBe("model_overloaded");
    expect(r.body.attempts).toHaveLength(2);
  });

  it("extractAudio / toWavB64 helpers", () => {
    expect(extractAudio({ outputs: [{ data: "QUJD", mime_type: "audio/wav" }] })).toEqual({ data: "QUJD", mime: "audio/wav" });
    expect(extractAudio({})).toBeNull();
    expect(toWavB64("QUJD", "audio/wav")).toBe("QUJD");
  });
});

describe("/v1/converse", () => {
  it("validates input: text or audio, limits, device speech text is TEXT", () => {
    expect(validateConverse({})).toHaveProperty("error");
    expect(validateConverse({ text: "x".repeat(CONVERSE_LIMITS.maxChars + 1), from: "fa", to: "ja" })).toHaveProperty("error");
    expect(validateConverse({ text: "سلام", from: "fa", to: "ja", stt: "device" })).toMatchObject({ stt: "device", audio: undefined });
    expect(validateConverse({ text: "سلام", from: "fa", to: "ja" })).toMatchObject({ stt: "typed" });
    expect(validateConverse({ audio: { mime: "audio/wav", data: "AAAA" }, from: "ja", to: "fa" })).toMatchObject({ stt: "gemini" });
    // text plus audio: the text wins and no audio is sent to the model
    expect(validateConverse({ text: "はい", audio: { mime: "audio/wav", data: "AAAA" }, from: "ja", to: "fa", stt: "device" })).toMatchObject({ stt: "device", audio: undefined });
  });

  it("fast call (want_variants:false): no variants asked in the schema, small output budget, short timeout; answer usable", async () => {
    const env = makeEnv();
    const g = fake({ converse: () => converseReply({ variants: [] }) });
    const token = await setup(env, g.fetchFn);
    const before = g.calls.length;
    const r = await call(env, g.fetchFn, "/v1/converse", { text: "کیرم تو این ایستگاه، کجاست؟", from: "fa", to: "ja", want_variants: false, stt: "typed" }, token);
    expect(r.status).toBe(200);
    expect(r.body.japanese).toBe("こんにちは、駅はどこですか。");
    expect(r.body.variants).toEqual([]);
    const modelCalls = g.calls.slice(before).filter((c) => c.url.includes(":generateContent"));
    expect(modelCalls.length).toBeGreaterThanOrEqual(1);
    const gc = modelCalls[0].body.generationConfig ?? modelCalls[0].body.generation_config;
    expect(gc.maxOutputTokens ?? gc.max_output_tokens).toBeLessThanOrEqual(1600);
    const schema = gc.responseSchema ?? gc.response_schema;
    if (schema) {
      expect(Object.keys(schema.properties)).not.toContain("variants");
      expect(schema.required).not.toContain("variants");
    }
    expect(converseBudget({ want_variants: false } as any).timeoutMs).toBeLessThan(converseBudget({ want_variants: true } as any).timeoutMs);
  });

  it("text from the phone's recognizer: one model call, no audio part, all variants, stt counted", async () => {
    const env = makeEnv();
    const g = fake({ converse: () => converseReply() });
    const token = await setup(env, g.fetchFn);
    const before = g.calls.length;
    const r = await call(env, g.fetchFn, "/v1/converse", { text: "سلام ایستگاه کجاست", from: "fa", to: "ja", want_variants: true, stt: "device", context: [{ who: "them", text: "いらっしゃいませ" }] }, token);
    expect(r.status).toBe(200);
    expect(r.body.stt).toBe("device");
    expect(r.body.japanese).toBe("こんにちは、駅はどこですか。");
    expect(r.body.segments.map((s: any) => s.ja).join("")).toBe(r.body.japanese);
    expect(r.body.variants.length).toBeGreaterThanOrEqual(CONVERSE_LIMITS.minVariants);
    expect(r.body.variants[0]).toMatchObject({ style: "polite", label_fa: expect.any(String), emotion: "neutral" });
    const modelCalls = g.calls.slice(before).filter((c) => c.url.includes(":generateContent"));
    expect(modelCalls).toHaveLength(1);
    const parts = modelCalls[0].body.contents[0].parts;
    expect(parts.some((p: any) => p.inline_data || p.inlineData)).toBe(false);
    expect(userText(modelCalls[0].body)).toContain("سلام ایستگاه کجاست");
    expect(userText(modelCalls[0].body)).toContain("いらっしゃいませ");
    const stats = await readStats(env.CN_KV);
    expect(stats.requests.converse_device).toBe(1);
    expect(stats.requests.converse_gemini ?? 0).toBe(0);
  });

  it("optional Gemini audio fallback attaches the audio inline in the same single call", async () => {
    const env = makeEnv();
    const g = fake({ converse: () => converseReply({ transcript: "駅はどこですか", detected: "ja" }) });
    const token = await setup(env, g.fetchFn);
    const before = g.calls.length;
    const r = await call(env, g.fetchFn, "/v1/converse", { audio: { mime: "audio/wav", data: "UklGRg==" }, from: "ja", to: "fa" }, token);
    expect(r.status).toBe(200);
    expect(r.body.stt).toBe("gemini");
    const modelCalls = g.calls.slice(before).filter((c) => c.url.includes(":generateContent"));
    expect(modelCalls).toHaveLength(1);
    expect(JSON.stringify(modelCalls[0].body.contents[0].parts)).toContain("UklGRg==");
  });

  it("misaligned segments fall back to one whole-sentence segment with a Persian warning", async () => {
    const env = makeEnv();
    const g = fake({ converse: () => converseReply({ segments: [{ ja: "駅", fa: "ایستگاه" }] }) });
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "/v1/converse", { text: "ایستگاه کجاست", from: "fa", to: "ja" }, token);
    expect(r.status).toBe(200);
    expect(r.body.segments).toHaveLength(1);
    expect(r.body.segments[0].ja).toBe(r.body.japanese);
    expect(r.body.warnings_fa.length).toBe(1);
  });

  it("too few variants is unusable output: the router tries the next model", async () => {
    const env = makeEnv();
    let n = 0;
    const g = fake({ converse: () => (n++ === 0 ? converseReply({ variants: [] }) : converseReply()) });
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "/v1/converse", { text: "ممنون", from: "fa", to: "ja", want_variants: true }, token);
    expect(r.status).toBe(200);
    expect(n).toBeGreaterThanOrEqual(2);
  });

  it("bad request gets a Persian message", async () => {
    const env = makeEnv();
    const g = fake();
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "/v1/converse", { from: "fa", to: "ja" }, token);
    expect(r.status).toBe(400);
    expect(r.body.error.message_fa).toContain("لازم");
  });
});
