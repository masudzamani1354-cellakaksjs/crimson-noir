// Persian voices: Edge fa-IR (Dilara/Farid, no styles) on /v1/tts-neural, and the Gemini Persian voices with an
// emotion style on /v1/tts (small free quota → KV cache + Persian quota notice). Text is never filtered.
import { beforeEach, describe, expect, it } from "vitest";
import { MemoryKV } from "../src/env";
import { buildSsml, FA_NEURAL_VOICES, handleTtsNeural, synthEdge, validateNeural } from "../src/tts_neural";
import type { Connect, NeuralSocket } from "../src/tts_neural";
import { FA_QUOTA_MSG, FA_RPM_MSG, FA_TTS_VOICES, handleTts, resetTtsState, validateTts } from "../src/tts";
import { classifyHttp } from "../src/errors";

/** Crude Persian sample (insults + sexual words): must reach the voice character for character. */
const CRUDE_FA = "خفه شو عوضیِ بی‌شرف! کُس‌کش، گمشو بیرون؛ دیگه نمی‌خوام ریخت نحستو ببینم.";

beforeEach(() => resetTtsState());

function fakeEdge(sent: string[] = []): Connect {
  return async () => {
    let onMsg: (d: string | ArrayBuffer) => void = () => {};
    const sock: NeuralSocket = {
      send: (d) => {
        sent.push(d);
        if (d.includes("Path:ssml")) {
          setTimeout(() => {
            const head = new TextEncoder().encode("X-RequestId:x\r\nContent-Type:audio/mpeg\r\nPath:audio\r\n");
            const a = new Uint8Array(4000);
            const b = new Uint8Array(2 + head.length + a.length);
            b[0] = head.length >> 8;
            b[1] = head.length & 0xff;
            b.set(head, 2);
            b.set(a, 2 + head.length);
            onMsg(b.buffer);
            onMsg("X-RequestId:x\r\nPath:turn.end\r\n\r\n{}");
          }, 1);
        }
      },
      close: () => {},
      onMessage: (cb) => (onMsg = cb),
      onClose: () => {},
    };
    return sock;
  };
}

describe("Edge fa-IR voices", () => {
  it("Persian text only with a fa-IR voice; Japanese voices still refuse Persian", () => {
    expect(FA_NEURAL_VOICES).toEqual(["fa-IR-DilaraNeural", "fa-IR-FaridNeural"]);
    expect(validateNeural({ text: "سلام", voice: "fa-IR-DilaraNeural" })).toMatchObject({ voice: "fa-IR-DilaraNeural", text: "سلام" });
    expect(validateNeural({ text: "سلام", voice: "fa-IR-FaridNeural" })).toMatchObject({ voice: "fa-IR-FaridNeural" });
    expect(validateNeural({ text: "سلام", voice: "ja-JP-NanamiNeural" })).toHaveProperty("error");
    expect(validateNeural({ text: "سلام" })).toHaveProperty("error");
    expect(validateNeural({ text: "سلام", voice: "fa-IR-NobodyNeural" })).toHaveProperty("error");
  });

  it("SSML language follows the voice; no express-as style is ever sent (fa-IR has none)", () => {
    const v = validateNeural({ text: "سلام دنیا", voice: "fa-IR-DilaraNeural" }) as any;
    const ssml = buildSsml(v);
    expect(ssml).toContain("xml:lang='fa-IR'");
    expect(ssml).not.toContain("express-as");
    expect(buildSsml(validateNeural({ text: "こんにちは" }) as any)).toContain("xml:lang='ja-JP'");
  });

  it("uncensored: crude Persian reaches the socket unchanged", async () => {
    const v = validateNeural({ text: CRUDE_FA, voice: "fa-IR-FaridNeural" }) as any;
    expect(v.text).toBe(CRUDE_FA);
    const sent: string[] = [];
    await synthEdge(v, fakeEdge(sent));
    expect(sent.find((s) => s.includes("Path:ssml"))).toContain(CRUDE_FA);
  });

  it("cache key includes the voice; a failure says so in Persian with no substitution promise", async () => {
    const kv = new MemoryKV();
    const a = await handleTtsNeural({ text: "سلام", voice: "fa-IR-DilaraNeural" }, kv, "r1", fakeEdge());
    expect(a.status).toBe(200);
    expect((a.body as any).voice).toBe("fa-IR-DilaraNeural");
    const b = await handleTtsNeural({ text: "سلام", voice: "fa-IR-FaridNeural" }, kv, "r2", fakeEdge());
    expect((b.body as any).cached).toBe(false);
    const c = await handleTtsNeural({ text: "سلام", voice: "fa-IR-DilaraNeural" }, kv, "r3", fakeEdge());
    expect((c.body as any).cached).toBe(true);
    const fail: Connect = async () => {
      throw new Error("edge: HTTP 403");
    };
    const d = await handleTtsNeural({ text: "خداحافظ", voice: "fa-IR-DilaraNeural" }, kv, "r4", fail);
    expect(d.status).toBe(502);
    expect(JSON.stringify(d.body)).toContain("Piper");
    expect(JSON.stringify(d.body)).not.toContain("صدای دیگری پخش");
  });
});

const PCM_B64 = btoa(String.fromCharCode(...new Uint8Array(480)));
const audioOk = () =>
  new Response(JSON.stringify({ steps: [{ content: [{ type: "audio", data: PCM_B64, mime_type: "audio/L16;codec=pcm;rate=24000" }] }] }), { status: 200 });

describe("Gemini Persian (emotional) voice", () => {
  it("validate: Persian only with lang fa and a fa-ir voice", () => {
    expect(validateTts({ text: "سلام" })).toHaveProperty("error");
    expect(validateTts({ text: "سلام", lang: "fa" })).toMatchObject({ lang: "fa", voice: FA_TTS_VOICES[0] });
    expect(validateTts({ text: "سلام", lang: "fa", voice: "fa-ir-csagent-1", style: "whispering" })).toMatchObject({ voice: "fa-ir-csagent-1", style: "whispering" });
    expect(validateTts({ text: "سلام", lang: "fa", voice: "ja-jp-assistant-4" })).toHaveProperty("error");
  });

  it("text and style go to Google unchanged; the result is kept in KV so a repeat costs no quota", async () => {
    const kv = new MemoryKV();
    const bodies: any[] = [];
    const fetchFn = async (_u: string, init?: RequestInit) => {
      bodies.push(JSON.parse(String(init?.body)));
      return audioOk();
    };
    const r1 = await handleTts({ text: CRUDE_FA, lang: "fa", style: "angry, shouting" }, "k", "r1", fetchFn as any, null, kv);
    expect(r1.status).toBe(200);
    expect(bodies[0].input[0].content[0].text).toBe(CRUDE_FA);
    expect(bodies[0].input[0].content[0].annotations[0].style).toBe("angry, shouting");
    expect(bodies[0].generation_config.speech_config[0].voice).toBe("fa-ir-techagent-1");
    const r2 = await handleTts({ text: CRUDE_FA, lang: "fa", style: "angry, shouting" }, "k", "r2", fetchFn as any, null, kv);
    expect((r2.body as any).cached).toBe(true);
    expect(bodies.length).toBe(1);
    // another emotion is another entry
    await handleTts({ text: CRUDE_FA, lang: "fa", style: "whispering" }, "k", "r3", fetchFn as any, null, kv);
    expect(bodies.length).toBe(2);
  });

  it("daily quota → Persian notice (never 'unlimited'); per-minute limit → wait-a-minute notice", async () => {
    const day = JSON.stringify({ error: { message: "Rate limit exceeded for model gemini-3.8-flash-tts (limit: 10 requests per day on Free Tier). Please retry in 4h1m58s or upgrade your tier.", code: "too_many_requests" } });
    const r = await handleTts({ text: "سلام", lang: "fa", style: "happy" }, "k", "r1", (async () => new Response(day, { status: 429 })) as any, null, new MemoryKV());
    expect(r.status).toBe(429);
    expect((r.body as any).error.message_fa ?? JSON.stringify(r.body)).toContain("سهمیه");
    expect(JSON.stringify(r.body)).toContain(FA_QUOTA_MSG);
    resetTtsState();
    const min = JSON.stringify({ error: { message: "Rate limit exceeded for model gemini-3.8-flash-tts (limit: 3 requests per minute on Free Tier). Please retry in 42s.", code: "too_many_requests" } });
    const m = await handleTts({ text: "سلام", lang: "fa", style: "happy" }, "k", "r2", (async () => new Response(min, { status: 429 })) as any, null, new MemoryKV());
    expect(JSON.stringify(m.body)).toContain(FA_RPM_MSG);
  });

  it("retry delay parsed from the new quota message format", () => {
    expect(classifyHttp(429, JSON.stringify({ error: { message: "limit: 3 requests per minute. Please retry in 42s" } })).retry_after_ms).toBe(42000);
    const d = classifyHttp(429, JSON.stringify({ error: { message: "limit: 10 requests per day. Please retry in 4h1m58s" } }));
    expect(d.detail).toBe("per_day");
    expect(d.retry_after_ms).toBe((4 * 3600 + 60 + 58) * 1000);
  });
});
