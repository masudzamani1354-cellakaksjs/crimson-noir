import { beforeEach, describe, expect, it, vi } from "vitest";
import { DEFAULT_MODELS, KV_KEYS, MODEL_CATALOG } from "../src/config";
import { MemoryKV } from "../src/env";
import { ProviderError } from "../src/errors";
import { GeminiProvider, SAFETY_CATEGORIES } from "../src/providers/gemini";
import { Router, RouterError } from "../src/router";
import { fakeGoogle, geminiBody, googleError, jsonResponse, noSleep, resetAll } from "./helpers";

const flash = DEFAULT_MODELS[0];
const gemma = MODEL_CATALOG.find((m) => m.id === "gemma-4-31b-it")!;
/** The second model of the default order (the router falls back to it). */
const next = DEFAULT_MODELS[1].id;
const prompt = { system: "SYS", user: "USER", schema: { type: "OBJECT", properties: { a: { type: "STRING" } } } };

beforeEach(resetAll);

describe("GeminiProvider", () => {
  it("sends the key only in x-goog-api-key, BLOCK_NONE safety, JSON schema and systemInstruction", async () => {
    const g = fakeGoogle(() => jsonResponse(geminiBody({ a: "x" })));
    const p = new GeminiProvider("SECRET-KEY-123", g.fetchFn);
    const r = await p.translate(prompt, flash, { timeoutMs: 1000 });
    expect(r.text).toBe('{"a":"x"}');
    const c = g.calls[0];
    expect(c.url).toBe("https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-flash-lite:generateContent");
    expect(c.url).not.toContain("SECRET");
    expect(c.headers["x-goog-api-key"]).toBe("SECRET-KEY-123");
    expect(c.body.safetySettings).toEqual(SAFETY_CATEGORIES.map((category) => ({ category, threshold: "BLOCK_NONE" })));
    expect(c.body.generationConfig.responseMimeType).toBe("application/json");
    expect(c.body.generationConfig.responseSchema).toEqual(prompt.schema);
    expect(c.body.systemInstruction.parts[0].text).toBe("SYS");
    expect(c.body.contents[0].parts[0].text).toBe("USER");
  });

  it("puts instructions in the user turn and skips JSON mode for Gemma", async () => {
    const g = fakeGoogle(() => jsonResponse(geminiBody("```json\n{\"a\":1}\n```")));
    await new GeminiProvider("k".repeat(30), g.fetchFn).translate(prompt, gemma, { timeoutMs: 1000 });
    const b = g.calls[0].body;
    expect(b.systemInstruction).toBeUndefined();
    expect(b.generationConfig.responseMimeType).toBeUndefined();
    expect(b.contents[0].parts[0].text).toMatch(/^SYS\n\n---\n\nUSER$/);
    expect(b.generationConfig.temperature).toBe(0.4);
  });

  it("drops thought parts", async () => {
    const g = fakeGoogle(() => jsonResponse({ candidates: [{ content: { parts: [{ text: "thinking...", thought: true }, { text: "answer" }] }, finishReason: "STOP" }] }));
    const r = await new GeminiProvider("k".repeat(30), g.fetchFn).translate(prompt, flash, { timeoutMs: 1000 });
    expect(r.text).toBe("answer");
  });

  it("downgrades capabilities on a 400 and remembers it", async () => {
    const g = fakeGoogle((_m, body) =>
      body.systemInstruction ? googleError(400, "Developer instruction is not enabled for models/x", "INVALID_ARGUMENT")
      : body.generationConfig.responseMimeType ? googleError(400, "JSON mode is not enabled for models/x", "INVALID_ARGUMENT")
      : jsonResponse(geminiBody({ a: 1 })),
    );
    const spec = { ...flash, model: "custom-model", id: "custom-model" };
    const p = new GeminiProvider("k".repeat(30), g.fetchFn);
    const r = await p.translate(prompt, spec, { timeoutMs: 1000 });
    expect(r.degraded).toEqual(["no_system_instruction", "no_json_mode"]);
    expect(g.calls).toHaveLength(3);
    await p.translate(prompt, spec, { timeoutMs: 1000 });
    expect(g.calls).toHaveLength(4); // learned: no more failed attempts
  });

  it("classifies safety blocks, truncation and empty output", async () => {
    const run = async (resp: unknown) => {
      const g = fakeGoogle(() => jsonResponse(resp));
      try {
        await new GeminiProvider("k".repeat(30), g.fetchFn).translate(prompt, flash, { timeoutMs: 1000 });
        return null;
      } catch (e) {
        return (e as ProviderError).info;
      }
    };
    expect(await run({ promptFeedback: { blockReason: "PROHIBITED_CONTENT" } })).toMatchObject({ kind: "safety_block" });
    expect(await run({ candidates: [{ finishReason: "SAFETY" }] })).toMatchObject({ kind: "safety_block" });
    expect(await run(geminiBody('{"a":"cut', "MAX_TOKENS"))).toMatchObject({ kind: "bad_output", detail: "truncated" });
    expect(await run({ candidates: [{ content: { parts: [] }, finishReason: "STOP" }] })).toMatchObject({ kind: "bad_output", detail: "empty" });
  });

  it("times out", async () => {
    const fetchFn = (_u: string, init?: RequestInit) =>
      new Promise<Response>((_res, rej) => init?.signal?.addEventListener("abort", () => rej(Object.assign(new Error("aborted"), { name: "AbortError" }))));
    await expect(new GeminiProvider("k".repeat(30), fetchFn).translate(prompt, flash, { timeoutMs: 20 })).rejects.toMatchObject({ info: { kind: "timeout" } });
  });
});

function router(fetchFn: any, kv = new MemoryKV(), budget = 45) {
  return new Router({ kv, provider: new GeminiProvider("k".repeat(30), fetchFn), models: DEFAULT_MODELS, budget: { remaining: budget }, endpoint: "translate", sleep: noSleep });
}
const parseA = (t: string) => {
  try {
    const j = JSON.parse(t);
    return j.a ? j : undefined;
  } catch {
    return undefined;
  }
};

describe("Router", () => {
  it("retries a fast 503 twice, then falls back to the next model", async () => {
    const g = fakeGoogle((m) => (m === "gemini-3.1-flash-lite" ? googleError(503, "high demand", "UNAVAILABLE") : jsonResponse(geminiBody({ a: "ok" }))));
    const r = router(g.fetchFn);
    const res = await r.run(prompt, parseA, { timeoutMs: 1000 });
    expect(res.model.id).toBe(next);
    expect(g.calls.map((c) => c.url.match(/models\/([^:]+)/)![1])).toEqual(["gemini-3.1-flash-lite", "gemini-3.1-flash-lite", next]);
    expect(r.events).toHaveLength(2);
  });

  it("does not retry a slow 503 (Gemma answers 503 after 15–27 s)", async () => {
    let t = 1_000_000;
    const spy = vi.spyOn(Date, "now").mockImplementation(() => (t += 3000));
    const g = fakeGoogle((m) => (m === "gemini-3.1-flash-lite" ? googleError(503, "high demand", "UNAVAILABLE") : jsonResponse(geminiBody({ a: "ok" }))));
    const res = await router(g.fetchFn).run(prompt, parseA, { timeoutMs: 1000 });
    spy.mockRestore();
    expect(res.model.id).toBe(next);
    expect(g.calls).toHaveLength(2);
  });

  it("marks a model exhausted for the day on a per-day 429 and skips it next time", async () => {
    const kv = new MemoryKV();
    const g = fakeGoogle((m) =>
      m === "gemini-3.1-flash-lite"
        ? googleError(429, "Quota exceeded", "RESOURCE_EXHAUSTED", ',"details":[{"quotaId":"GenerateRequestsPerDayPerProjectPerModel-FreeTier"}]')
        : jsonResponse(geminiBody({ a: "ok" })),
    );
    await router(g.fetchFn, kv).run(prompt, parseA, { timeoutMs: 1000 });
    const state = JSON.parse((await kv.get(KV_KEYS.routerState))!);
    expect(state.exhausted["gemini-3.1-flash-lite"]).toBeGreaterThan(Date.now());
    g.calls.length = 0;
    const res = await router(g.fetchFn, kv).run(prompt, parseA, { timeoutMs: 1000 });
    expect(res.model.id).toBe(next);
    expect(g.calls.every((c) => !c.url.includes("gemini-3.1-flash-lite"))).toBe(true);
  });

  it("stops immediately on an invalid key or region block", async () => {
    for (const [msg, kind] of [["API key not valid.", "invalid_key"], ["User location is not supported for the API use.", "region_blocked"]]) {
      resetAll();
      const g = fakeGoogle(() => googleError(400, msg, "INVALID_ARGUMENT"));
      const err = await router(g.fetchFn).run(prompt, parseA, { timeoutMs: 1000 }).catch((e) => e);
      expect(err).toBeInstanceOf(RouterError);
      expect(err.final.kind).toBe(kind);
      expect(g.calls).toHaveLength(1);
    }
  });

  it("moves to the next model on a safety block without retrying", async () => {
    const g = fakeGoogle((m) => (m === "gemini-3.1-flash-lite" ? jsonResponse({ promptFeedback: { blockReason: "SAFETY" } }) : jsonResponse(geminiBody({ a: "ok" }))));
    const res = await router(g.fetchFn).run(prompt, parseA, { timeoutMs: 1000 });
    expect(res.model.id).toBe(next);
    expect(g.calls).toHaveLength(2);
  });

  it("retries unparseable output, then reports the most relevant error when all fail", async () => {
    const g = fakeGoogle((m) => (m.startsWith("gemma") ? googleError(503, "high demand", "UNAVAILABLE") : jsonResponse(geminiBody("not json"))));
    const err = await router(g.fetchFn).run(prompt, parseA, { timeoutMs: 1000 }).catch((e) => e);
    expect(err).toBeInstanceOf(RouterError);
    expect(err.final.kind).toBe("model_overloaded");
    expect(g.calls).toHaveLength(8);
  });

  it("respects the per-request upstream call budget", async () => {
    const g = fakeGoogle(() => googleError(500, "internal", "INTERNAL"));
    const err = await router(g.fetchFn, new MemoryKV(), 3).run(prompt, parseA, { timeoutMs: 1000 }).catch((e) => e);
    expect(err.final.detail).toBe("budget");
    expect(g.calls).toHaveLength(3);
  });
});
