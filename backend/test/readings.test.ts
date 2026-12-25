import { beforeEach, describe, expect, it } from "vitest";
import { handleRequest } from "../src/index";
import { checkAnswers, validateReadingsBody, validateTranslateQueries } from "../src/readings";
import { ctx, fakeGoogle, geminiBody, jsonResponse, makeEnv, noSleep, resetAll, sourceOf, userText } from "./helpers";

beforeEach(resetAll);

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

const seibutsu = {
  sentence: "冷蔵庫の生物は早く食べてね。",
  queries: [
    {
      id: "q1",
      surface: "生物",
      candidates: [
        { reading: "せいぶつ", romaji: "seibutsu", glosses: ["living thing", "organism", "biology"] },
        { reading: "なまもの", romaji: "namamono", glosses: ["raw food", "perishables"] },
      ],
    },
  ],
};
const hiraku = {
  sentence: "扉が開いた。",
  queries: [{ id: "q2", surface: "開いた", candidates: [{ reading: "あいた" }, { reading: "ひらいた" }] }],
};

describe("/v1/readings", () => {
  it("returns the chosen candidate, Persian glosses only for candidates that sent glosses", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() =>
      jsonResponse(
        geminiBody({
          readings: [
            { id: "q1", reading: "なまもの", confidence: "high", reason_fa: "یخچال و «早く食べて» یعنی غذای خام", gloss_fa: [{ reading: "なまもの", fa: "غذای خام" }, { reading: "せいぶつ", fa: "موجود زنده" }] },
            { id: "q2", reading: "アイタ", confidence: "medium", reason_fa: "در و باز شدن", gloss_fa: [{ reading: "あいた", fa: "ساختگی" }] },
          ],
        }),
      ),
    );
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "/v1/readings", { items: [seibutsu, hiraku], want_gloss_fa: true }, token);
    expect(r.status).toBe(200);
    expect(r.body.results).toEqual([
      { id: "q1", reading: "なまもの", confidence: "high", reason_fa: expect.any(String), gloss_fa: { なまもの: "غذای خام", せいぶつ: "موجود زنده" } },
      // katakana answer normalized; no glosses were sent for q2, so no gloss_fa may come back
      { id: "q2", reading: "あいた", confidence: "medium", reason_fa: expect.any(String), gloss_fa: {} },
    ]);
    expect(r.body.ai).toBe(true);
    const prompt = userText(g.calls.at(-1)!.body);
    expect(prompt).toContain("id=q1");
    expect(prompt).toContain("raw food");
  });

  it("rejects a reading that is not one of the candidates (never passed on)", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ readings: [{ id: "q2", reading: "かいた", confidence: "high", reason_fa: "x" }] })));
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "/v1/readings", { items: [hiraku] }, token);
    expect(r.status).toBe(200);
    expect(r.body.results[0]).toMatchObject({ id: "q2", reading: null, confidence: "low" });
    expect(r.body.rejected).toEqual(["q2"]);
  });

  it("validates the request", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ readings: [] })));
    const token = await setup(env, g.fetchFn);
    const many = { items: Array.from({ length: 21 }, (_, i) => ({ ...hiraku, queries: [{ ...hiraku.queries[0], id: `x${i}` }] })) };
    expect((await call(env, g.fetchFn, "/v1/readings", many, token)).status).toBe(400);
    const one = { items: [{ sentence: "扉が開いた。", queries: [{ id: "a", surface: "開いた", candidates: [{ reading: "あいた" }] }] }] };
    expect((await call(env, g.fetchFn, "/v1/readings", one, token)).status).toBe(400);
    const notIn = { items: [{ sentence: "扉が開いた。", queries: [{ id: "a", surface: "生物", candidates: [{ reading: "あ" }, { reading: "い" }] }] }] };
    expect((await call(env, g.fetchFn, "/v1/readings", notIn, token)).status).toBe(400);
    const latin = { items: [{ sentence: "扉が開いた。", queries: [{ id: "a", surface: "開いた", candidates: [{ reading: "aita" }, { reading: "ひらいた" }] }] }] };
    expect((await call(env, g.fetchFn, "/v1/readings", latin, token)).status).toBe(400);
    // 20 sentences is fine
    const twenty = { items: Array.from({ length: 20 }, (_, i) => ({ ...hiraku, queries: [{ ...hiraku.queries[0], id: `y${i}` }] })) };
    expect((await call(env, g.fetchFn, "/v1/readings", twenty, token)).status).toBe(200);
    expect(g.calls.filter((c) => c.url.includes(":generateContent")).length).toBe(1);
  });
});

describe("reading_queries inside /v1/translate", () => {
  it("answers in the same model call and returns readings", async () => {
    const env = makeEnv();
    const g = fakeGoogle((_m, body) => {
      const src = sourceOf(body);
      return jsonResponse(
        geminiBody({
          translation: src ? "در باز شد." : "",
          notes: [],
          uncertainty: [],
          glossary: [],
          readings: [{ id: "q2", reading: "あいた", confidence: "high", reason_fa: "扉 فاعل است" }],
        }),
      );
    });
    const token = await setup(env, g.fetchFn);
    const before = g.calls.length;
    const r = await call(env, g.fetchFn, "/v1/translate", { text: "扉が開いた。", direction: "ja-fa", reading_queries: [{ ...hiraku.queries[0], sentence: "扉が開いた。" }] }, token);
    expect(r.status).toBe(200);
    expect(g.calls.length - before).toBe(1); // no extra call
    expect(r.body.readings).toEqual([{ id: "q2", reading: "あいた", confidence: "high", reason_fa: expect.any(String), gloss_fa: {} }]);
    const req = g.calls.at(-1)!.body;
    expect(userText(req)).toContain("READING QUERIES");
    expect(JSON.stringify(req.generationConfig?.responseSchema ?? {})).toContain("readings");
    // cached repeat keeps the answer for the same query
    const again = await call(env, g.fetchFn, "/v1/translate", { text: "扉が開いた。", direction: "ja-fa", reading_queries: [{ ...hiraku.queries[0], sentence: "扉が開いた。" }] }, token);
    expect(again.body.cached).toBe(true);
    expect(again.body.readings[0].reading).toBe("あいた");
  });

  it("works without reading_queries (readings is an empty list) and rejects queries outside the text", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ translation: "سلام", notes: [], uncertainty: [], glossary: [] })));
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "/v1/translate", { text: "こんにちは", direction: "ja-fa" }, token);
    expect(r.status).toBe(200);
    expect(r.body.readings).toEqual([]);
    const bad = await call(env, g.fetchFn, "/v1/translate", { text: "こんにちは", direction: "ja-fa", reading_queries: [{ ...hiraku.queries[0], sentence: "扉が開いた。" }] }, token);
    expect(bad.status).toBe(400);
  });
});

describe("unit", () => {
  it("validateReadingsBody normalizes katakana candidates and keeps glosses bounded", () => {
    const v = validateReadingsBody({ items: [{ sentence: "生物", queries: [{ id: "a", surface: "生物", candidates: [{ reading: "セイブツ", glosses: Array(20).fill("x") }, { reading: "なまもの" }] }] }] });
    expect("queries" in v && v.queries[0].candidates[0]).toEqual({ reading: "せいぶつ", romaji: undefined, glosses: Array(8).fill("x") });
  });
  it("checkAnswers: missing answers come back as null", () => {
    const v = validateTranslateQueries([{ id: "a", sentence: "生物", surface: "生物", candidates: [{ reading: "せいぶつ" }, { reading: "なまもの" }] }], "生物");
    if ("error" in v) throw new Error(v.error);
    expect(checkAnswers([], v.queries, false).answers[0]).toMatchObject({ id: "a", reading: null });
  });
});

describe("meaning precision rule (p6)", () => {
  it("translate and reading prompts carry the keep-the-dictionary-meaning rule", async () => {
    const { buildTranslatePrompt, MEANING_PRECISION } = await import("../src/prompts");
    const { buildReadingsPrompt, withReadingQueries } = await import("../src/readings");
    const { PROMPT_VERSION } = await import("../src/config");
    expect(Number(PROMPT_VERSION.slice(1))).toBeGreaterThanOrEqual(6);
    expect(MEANING_PRECISION).toContain("perishable");
    const t = buildTranslatePrompt({ source: "冷蔵庫の生物を食べた", direction: "ja-fa", mode: "standard", wantLiteral: false });
    expect(t.system).toContain("MEANING PRECISION");
    const v = validateReadingsBody({ items: [seibutsu], want_gloss_fa: true });
    if ("error" in v) throw new Error(v.error);
    const r = buildReadingsPrompt(v.queries, true);
    expect(r.system).toContain("MEANING PRECISION");
    expect(r.system).toContain("FAITHFUL TRANSLATION of exactly those English glosses");
    const w = withReadingQueries(t, v.queries, true);
    expect(w.user).toContain("MEANING PRECISION");
    expect(w.user).toContain("FAITHFUL TRANSLATION");
  });
});
