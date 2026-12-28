// /v1/explain_idiom — AI explanation of a proverb / کنایه (mocked Gemini only; never a real call).
import { beforeEach, describe, expect, it } from "vitest";
import { handleRequest } from "../src/index";
import { FEATURES, VERSION } from "../src/config";
import { buildIdiomPrompt, IDIOM_LABEL, IDIOM_TTL_SEC, idiomCacheKey, parseIdiom, validateIdiom, type IdiomInput } from "../src/explain_idiom";
import { MemoryKV } from "../src/env";
import { ctx, fakeGoogle, geminiBody, jsonResponse, makeEnv, noSleep, resetAll, userText } from "./helpers";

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

const FA_PROVERB = "آب که از سر گذشت چه یک نی چه صد نی";
const goodJa = {
  meaning: "もう最悪の状態になったら、さらに少し悪くなっても同じだ、という意味です。",
  usage: "困ったことが大きくなりすぎて、あきらめた気持ちのときに言います。",
  when: "失敗がかさなって、もうどうでもいいと思ったとき。",
  example: "حالا که اخراج شدم، آب که از سر گذشت چه یک نی چه صد نی.",
  example_translation: "もうクビになったんだから、毒を食らわば皿まで、だ。",
  equivalent_confident: true,
  equivalent: "毒を食らわば皿まで",
  equivalent_reading: "どくをくらわばさらまで",
};

describe("validateIdiom", () => {
  it("requires text in the declared language and fills the defaults", () => {
    expect(validateIdiom({ idiom: "" })).toHaveProperty("error");
    expect(validateIdiom({ idiom: "abc" })).toHaveProperty("error");
    expect(validateIdiom({ idiom: "猫に小判", lang: "fa" })).toHaveProperty("error");
    expect(validateIdiom({ idiom: "x".repeat(300) + "آب" })).toHaveProperty("error");
    const v = validateIdiom({ idiom: "  猫に小判 ", section: "kinaye" }) as IdiomInput;
    expect(v).toMatchObject({ idiom: "猫に小判", lang: "ja", target: "fa", section: "kinaye" });
    const f = validateIdiom({ idiom: FA_PROVERB }) as IdiomInput;
    expect(f).toMatchObject({ lang: "fa", target: "ja", section: "proverb" });
  });
});

describe("prompt", () => {
  it("is uncensored, asks for an equivalent only when confident, and carves out ethnic/religious slurs only", () => {
    const p = buildIdiomPrompt(validateIdiom({ idiom: FA_PROVERB, target: "ja", source_meaning: "کار از کار گذشت" }) as IdiomInput);
    expect(p.system).toContain("UNCENSORED OUTPUT");
    expect(p.system).toContain("equivalent_confident");
    expect(p.system).toMatch(/ethnic or religious slur/);
    expect(p.system).toContain("hiragana");
    expect(p.user).toContain(FA_PROVERB);
    expect(p.user).toContain("کار از کار گذشت");
    expect(p.schema).toBeTruthy();
  });
});

describe("parseIdiom guards", () => {
  const i = validateIdiom({ idiom: FA_PROVERB, target: "ja" }) as IdiomInput;
  it("keeps a confident equivalent with a kana reading", () => {
    const a = parseIdiom(i, JSON.stringify(goodJa))!;
    expect(a.equivalent).toEqual({ text: "毒を食らわば皿まで", reading: "どくをくらわばさらまで" });
    expect(a.equivalent_none).toBe(false);
    expect(a.example?.text).toContain("آب");
  });
  it("drops an equivalent the model is not confident about (says none)", () => {
    const a = parseIdiom(i, JSON.stringify({ ...goodJa, equivalent_confident: false }))!;
    expect(a.equivalent).toBeNull();
    expect(a.equivalent_none).toBe(true);
  });
  it("drops an equivalent in the wrong script and rejects a meaning in the wrong language", () => {
    expect(parseIdiom(i, JSON.stringify({ ...goodJa, equivalent: "when it rains it pours" }))!.equivalent).toBeNull();
    expect(parseIdiom(i, JSON.stringify({ ...goodJa, meaning: "It means it is already too late." }))).toBeUndefined();
  });
  it("returns a slur refusal with no text", () => {
    const a = parseIdiom(i, JSON.stringify({ slur: true }))!;
    expect(a.refused).toBe("slur");
    expect(a.meaning).toBe("");
  });
  it("Persian explanations are normalised (Arabic yeh/kaf)", () => {
    const j = validateIdiom({ idiom: "猫に小判", target: "fa" }) as IdiomInput;
    const a = parseIdiom(j, JSON.stringify({ meaning: "چيز با ارزش را به كسي دادن كه قدرش را نمي‌داند", usage: "x", when: "y", example: "猫に小判だね。", example_translation: "مثل گوهر پیش خوک است.", equivalent_confident: true, equivalent: "در پیش خوک گوهر ریختن" }))!;
    expect(a.meaning).not.toMatch(/[يك]/);
    expect(a.equivalent?.text).toBe("در پیش خوک گوهر ریختن");
    expect(a.equivalent?.reading).toBeUndefined();
  });
});

describe("POST /v1/explain_idiom", () => {
  it("is listed in /v1/ping with the new version and every older feature", async () => {
    const { fetchFn } = fakeGoogle(() => jsonResponse(geminiBody(goodJa)));
    const r = await call(makeEnv(), fetchFn, "GET", "/v1/ping");
    expect(r.body.version).toBe(VERSION);
    for (const f of ["dictionary_batch", "converse_memory", "packs-meta", "learn", "explain_lang", "explain_idiom"]) expect(r.body.features).toContain(f);
    expect(FEATURES).toContain("explain_idiom");
  });

  it("needs the token", async () => {
    const env = makeEnv();
    const { fetchFn } = fakeGoogle(() => jsonResponse(geminiBody(goodJa)));
    await setup(env, fetchFn);
    const r = await call(env, fetchFn, "POST", "/v1/explain_idiom", { idiom: FA_PROVERB });
    expect(r.status).toBe(401);
  });

  it("explains, labels it as AI, caches it 90 days under idiom:* and answers the second call from KV", async () => {
    const kv = new MemoryKV();
    const env = makeEnv(kv);
    const { fetchFn, calls } = fakeGoogle(() => jsonResponse(geminiBody(goodJa)));
    const tok = await setup(env, fetchFn);
    const before = calls.length;
    const r1 = await call(env, fetchFn, "POST", "/v1/explain_idiom", { idiom: FA_PROVERB, lang: "fa", target: "ja", section: "proverb" }, tok);
    expect(r1.status).toBe(200);
    expect(r1.body.ai).toBe(true);
    expect(r1.body.label).toBe(IDIOM_LABEL.ja);
    expect(r1.body.label_fa).toBe("توضیح هوش مصنوعی — ممکن است اشتباه باشد");
    expect(r1.body.label_ja).toBe("AIによる説明（まちがいの可能性あり）");
    expect(r1.body.equivalent.text).toBe("毒を食らわば皿まで");
    expect(r1.body.cached).toBe(false);
    const gen = calls.slice(before).filter((c) => c.url.includes(":generateContent"));
    expect(gen.length).toBe(1);
    expect(userText(gen[0].body) + JSON.stringify(gen[0].body)).toContain(FA_PROVERB);
    const key = await idiomCacheKey(validateIdiom({ idiom: FA_PROVERB, lang: "fa", target: "ja", section: "proverb" }) as IdiomInput);
    expect(key.startsWith("idiom:")).toBe(true);
    expect(await kv.get(key)).toBeTruthy();
    const exp = kv.store.get(key)!.exp!;
    expect(Math.abs(exp - Date.now() - IDIOM_TTL_SEC * 1000)).toBeLessThan(60_000);
    const n = calls.length;
    const r2 = await call(env, fetchFn, "POST", "/v1/explain_idiom", { idiom: FA_PROVERB, lang: "fa", target: "ja", section: "proverb" }, tok);
    expect(r2.status).toBe(200);
    expect(r2.body.cached).toBe(true);
    expect(calls.length).toBe(n);
    // never touches cfg:* beyond what setup wrote
    const keys = [...kv.store.keys()];
    expect(keys.filter((k) => k.startsWith("idiom:")).length).toBe(1);
  });

  it("Japanese idiom → Persian explanation, equivalent none when not confident", async () => {
    const env = makeEnv();
    const ans = { meaning: "یعنی چیز باارزش را به کسی بدهی که قدرش را نمی‌داند.", usage: "وقتی هدیه‌ی خوب به آدم بی‌خبر می‌رسد.", when: "وقتی کسی ارزش چیزی را نمی‌فهمد.", example: "あの人に高いワインをあげても猫に小判だよ。", example_translation: "به او شراب گران بدهی، هیچ قدرش را نمی‌داند.", equivalent_confident: false, equivalent: "" };
    const { fetchFn } = fakeGoogle(() => jsonResponse(geminiBody(ans)));
    const tok = await setup(env, fetchFn);
    const r = await call(env, fetchFn, "POST", "/v1/explain_idiom", { idiom: "猫に小判", lang: "ja", target: "fa", section: "kinaye", reading: "ねこにこばん" }, tok);
    expect(r.status).toBe(200);
    expect(r.body.label).toBe(IDIOM_LABEL.fa);
    expect(r.body.equivalent).toBeNull();
    expect(r.body.equivalent_none).toBe(true);
    expect(r.body.example.text).toContain("猫に小判");
  });

  it("bad input is a 400 with a Persian message", async () => {
    const env = makeEnv();
    const { fetchFn } = fakeGoogle(() => jsonResponse(geminiBody(goodJa)));
    const tok = await setup(env, fetchFn);
    const r = await call(env, fetchFn, "POST", "/v1/explain_idiom", { idiom: "hello" }, tok);
    expect(r.status).toBe(400);
    expect(r.body.error.message_fa).toBeTruthy();
  });

  it("quota errors come back as an error body (the app shows its offline message)", async () => {
    const env = makeEnv();
    let n = 0;
    const { fetchFn } = fakeGoogle(() => {
      n++;
      return new Response('{"error":{"code":429,"message":"Resource has been exhausted (e.g. check quota).","status":"RESOURCE_EXHAUSTED"}}', { status: 429 });
    });
    const tok = await setup(env, fetchFn);
    const r = await call(env, fetchFn, "POST", "/v1/explain_idiom", { idiom: FA_PROVERB }, tok);
    expect(r.status).toBeGreaterThanOrEqual(400);
    expect(r.body.error).toBeTruthy();
    expect(n).toBeGreaterThan(0);
  });
});
