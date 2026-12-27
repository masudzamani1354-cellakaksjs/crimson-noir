// Audit 2026-12-27: Persian fixer leaves «می» (wine) alone and only touches Persian fields; the request's KV reads
// run side by side instead of one after another.
import { beforeEach, describe, expect, it } from "vitest";
import { MemoryKV } from "../src/env";
import { handleRequest } from "../src/index";
import { normalizePersian } from "../src/persian";
import { parseTranslation } from "../src/translate";
import { ctx, fakeGoogle, geminiBody, jsonResponse, makeEnv, noSleep, resetAll, sourceOf } from "./helpers";

beforeEach(resetAll);
const Z = "\u200c";

describe("Persian fixer: «می» prefix vs «می» (wine)", () => {
  it("joins the verb prefix", () => {
    expect(normalizePersian("من می روم")).toBe(`من می${Z}روم`);
    expect(normalizePersian("او می گفت و می خورد")).toBe(`او می${Z}گفت و می${Z}خورد`);
    expect(normalizePersian("آنها می کنند")).toBe(`آنها می${Z}کنند`);
    expect(normalizePersian("تو می گویی")).toBe(`تو می${Z}گویی`);
    expect(normalizePersian("نمی دانم")).toBe(`نمی${Z}دانم`);
    expect(normalizePersian("«نمی خواهم»")).toBe(`«نمی${Z}خواهم»`);
  });
  it("leaves «می» the noun alone when the next word is not a verb", () => {
    expect(normalizePersian("جام می ناب")).toBe("جام می ناب");
    expect(normalizePersian("بیار آن می کهنه را")).toBe("بیار آن می کهنه را");
    expect(normalizePersian("ساقی می و معشوق")).toBe("ساقی می و معشوق");
    expect(normalizePersian("می لعل فام")).toBe("می لعل فام");
    expect(normalizePersian("این می است")).toBe("این می است");
  });
});

describe("Persian fixer runs on Persian fields only", () => {
  const model = (o: unknown) => JSON.stringify(o);
  it("fa→ja: the Japanese translation and glossary targets are untouched; Persian fields are fixed", () => {
    const ja = "え、マジ !? ( 笑 ) : 了解 .";
    const out = parseTranslation(
      model({ japanese: ja, back_translation_fa: "می روم کتاب های من", notes: ["نکته ."], glossary: [{ source: "كتاب", target: "本 !" }] }),
      true,
      "fa-ja",
    )!;
    expect(out.translation).toBe(ja);
    expect(out.literal).toBe(`می${Z}روم کتاب${Z}های من`);
    expect(out.notes[0].note_fa).toBe("نکته.");
    expect(out.glossary).toEqual([{ source: "کتاب", target: "本 !" }]);
  });
  it("ja→fa: the translation is fixed, the Japanese glossary source is not", () => {
    const out = parseTranslation(model({ translation: "علي می روم !", glossary: [{ source: "行く !", target: "رفتن" }] }), false, "ja-fa")!;
    expect(out.translation).toBe(`علی می${Z}روم!`);
    expect(out.glossary).toEqual([{ source: "行く !", target: "رفتن" }]);
  });
});

/** KV whose reads each take [ms] (like Workers KV at the edge); counts the most reads in flight at once. */
class SlowKV extends MemoryKV {
  inFlight = 0;
  maxInFlight = 0;
  reads = 0;
  constructor(private ms: number) {
    super();
  }
  override async get(key: string) {
    this.reads++;
    if (process.env.KVLOG) console.log("get", key.slice(0, 20), Date.now() % 100000);
    this.inFlight++;
    this.maxInFlight = Math.max(this.maxInFlight, this.inFlight);
    await new Promise((r) => setTimeout(r, this.ms));
    this.inFlight--;
    return super.get(key);
  }
}

describe("KV reads before a translation run side by side", () => {
  it("a translate request with 60 ms KV reads costs ~2–3 read rounds, not 6", async () => {
    const kv = new SlowKV(0);
    const env = makeEnv(kv);
    const g = fakeGoogle((_m, body) => jsonResponse(geminiBody({ translation: `ترجمه ${sourceOf(body)}`, notes: [], uncertainty: [], glossary: [] })));
    const call = async (path: string, body: unknown, token?: string) => {
      const headers: Record<string, string> = { "content-type": "application/json" };
      if (token) headers["x-cn-token"] = token;
      const t = Date.now();
      const res = await handleRequest(new Request("https://api.test" + path, { method: "POST", headers, body: JSON.stringify(body) }), env, ctx, { fetchFn: g.fetchFn, sleep: noSleep });
      const ms = Date.now() - t; // what the app waits for; stats flushes run after the response (waitUntil)
      await Promise.all(ctx.pending.splice(0));
      return { status: res.status, body: (await res.json()) as any, ms };
    };
    const token = (await call("/v1/setup", { setup_code: "test-setup-code-123", gemini_key: "AIza" + "x".repeat(35) })).body.access_token as string;
    (kv as any).ms = 60;
    kv.maxInFlight = 0;
    kv.reads = 0;
    const r = await call("/v1/translate", { text: "猫が好きです。", direction: "ja-fa" }, token);
    const ms = r.ms;
    expect(r.status).toBe(200);
    expect(r.body.translation_natural).toContain("ترجمه");
    // token, key, router order, cache, router state, usage = 6 reads; one after another that is ≥ 360 ms
    expect(kv.reads).toBeGreaterThanOrEqual(6);
    expect(kv.maxInFlight).toBeGreaterThanOrEqual(3);
    expect(ms).toBeLessThan(250);
    console.log(`translate with 60 ms KV reads: ${ms} ms, ${kv.reads} reads, up to ${kv.maxInFlight} at once`);
  });

  it("a request without a token reads no Gemini key or router order", async () => {
    const kv = new SlowKV(0);
    const env = makeEnv(kv);
    const res = await handleRequest(new Request("https://api.test/v1/translate", { method: "POST", body: "{}" }), env, ctx, {});
    expect(res.status).toBe(503); // not set up: no token hash stored
    expect(kv.reads).toBe(1);
  });
});
