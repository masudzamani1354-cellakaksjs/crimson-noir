// «مکالمه» without limits (2026-12-27): rolling memory summary, long text chunked on sentence boundaries,
// identical requests answered from the KV cache, and an honest all-models-exhausted notice with the reset time.
import { beforeEach, describe, expect, it } from "vitest";
import { DEFAULT_MODELS } from "../src/config";
import { buildConversePrompt, CONVERSE_LIMITS, converseCacheKey, mergeConverse, parseConverse, SUMMARY_RULE, validateConverse } from "../src/converse";
import { handleRequest } from "../src/index";
import { nextPacificMidnight } from "../src/util";
import { ctx, fakeGoogle, geminiBody, googleError, jsonResponse, makeEnv, noSleep, resetAll, userText } from "./helpers";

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
const conv = (o: Record<string, unknown>) =>
  JSON.stringify({ transcript: "", detected: "fa", japanese: "はい。", japanese_kana: "はい。", persian: "بله.", english: "Yes.", segments: [], variants: [], notes_fa: [], ...o });

/** Echo model: the Japanese side is "J<n>。" for the n-th source sentence of the INPUT TEXT block. */
function echoModel(summary?: string) {
  return fakeGoogle((_m, body) => {
    const u = userText(body);
    const src = u.match(/INPUT TEXT:\n<<<\n([\s\S]*?)\n>>>/)?.[1] ?? "";
    const n = (src.match(/جمله (\d+)/g) ?? []).map((x) => x.replace("جمله ", ""));
    const ja = n.map((k) => `J${k}。`).join("");
    const out: Record<string, unknown> = { transcript: src, detected: "fa", japanese: ja || "はい。", japanese_kana: "", persian: src, english: "", segments: [{ ja: ja || "はい。", fa: src, en: "" }], variants: [], notes_fa: [] };
    if (summary && /MEMORY UPDATE/.test(u)) out.summary = summary;
    return jsonResponse(geminiBody(out));
  });
}

describe("validateConverse — limits", () => {
  it("accepts long text (internal cap only), keeps 12 recent turns of 600 chars, summary and fold turns", () => {
    const long = "سلام. ".repeat(1000).slice(0, CONVERSE_LIMITS.maxTotalChars);
    const v = validateConverse({ text: long, from: "fa", to: "ja", want_variants: false }) as any;
    expect(v.error).toBeUndefined();
    const ctxTurns = Array.from({ length: 30 }, (_, i) => ({ who: i % 2 ? "them" : "me", text: `t${i} ` + "x".repeat(900) }));
    const v2 = validateConverse({ text: "a", want_variants: false, context: ctxTurns, summary: "S".repeat(9000), summary_update: { previous: "P", turns: ctxTurns } }) as any;
    expect(v2.context).toHaveLength(12);
    expect(v2.context[0].text.startsWith("t18 ")).toBe(true);
    expect(v2.context[0].text.length).toBe(600);
    expect(v2.summary.length).toBe(CONVERSE_LIMITS.maxSummaryChars);
    expect(v2.summary_update.turns).toHaveLength(24);
    expect((validateConverse({ text: "x".repeat(CONVERSE_LIMITS.maxTotalChars + 1), want_variants: false }) as any).error).toMatch(/چند تکه/);
    expect((validateConverse({ text: "x".repeat(1300), want_variants: true }) as any).error).toMatch(/حالت‌های دیگه/);
    expect((validateConverse({ text: "a", want_variants: false, summary_update: { previous: "P", turns: [] } }) as any).summary_update).toBeUndefined();
  });

  it("the prompt carries the memory and the recent turns; the summary is asked for (schema + rule) only on a MEMORY UPDATE", () => {
    const v = validateConverse({ text: "سلام", from: "fa", to: "ja", want_variants: false, summary: "Tourist Reza booked room 402.", context: [{ who: "them", text: "いらっしゃいませ" }] }) as any;
    const p = buildConversePrompt(v);
    expect(p.user).toMatch(/CONVERSATION MEMORY[\s\S]*room 402/);
    expect(p.user).toMatch(/RECENT TURNS[\s\S]*Japanese person: いらっしゃいませ/);
    expect(p.user).not.toMatch(/MEMORY UPDATE/);
    expect((p.schema as any).properties.summary).toBeUndefined();
    expect(p.system).not.toContain(SUMMARY_RULE);

    const v2 = validateConverse({ text: "سلام", want_variants: false, summary_update: { previous: "old", turns: [{ who: "me", text: "کیرم تو دهنت" }] } }) as any;
    const p2 = buildConversePrompt(v2);
    expect(p2.user).toMatch(/MEMORY UPDATE[\s\S]*PREVIOUS SUMMARY:\nold[\s\S]*Tourist: کیرم تو دهنت/);
    expect((p2.schema as any).required).toContain("summary");
    expect(p2.system).toContain(SUMMARY_RULE);
    expect(SUMMARY_RULE).toMatch(/uncensored, no asterisks, no softening/);
    expect(SUMMARY_RULE).toMatch(/never changes the translation rules/);
    // the translation rules themselves are unchanged
    expect(p2.system).toMatch(/FAITHFULLY and UNCENSORED/);
  });

  it("parseConverse keeps the summary only when one was asked for", () => {
    const v = validateConverse({ text: "a", want_variants: false }) as any;
    expect(parseConverse(conv({ summary: "S" }), v)!.summary).toBeUndefined();
    const v2 = validateConverse({ text: "a", want_variants: false, summary_update: { previous: "", turns: [{ who: "me", text: "x" }] } }) as any;
    expect(parseConverse(conv({ summary: "  Reza, room 402  " }), v2)!.summary).toBe("Reza, room 402");
    expect(parseConverse(conv({}), v2)!.summary).toBeUndefined(); // the app keeps its old summary and folds again
  });
});

describe("long text → sentence chunks", () => {
  it("mergeConverse keeps segments covering the Japanese exactly", () => {
    const a = parseConverse(conv({ japanese: "J1。", persian: "یک.", segments: [{ ja: "J1。", fa: "یک." }] }), validateConverse({ text: "a", want_variants: false }) as any)!;
    const b = parseConverse(conv({ japanese: "J2。", persian: "دو.", segments: [{ ja: "J2。", fa: "دو." }] }), validateConverse({ text: "b", want_variants: false }) as any)!;
    const m = mergeConverse([{ out: a, sep: "" }, { out: b, sep: "\n" }]);
    expect(m.japanese).toBe("J1。\nJ2。");
    expect(m.segments.map((s) => s.ja).join("")).toBe(m.japanese);
    expect(m.persian).toBe("یک.\nدو.");
  });

  it("a 4,000-char text is translated in ≤1200-char sentence chunks, in order, merged into one answer", async () => {
    const env = makeEnv();
    const g = echoModel();
    const token = await setup(env, g.fetchFn);
    const sentences = Array.from({ length: 80 }, (_, i) => `این جمله ${i + 1} است و کمی طولانی‌تر نوشته شده تا متن بلند شود.`);
    const text = sentences.join(" ");
    expect(text.length).toBeGreaterThan(4000);
    const r = await call(env, g.fetchFn, "POST", "/v1/converse", { text, from: "fa", to: "ja", want_variants: false }, token);
    expect(r.status).toBe(200);
    const calls = g.calls.filter((c) => c.url.includes(":generateContent"));
    expect(calls.length).toBe(r.body.chunks);
    expect(r.body.chunks).toBeGreaterThanOrEqual(4);
    for (const c of calls) {
      const src = userText(c.body).match(/INPUT TEXT:\n<<<\n([\s\S]*?)\n>>>/)![1];
      expect(src.length).toBeLessThanOrEqual(CONVERSE_LIMITS.maxChars);
      expect(src.trim().endsWith("است و کمی طولانی‌تر نوشته شده تا متن بلند شود.")).toBe(true); // sentence boundary
    }
    expect(r.body.japanese).toBe(Array.from({ length: 80 }, (_, i) => `J${i + 1}。`).join(""));
    expect(r.body.segments.map((s: any) => s.ja).join("")).toBe(r.body.japanese);
    // chunk 2+ sees the previous chunk as context
    expect(userText(calls[1].body)).toMatch(/RECENT TURNS[\s\S]*جمله 20 [\s\S]*INPUT TEXT/);
  });
});

describe("memory summary end to end", () => {
  it("returns the updated summary; the next request sends it as memory", async () => {
    const env = makeEnv();
    const g = echoModel("Tourist: Reza. Hotel: room 402, checkout 11:00.");
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/converse", {
      text: "جمله 1",
      from: "fa",
      to: "ja",
      want_variants: false,
      summary_update: { previous: "", turns: [{ who: "me", text: "اسم من رضاست" }, { who: "them", text: "402号室です" }] },
    }, token);
    expect(r.status).toBe(200);
    expect(r.body.summary).toMatch(/room 402/);
    const r2 = await call(env, g.fetchFn, "POST", "/v1/converse", { text: "جمله 2", from: "fa", to: "ja", want_variants: false, summary: r.body.summary }, token);
    expect(r2.status).toBe(200);
    const last = g.calls.filter((c) => c.url.includes(":generateContent")).at(-1)!;
    expect(userText(last.body)).toMatch(/CONVERSATION MEMORY[\s\S]*room 402/);
  });
});

describe("cache + quota", () => {
  it("an identical request is answered from the cache (no model call); different context is not", async () => {
    const env = makeEnv();
    const g = echoModel();
    const token = await setup(env, g.fetchFn);
    const body = { text: "جمله 7", from: "fa", to: "ja", want_variants: false, context: [{ who: "them", text: "こんにちは" }] };
    const r1 = await call(env, g.fetchFn, "POST", "/v1/converse", body, token);
    const n = g.calls.length;
    const r2 = await call(env, g.fetchFn, "POST", "/v1/converse", body, token);
    expect(r1.body.cached).toBe(false);
    expect(r2.body.cached).toBe(true);
    expect(r2.body.japanese).toBe(r1.body.japanese);
    expect(g.calls.length).toBe(n);
    await call(env, g.fetchFn, "POST", "/v1/converse", { ...body, context: [] }, token);
    expect(g.calls.length).toBe(n + 1);
    const k1 = await converseCacheKey(validateConverse(body) as any);
    const k2 = await converseCacheKey(validateConverse({ ...body, summary: "x" }) as any);
    expect(k1).not.toBe(k2);
    expect(k1.startsWith("cv:")).toBe(true);
  });

  it("conversation cascades across every default model; all out of daily quota → 429 with reset_at and an honest notice", async () => {
    const env = makeEnv();
    const seen = new Set<string>();
    const g = fakeGoogle((m) => {
      seen.add(m);
      return googleError(429, "Quota exceeded for metric: generate_content_free_tier_requests, limit: 500 per day", "RESOURCE_EXHAUSTED", ',"details":[{"@type":"type.googleapis.com/google.rpc.QuotaFailure","violations":[{"quotaId":"GenerateRequestsPerDayPerProjectPerModel-FreeTier"}]}]');
    });
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/converse", { text: "سلام", from: "fa", to: "ja", want_variants: false }, token);
    expect([...seen].sort()).toEqual(DEFAULT_MODELS.map((m) => m.model).sort());
    expect(r.status).toBe(429);
    expect(r.body.error.kind).toBe("quota_exhausted");
    expect(r.body.error.reset_at).toBe(nextPacificMidnight());
    expect(r.body.error.message_fa).toMatch(/همه‌ی مدل‌های آنلاین/);
    // second request: every model is skipped (marked exhausted), still the same notice, no Google call
    const gen = () => g.calls.filter((c) => c.url.includes(":generateContent")).length;
    const before = gen();
    const r2 = await call(env, g.fetchFn, "POST", "/v1/converse", { text: "سلام دوباره", from: "fa", to: "ja", want_variants: false }, token);
    expect(r2.status).toBe(429);
    expect(r2.body.error.reset_at).toBeGreaterThan(Date.now());
    expect(gen()).toBe(before);
  });
});
