import { beforeEach, describe, expect, it, vi } from "vitest";
import { DEFAULT_MODELS, DEFAULT_ORDER, KV_KEYS, MODEL_CATALOG } from "../src/config";
import { MemoryKV } from "../src/env";
import { GeminiProvider } from "../src/providers/gemini";
import { handleHealth } from "../src/health";
import { loadModels, Router } from "../src/router";
import { handleRouterConfig } from "../src/routercfg";
import { loadUsage } from "../src/usage";
import { fakeGoogle, geminiBody, googleError, jsonResponse, resetAll } from "./helpers";

const prompt = { system: "SYS", user: "USER" };
const parseA = (t: string) => {
  try {
    const j = JSON.parse(t);
    return j.a ? j : undefined;
  } catch {
    return undefined;
  }
};
const hydrogen = MODEL_CATALOG.find((m) => m.id === "gemini-4-hydrogen")!;
const flash38 = MODEL_CATALOG.find((m) => m.id === "gemini-3.8-flash")!;
const lite = MODEL_CATALOG.find((m) => m.id === "gemini-3.1-flash-lite")!;
const cascade = [hydrogen, flash38, ...DEFAULT_MODELS];
const modelOf = (url: string) => url.match(/models\/([^:]+)/)![1];

function mk(fetchFn: any, kv: MemoryKV, endpoint = "translate", sleep = async (_ms: number) => {}) {
  return new Router({ kv, provider: new GeminiProvider("k".repeat(30), fetchFn), models: cascade, budget: { remaining: 45 }, endpoint, sleep });
}

beforeEach(resetAll);

describe("quality cascade", () => {
  it("default order drops the slow 20-RPD models; catalog keeps them with est_limit 20", () => {
    expect(DEFAULT_ORDER[0]).toBe("gemini-3.1-flash-lite");
    expect(DEFAULT_ORDER).not.toContain("gemini-4-hydrogen");
    expect(hydrogen).toMatchObject({ est_limit: 20, rpm: 5, scarce: true, endpoints: ["translate"] });
    expect(flash38).toMatchObject({ est_limit: 20, rpm: 5, scarce: true });
  });

  it("sends thinkingConfig and a shorter per-model timeout for the scarce models", async () => {
    const g = fakeGoogle(() => jsonResponse(geminiBody({ a: "ok" })));
    const r = await mk(g.fetchFn, new MemoryKV()).run(prompt, parseA, { timeoutMs: 90000 });
    expect(r.model.id).toBe("gemini-4-hydrogen");
    expect(g.calls[0].body.generationConfig.thinkingConfig).toEqual({ thinkingLevel: "low" });
  });

  it("drops an unsupported thinkingConfig on a 400 and remembers it", async () => {
    const g = fakeGoogle((_m, body) => (body.generationConfig.thinkingConfig ? googleError(400, "Thinking level LOW is not supported for this model.", "INVALID_ARGUMENT") : jsonResponse(geminiBody({ a: "ok" }))));
    const p = new GeminiProvider("k".repeat(30), g.fetchFn);
    const r = await p.translate(prompt, hydrogen, { timeoutMs: 1000 });
    expect(r.degraded).toEqual(["no_thinking_config"]);
  });

  it("counts scarce-model usage in KV per Pacific day and skips the model at its daily limit", async () => {
    const kv = new MemoryKV();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ a: "ok" })));
    await mk(g.fetchFn, kv).run(prompt, parseA, { timeoutMs: 1000 });
    expect((await loadUsage(kv)).used["gemini-4-hydrogen"]).toBe(1);
    // simulate 20 used today
    const doc = await loadUsage(kv);
    doc.used["gemini-4-hydrogen"] = 20;
    doc.recent = {};
    await kv.put(KV_KEYS.usage, JSON.stringify(doc));
    resetAll();
    g.calls.length = 0;
    const r = await mk(g.fetchFn, kv).run(prompt, parseA, { timeoutMs: 1000 });
    expect(r.model.id).toBe("gemini-3.8-flash");
    expect(g.calls.map((c) => modelOf(c.url))).toEqual(["gemini-3.8-flash"]);
  });

  it("does not persist high-quota model usage to KV (free-plan write budget)", async () => {
    const kv = new MemoryKV();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ a: "ok" })));
    await new Router({ kv, provider: new GeminiProvider("k".repeat(30), g.fetchFn), models: DEFAULT_MODELS, budget: { remaining: 5 }, endpoint: "translate" }).run(prompt, parseA, { timeoutMs: 1000 });
    expect(await kv.get(KV_KEYS.usage)).toBeNull();
  });

  it("waits for an RPM slot when it frees within 15 s, otherwise falls through", async () => {
    let now = 10_000_000;
    const spy = vi.spyOn(Date, "now").mockImplementation(() => now);
    try {
      const kv = new MemoryKV();
      const g = fakeGoogle(() => jsonResponse(geminiBody({ a: "ok" })));
      const sleeps: number[] = [];
      const sleep = async (ms: number) => {
        sleeps.push(ms);
        now += ms;
      };
      // 5 Hydrogen calls 50 s ago → slot frees in ~10 s → wait
      const doc = { date: (await loadUsage(kv)).date, used: { "gemini-4-hydrogen": 5 }, recent: { "gemini-4-hydrogen": [now - 50000, now - 50000, now - 49000, now - 48000, now - 47000] } };
      await kv.put(KV_KEYS.usage, JSON.stringify(doc));
      const r1 = mk(g.fetchFn, kv, "translate", sleep);
      const res = await r1.run(prompt, parseA, { timeoutMs: 1000 });
      expect(res.model.id).toBe("gemini-4-hydrogen");
      expect(sleeps[0]).toBeGreaterThan(9000);
      expect(sleeps[0]).toBeLessThanOrEqual(15000);
      expect(r1.events.some((e) => e.kind === "rpm_wait")).toBe(true);

      // 5 Hydrogen calls just now → next slot in ~60 s → skip to 3.8 Flash without waiting
      resetAll();
      const doc2 = { date: doc.date, used: { "gemini-4-hydrogen": 6 }, recent: { "gemini-4-hydrogen": [now - 1000, now - 900, now - 800, now - 700, now - 600] } };
      await kv.put(KV_KEYS.usage, JSON.stringify(doc2));
      sleeps.length = 0;
      g.calls.length = 0;
      const r2 = mk(g.fetchFn, kv, "translate", sleep);
      const res2 = await r2.run(prompt, parseA, { timeoutMs: 1000 });
      expect(res2.model.id).toBe("gemini-3.8-flash");
      expect(sleeps).toEqual([]);
      expect(r2.events.some((e) => e.kind === "rpm_skip")).toBe(true);
    } finally {
      spy.mockRestore();
    }
  });

  it("waits and retries on a per-minute 429 with a short retryDelay", async () => {
    let n = 0;
    const g = fakeGoogle((m) => (m === "gemini-4-hydrogen" && n++ === 0 ? googleError(429, "Quota exceeded per minute", "RESOURCE_EXHAUSTED", ',"details":[{"retryDelay":"7s"}]') : jsonResponse(geminiBody({ a: "ok" }))));
    const sleeps: number[] = [];
    const r = mk(g.fetchFn, new MemoryKV(), "translate", async (ms) => void sleeps.push(ms));
    const res = await r.run(prompt, parseA, { timeoutMs: 1000 });
    expect(res.model.id).toBe("gemini-4-hydrogen");
    expect(sleeps).toEqual([7000]);
  });

  it("marks a scarce model exhausted on a daily 429 and falls through", async () => {
    const kv = new MemoryKV();
    const g = fakeGoogle((m) => (m === "gemini-4-hydrogen" ? googleError(429, "Quota exceeded", "RESOURCE_EXHAUSTED", ',"details":[{"quotaId":"GenerateRequestsPerDayPerProjectPerModel-FreeTier"}]') : jsonResponse(geminiBody({ a: "ok" }))));
    const res = await mk(g.fetchFn, kv).run(prompt, parseA, { timeoutMs: 1000 });
    expect(res.model.id).toBe("gemini-3.8-flash");
    expect(JSON.parse((await kv.get(KV_KEYS.routerState))!).exhausted["gemini-4-hydrogen"]).toBeGreaterThan(Date.now());
  });

  it("keeps scarce models for translate only", async () => {
    const g = fakeGoogle(() => jsonResponse(geminiBody({ a: "ok" })));
    const res = await mk(g.fetchFn, new MemoryKV(), "analyze").run(prompt, parseA, { timeoutMs: 1000 });
    expect(res.model.id).toBe("gemini-3.1-flash-lite");
  });

  it("health never probes scarce models live", async () => {
    const kv = new MemoryKV();
    const g = fakeGoogle(() => jsonResponse(geminiBody("ok")));
    const body = await handleHealth(kv, new GeminiProvider("k".repeat(30), g.fetchFn), cascade, { force: true });
    expect(g.calls.some((c) => c.url.includes("hydrogen") || c.url.includes("3.8-flash"))).toBe(false);
    const h = body.providers.find((p: any) => p.id === "gemini-4-hydrogen");
    expect(h).toMatchObject({ probed: false, scarce: true, label_fa: "Hydrogen", quota: { est_limit: 20 } });
  });
});

describe("/v1/router config", () => {
  it("reads the default, writes a custom order, rejects bad input, and resets", async () => {
    const kv = new MemoryKV();
    let r: any = await handleRouterConfig(kv, "GET", null, "rid");
    expect(r.body.order).toEqual(DEFAULT_ORDER);
    expect(r.body.custom).toBe(false);
    expect(r.body.catalog.map((c: any) => c.id)).toContain("gemini-4-hydrogen");

    r = await handleRouterConfig(kv, "PUT", { order: ["gemini-3.8-flash", "gemini-3.1-flash-lite"] }, "rid");
    expect(r.status).toBe(200);
    expect(r.body.order).toEqual(["gemini-3.8-flash", "gemini-3.1-flash-lite"]);
    expect((await loadModels(kv)).map((m) => m.id)).toEqual(["gemini-3.8-flash", "gemini-3.1-flash-lite"]);

    expect((await handleRouterConfig(kv, "PUT", { order: ["nope"] }, "rid")).status).toBe(400);
    expect((await handleRouterConfig(kv, "PUT", { order: ["gemini-4-hydrogen"] }, "rid")).status).toBe(400);
    expect((await handleRouterConfig(kv, "PUT", { order: "x" }, "rid")).status).toBe(400);

    r = await handleRouterConfig(kv, "PUT", { order: null }, "rid");
    expect(r.body.order).toEqual(DEFAULT_ORDER);
    expect(lite.est_limit).toBe(500);
  });
});
