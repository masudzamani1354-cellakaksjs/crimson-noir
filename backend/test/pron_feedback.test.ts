// /v1/pron_feedback — optional AI pronunciation feedback (mocked Gemini only; never a real call, never TTS).
import { beforeEach, describe, expect, it } from "vitest";
import { handleRequest } from "../src/index";
import { buildPronPrompt, parsePron, PRON_LABEL, PRON_LIMITS, validatePron, type PronInput } from "../src/pron_feedback";
import { MemoryKV } from "../src/env";
import { ctx, fakeGoogle, geminiBody, googleError, jsonResponse, makeEnv, noSleep, resetAll } from "./helpers";

beforeEach(resetAll);
const BASE = "https://api.test";
async function call(env: any, fetchFn: any, method: string, path: string, body?: unknown, token?: string) {
  const headers: Record<string, string> = { "content-type": "application/json" };
  if (token) headers["x-cn-token"] = token;
  const res = await handleRequest(new Request(BASE + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) }), env, ctx, { fetchFn, sleep: noSleep });
  await Promise.all(ctx.pending.splice(0));
  return { status: res.status, body: (await res.json()) as any };
}
async function setup(env: any, fetchFn: any) {
  const r = await call(env, fetchFn, "POST", "/v1/setup", { setup_code: "test-setup-code-123", gemini_key: "AIza" + "x".repeat(35) });
  return r.body.access_token as string;
}
const WAV = Buffer.from("RIFF0000WAVEfmt ").toString("base64") + "A".repeat(400);
const faTips = { heard: "こんにちわ", overall: 72, summary: "خوب بود ولی «ん» کوتاه شد.", tips: [{ part: "length", text: "«ん» را یک مورای کامل نگه دار." }, { part: "pitch", text: "«に» را بالا بگو." }, { part: "weird", text: "یک نکته" }] };

describe("validatePron", () => {
  it("needs a target and base64 audio; caps sizes", () => {
    expect(validatePron({ target: "", audio: { data: WAV } })).toHaveProperty("error");
    expect(validatePron({ target: "こんにちは" })).toHaveProperty("error");
    expect(validatePron({ target: "こんにちは", audio: { mime: "text/html", data: WAV } })).toHaveProperty("error");
    expect(validatePron({ target: "こんにちは", audio: { data: "A".repeat(PRON_LIMITS.maxAudioB64 + 1) } })).toHaveProperty("error");
    expect(validatePron({ target: "x".repeat(PRON_LIMITS.maxTargetChars + 1), audio: { data: WAV } })).toHaveProperty("error");
    const v = validatePron({ target: " سلام ", lang: "fa", side: "ja", audio: { data: WAV } }) as PronInput;
    expect(v.target).toBe("سلام");
    expect(v.lang).toBe("fa");
    expect(v.side).toBe("ja");
    expect(v.audio.mime).toBe("audio/wav");
  });
});

describe("prompt", () => {
  it("attaches the audio, checks mora/pitch for ja and vowels/ق غ/ezafe/stress for fa", () => {
    const j = buildPronPrompt(validatePron({ target: "こんにちは", lang: "ja", side: "fa", audio: { data: WAV } }) as PronInput);
    expect(j.inline![0].mimeType).toBe("audio/wav");
    expect(j.system).toMatch(/pitch accent/);
    expect(j.system).toMatch(/small っ/);
    expect(j.system).toMatch(/Persian a teenager/);
    const f = buildPronPrompt(validatePron({ target: "کتابِ من", lang: "fa", side: "ja", audio: { data: WAV } }) as PronInput);
    for (const k of ["long vowels", "ق/غ", "خ", "ezafe", "stress"]) expect(f.system).toContain(k);
    expect(f.system).toMatch(/easy Japanese/);
  });
});

describe("parsePron", () => {
  const fa = validatePron({ target: "こんにちは", lang: "ja", side: "fa", audio: { data: WAV } }) as PronInput;
  it("clamps the score, keeps known parts, needs the side's language", () => {
    const a = parsePron(fa, JSON.stringify({ ...faTips, overall: 140 }))!;
    expect(a.overall).toBe(100);
    expect(a.tips.map((t) => t.part)).toEqual(["length", "pitch", "other"]);
    expect(a.heard).toBe("こんにちわ");
    expect(parsePron(fa, JSON.stringify({ heard: "x", overall: 50, summary: "good job", tips: [{ part: "sounds", text: "say n longer" }] }))).toBeUndefined();
    expect(parsePron(fa, "not json")).toBeUndefined();
  });
});

describe("POST /v1/pron_feedback", () => {
  it("needs the token", async () => {
    const env = makeEnv();
    const { fetchFn } = fakeGoogle(() => jsonResponse(geminiBody(faTips)));
    await setup(env, fetchFn);
    expect((await call(env, fetchFn, "POST", "/v1/pron_feedback", { target: "こんにちは", audio: { data: WAV } })).status).toBe(401);
  });
  it("sends the audio inline to a text model (never TTS, never Gemma), labels AI, writes no KV", async () => {
    const kv = new MemoryKV();
    const env = makeEnv(kv);
    const { fetchFn, calls } = fakeGoogle(() => jsonResponse(geminiBody(faTips)));
    const tok = await setup(env, fetchFn);
    const before = calls.length;
    const r = await call(env, fetchFn, "POST", "/v1/pron_feedback", { target: "こんにちは", lang: "ja", side: "fa", audio: { mime: "audio/wav", data: WAV } }, tok);
    expect(r.status).toBe(200);
    expect(r.body.ai).toBe(true);
    expect(r.body.label).toBe(PRON_LABEL.fa);
    expect(r.body.label_ja).toBe("AIのフィードバック（まちがいの可能性あり）");
    expect(r.body.overall).toBe(72);
    const mine = calls.slice(before);
    expect(mine.length).toBe(1);
    expect(mine[0].url).not.toMatch(/tts|gemma/i);
    expect(JSON.stringify(mine[0].body)).toContain("inlineData");
    const keys: string[] = [];
    for (const k of (await (kv as any).list?.())?.keys ?? []) keys.push(k.name);
    for (const k of keys) expect(k.startsWith("pron")).toBe(false);
  });
  it("quota for the day → 429 with reset_at and honest messages", async () => {
    const env = makeEnv();
    const { fetchFn } = fakeGoogle((model) => (model.includes("tts") ? jsonResponse({}) : googleError(429, "Quota exceeded for metric: generate_content_free_tier_requests, limit: 20 per day PerDay", "RESOURCE_EXHAUSTED")));
    const tok = await setup(env, fetchFn);
    const r = await call(env, fetchFn, "POST", "/v1/pron_feedback", { target: "سلام", lang: "fa", side: "ja", audio: { data: WAV } }, tok);
    expect(r.status).toBe(429);
    expect(r.body.error.message_ja).toBe("今日のAI利用上限に達しました。");
  });
});
