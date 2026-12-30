// /v1/assistant — the in-scope AI helper (mocked Gemini only; never a real call).
import { beforeEach, describe, expect, it } from "vitest";
import { handleRequest } from "../src/index";
import { FEATURES, VERSION } from "../src/config";
import {
  ASSISTANT_CACHE_PREFIX,
  ASSISTANT_LABEL,
  ASSISTANT_LIMITS,
  assistantCacheKey,
  buildAssistantPrompt,
  cleanRuby,
  OFF_TOPIC_REPLY,
  parseAssistant,
  QUOTA_MESSAGE,
  SLUR_REPLY,
  validateAssistant,
  type AssistantInput,
} from "../src/assistant";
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

const faAnswer = {
  off_topic: false,
  reply: "«は» موضوع جمله را نشان می‌دهد و «が» فاعل تازه را.\n私《わたし》は学生《がくせい》です。\nمن دانشجو هستم.",
  words: [
    { text: "私", reading: "わたし" },
    { text: "学生", reading: "がくせい" },
    { text: "ok", reading: "x" },
  ],
};
const jaAnswer = {
  off_topic: false,
  reply: "エザーフェは名詞《めいし》と名詞《めいし》をつなぐ「ـِ」の音です。\nکتابِ من\n「わたしの本」という意味《いみ》です。",
  words: [],
};

describe("validateAssistant", () => {
  it("needs a message, defaults to the fa side, clips history and context", () => {
    expect(validateAssistant({ message: "" })).toHaveProperty("error");
    expect(validateAssistant({ message: "x".repeat(ASSISTANT_LIMITS.maxMessageChars + 1) })).toHaveProperty("error");
    expect(validateAssistant({ message: "سلام", side: "en" })).toHaveProperty("error");
    const hist = Array.from({ length: 30 }, (_, i) => ({ role: i % 2 ? "ai" : "user", text: `t${i}` }));
    const v = validateAssistant({ message: " سلام ", history: hist, context: { kind: "law", title: "الکل", text: "y".repeat(5000) } }) as AssistantInput;
    expect(v.side).toBe("fa");
    expect(v.message).toBe("سلام");
    expect(v.history.length).toBe(ASSISTANT_LIMITS.maxTurns);
    expect(v.history.at(-1)!.text).toBe("t29");
    expect(v.context!.kind).toBe("law");
    expect(v.context!.text.length).toBe(ASSISTANT_LIMITS.maxContextChars);
    const w = validateAssistant({ message: "hi", context: { kind: "weird", title: "x" } }) as AssistantInput;
    expect(w.context!.kind).toBe("other");
  });
});

describe("prompt", () => {
  it("restricts the scope, keeps uncensored words, carves out slurs and drug how-to, never TTS", () => {
    const p = buildAssistantPrompt(validateAssistant({ message: "فرق は و が چیه؟", side: "fa" }) as AssistantInput);
    expect(p.system).toContain("SCOPE");
    expect(p.system).toContain("OFF TOPIC");
    expect(p.system).toContain("UNCENSORED OUTPUT");
    expect(p.system).toMatch(/ethnic or religious slur/);
    expect(p.system).toMatch(/drugs or tobacco/);
    expect(p.system).toContain("漢字《かな》");
    expect(p.system).toContain("Persian");
    expect(p.user).toContain("USER: فرق は و が چیه؟");
    expect((p.schema as any).properties.summary).toBeUndefined();
    const j = buildAssistantPrompt(validateAssistant({ message: "エザーフェって何？", side: "ja", summary: "learning ezafe", summary_update: { previous: "", turns: [{ role: "user", text: "a" }] }, context: { kind: "proverb", title: "آب که از سر گذشت", text: "" } }) as AssistantInput);
    expect(j.system).toContain("easy Japanese");
    expect(j.system).toContain('"summary"');
    expect((j.schema as any).required).toContain("summary");
    expect(j.user).toContain("MEMORY");
    expect(j.user).toContain("proverb entry");
    expect(j.user).toContain("آب که از سر گذشت");
  });
});

describe("wide scope (a2)", () => {
  const sys = buildAssistantPrompt(validateAssistant({ message: "x", side: "fa" }) as AssistantInput).system;
  it("covers the app's whole field, even without app content", () => {
    for (const k of ["even when the app itself has no content", "dialects", "history of words", "translation of ANY text", "poetry", "Hafez", "haiku", "anime", "song lyrics", "travel, living, studying and working in Japan or Iran", "history and society", "JLPT", "How to use this app"]) expect(sys).toContain(k);
  });
  it("refuses only clearly unrelated things", () => {
    expect(sys).toMatch(/OFF TOPIC only when the question clearly has nothing to do with Japan, Iran, or the Japanese\/Persian languages/);
    for (const k of ["general coding", "maths", "weather", "other countries' topics with no Japan/Iran/language link"]) expect(sys).toContain(k);
    expect(sys).toContain("When in doubt");
    expect(sys).not.toContain("answer ONLY about");
  });
  it("the refusal names the wider field in both languages", () => {
    expect(OFF_TOPIC_REPLY.fa).toContain("ادبیات");
    expect(OFF_TOPIC_REPLY.fa).toContain("JLPT");
    expect(OFF_TOPIC_REPLY.ja).toContain("JLPT");
    expect(OFF_TOPIC_REPLY.ja).toContain("留学《りゅうがく》");
  });
  it("new cache namespace a4 (old answers without the cooking scope are not reused)", async () => {
    const k = await assistantCacheKey(validateAssistant({ message: "x" }) as AssistantInput);
    expect(k.startsWith("asst:a5:")).toBe(true);
  });
  it("covers cooking: any Japanese/Iranian recipe, substitutes, alcohol/pork alternatives, allergens", () => {
    for (const k of ["Cooking of Japan and Iran", "also ones the app does not list", "metric amounts", "times and temperatures", "substitutes for ingredients hard to find in Iran", "non-alcohol / halal alternative", "allergens", "«آشپزی ژاپنی»", "「イラン料理」"]) expect(sys).toContain(k);
  });
  it("keeps a recipe context from the cooking screen", () => {
    const v = validateAssistant({ message: "بدون میرین چی بریزم؟", context: { kind: "recipe", title: "تریاکی (照り焼き)", text: "سس شیرین سویا" } }) as AssistantInput;
    expect(v.context!.kind).toBe("recipe");
    expect(buildAssistantPrompt(v).user).toContain("cooking recipe");
  });
});

describe("parseAssistant", () => {
  const fa = validateAssistant({ message: "فرق は و が", side: "fa" }) as AssistantInput;
  const ja = validateAssistant({ message: "エザーフェ", side: "ja" }) as AssistantInput;
  it("keeps the reply, the kana readings, drops non-Japanese words", () => {
    const a = parseAssistant(fa, JSON.stringify(faAnswer))!;
    expect(a.off_topic).toBe(false);
    expect(a.reply).toContain("私《わたし》");
    expect(a.words).toEqual([
      { text: "私", reading: "わたし" },
      { text: "学生", reading: "がくせい" },
    ]);
  });
  it("off-topic → the fixed polite refusal in the side's language", () => {
    expect(parseAssistant(fa, JSON.stringify({ off_topic: true, reply: "" }))!.reply).toBe(OFF_TOPIC_REPLY.fa);
    const r = parseAssistant(ja, JSON.stringify({ off_topic: true, reply: "" }))!;
    expect(r.off_topic).toBe(true);
    expect(r.reply).toBe(OFF_TOPIC_REPLY.ja);
  });
  it("slur → fixed refusal, no explanation", () => {
    const r = parseAssistant(fa, JSON.stringify({ slur: true, reply: "" }))!;
    expect(r.refused).toBe("slur");
    expect(r.reply).toBe(SLUR_REPLY.fa);
  });
  it("rejects a reply in the wrong language (router tries again)", () => {
    expect(parseAssistant(fa, JSON.stringify({ off_topic: false, reply: "It marks the topic." }))).toBeUndefined();
    expect(parseAssistant(ja, JSON.stringify({ off_topic: false, reply: "این اضافه است" }))).toBeUndefined();
    expect(parseAssistant(ja, "not json")).toBeUndefined();
  });
  it("normalises Persian and drops malformed furigana", () => {
    const r = parseAssistant(fa, JSON.stringify({ off_topic: false, reply: "اين يك مثال است: ねこ《neko》 猫《ねこ》" }))!;
    expect(r.reply).not.toMatch(/[يك]/);
    expect(r.reply).toContain("猫《ねこ》");
    expect(r.reply).not.toContain("《neko》");
  });
  it("returns the summary only when a memory update was asked for", () => {
    const withSu = validateAssistant({ message: "ادامه", side: "fa", summary_update: { previous: "p", turns: [{ role: "user", text: "q" }] } }) as AssistantInput;
    expect(parseAssistant(withSu, JSON.stringify({ ...faAnswer, summary: "user learns は/が" }))!.summary).toBe("user learns は/が");
    expect(parseAssistant(fa, JSON.stringify({ ...faAnswer, summary: "x" }))!.summary).toBeUndefined();
  });
  it("cleanRuby keeps kanji+kana, drops the rest", () => {
    expect(cleanRuby("学校《がっこう》とかな《かな》とA《えー》と漢字《kanji》")).toBe("学校《がっこう》とかなとAと漢字");
  });
});

describe("POST /v1/assistant", () => {
  it("is in /v1/ping with version 1.7.4 and every older feature", async () => {
    const { fetchFn } = fakeGoogle(() => jsonResponse(geminiBody(faAnswer)));
    const r = await call(makeEnv(), fetchFn, "GET", "/v1/ping");
    expect(VERSION).toBe("1.7.7");
    expect(r.body.version).toBe("1.7.7");
    for (const f of ["converse_memory", "learn", "explain_lang", "explain_idiom", "assistant", "assistant_wide", "pron_feedback", "assistant_age", "assistant_cooking", "assistant_quiz", "assistant_actions"]) expect(r.body.features).toContain(f);
    expect(FEATURES).toContain("assistant");
  });

  it("needs the token", async () => {
    const env = makeEnv();
    const { fetchFn } = fakeGoogle(() => jsonResponse(geminiBody(faAnswer)));
    await setup(env, fetchFn);
    expect((await call(env, fetchFn, "POST", "/v1/assistant", { message: "سلام" })).status).toBe(401);
  });

  it("answers, labels it AI, readings marked ai, caches under asst:* only, second call from KV", async () => {
    const kv = new MemoryKV();
    const env = makeEnv(kv);
    const { fetchFn, calls } = fakeGoogle(() => jsonResponse(geminiBody(faAnswer)));
    const tok = await setup(env, fetchFn);
    const before = calls.length;
    const keysBefore = new Set(await kvKeys(kv));
    const body = { message: "فرق は و が چیه؟", side: "fa", history: [{ role: "user", text: "سلام" }, { role: "ai", text: "سلام! چه کمکی؟" }] };
    const r1 = await call(env, fetchFn, "POST", "/v1/assistant", body, tok);
    expect(r1.status).toBe(200);
    expect(r1.body.ai).toBe(true);
    expect(r1.body.label).toBe(ASSISTANT_LABEL.fa);
    expect(r1.body.label_ja).toBe("AIの回答（まちがいの可能性あり）");
    expect(r1.body.readings_source).toBe("ai");
    expect(r1.body.cached).toBe(false);
    expect(r1.body.reply).toContain("学生《がくせい》");
    expect(calls.length - before).toBe(1);
    // the model call is a text model, never a TTS model
    for (const c of calls.slice(before)) expect(c.url).not.toMatch(/tts/i);
    const newKeys = (await kvKeys(kv)).filter((k) => !keysBefore.has(k) && !k.startsWith("stats") && !k.startsWith("usage") && !k.startsWith("router"));
    expect(newKeys.length).toBeGreaterThan(0);
    for (const k of newKeys) {
      expect(k.startsWith("cfg:")).toBe(false);
    }
    expect(newKeys.some((k) => k.startsWith(ASSISTANT_CACHE_PREFIX))).toBe(true);
    expect(newKeys.find((k) => k.startsWith(ASSISTANT_CACHE_PREFIX))).toBe(await assistantCacheKey(validateAssistant(body) as AssistantInput));
    const r2 = await call(env, fetchFn, "POST", "/v1/assistant", body, tok);
    expect(r2.body.cached).toBe(true);
    expect(r2.body.reply).toBe(r1.body.reply);
    expect(calls.length - before).toBe(1);
  });

  it("Japanese side: Japanese reply; off-topic gets the Japanese refusal", async () => {
    const env = makeEnv();
    let n = 0;
    const { fetchFn } = fakeGoogle(() => jsonResponse(geminiBody(n++ === 0 ? jaAnswer : { off_topic: true, reply: "" })));
    const tok = await setup(env, fetchFn);
    const r1 = await call(env, fetchFn, "POST", "/v1/assistant", { message: "エザーフェって何？", side: "ja" }, tok);
    expect(r1.status).toBe(200);
    expect(r1.body.label).toBe(ASSISTANT_LABEL.ja);
    expect(r1.body.reply).toContain("名詞《めいし》");
    const r2 = await call(env, fetchFn, "POST", "/v1/assistant", { message: "明日の東京の天気は？", side: "ja" }, tok);
    expect(r2.body.off_topic).toBe(true);
    expect(r2.body.reply).toBe(OFF_TOPIC_REPLY.ja);
  });

  it("sends the memory summary and returns the updated one", async () => {
    const env = makeEnv();
    let seen = "";
    const { fetchFn } = fakeGoogle((_m, b) => {
      seen = JSON.stringify(b);
      return jsonResponse(geminiBody({ ...faAnswer, summary: "user: Persian speaker, practising は/が" }));
    });
    const tok = await setup(env, fetchFn);
    const r = await call(env, fetchFn, "POST", "/v1/assistant", { message: "یک آزمونک بده", side: "fa", summary: "old notes", summary_update: { previous: "old notes", turns: [{ role: "user", text: "سلام" }] } }, tok);
    expect(r.status).toBe(200);
    expect(r.body.summary).toBe("user: Persian speaker, practising は/が");
    expect(seen).toContain("old notes");
  });

  it("every model out of today's quota → 429, honest message in both languages, reset_at, never 'unlimited'", async () => {
    const env = makeEnv();
    const { fetchFn } = fakeGoogle(() => {
      return googleError(429, "Quota exceeded for metric: generate_content_free_tier_requests, limit: 20 per day PerDay", "RESOURCE_EXHAUSTED");
    });
    const tok = await setup(env, fetchFn);
    const r = await call(env, fetchFn, "POST", "/v1/assistant", { message: "فرق は و が", side: "fa" }, tok);
    expect(r.status).toBe(429);
    expect(r.body.error.kind).toBe("quota_exhausted");
    expect(r.body.error.message_fa).toContain(QUOTA_MESSAGE.fa);
    expect(r.body.error.message_ja).toContain(QUOTA_MESSAGE.ja);
    expect(typeof r.body.error.reset_at).toBe("number");
    expect(JSON.stringify(r.body)).not.toMatch(/unlimited|نامحدود|無制限/);
  });

  it("bad input → 400 with a Persian message", async () => {
    const env = makeEnv();
    const { fetchFn } = fakeGoogle(() => jsonResponse(geminiBody(faAnswer)));
    const tok = await setup(env, fetchFn);
    const r = await call(env, fetchFn, "POST", "/v1/assistant", { message: "" }, tok);
    expect(r.status).toBe(400);
    expect(r.body.error.message_fa).toBe("پیام خالی است.");
  });
});

async function kvKeys(kv: MemoryKV): Promise<string[]> {
  const anyKv = kv as any;
  if (anyKv.map instanceof Map) return [...anyKv.map.keys()];
  if (anyKv.store instanceof Map) return [...anyKv.store.keys()];
  if (anyKv.data instanceof Map) return [...anyKv.data.keys()];
  for (const v of Object.values(anyKv)) if (v instanceof Map) return [...(v as Map<string, unknown>).keys()];
  return [];
}

describe("age_group (course age gate)", () => {
  const base = { message: "این فحش یعنی چی؟", side: "fa" };
  it("accepts u14 / 14-17 / 18+ (and <14, adult) and ignores anything else", () => {
    expect((validateAssistant({ ...base, age_group: "u14" }) as AssistantInput).age_group).toBe("u14");
    expect((validateAssistant({ ...base, age_group: "<14" }) as AssistantInput).age_group).toBe("u14");
    expect((validateAssistant({ ...base, age_group: "14-17" }) as AssistantInput).age_group).toBe("14-17");
    expect((validateAssistant({ ...base, age_group: "18+" }) as AssistantInput).age_group).toBe("18+");
    expect((validateAssistant({ ...base, age_group: "adult" }) as AssistantInput).age_group).toBe("18+");
    expect((validateAssistant({ ...base, age_group: "12" }) as AssistantInput).age_group).toBeUndefined();
    expect((validateAssistant(base) as AssistantInput).age_group).toBeUndefined();
  });
  it("puts the age rule in the prompt: under 14 health-only, 14-17 no explicit, 18+ / absent unchanged", () => {
    const p = (a?: string) => buildAssistantPrompt(validateAssistant({ ...base, ...(a ? { age_group: a } : {}) }) as AssistantInput).system;
    expect(p("u14")).toContain("UNDER 14");
    expect(p("u14")).toContain("scientific/health wording");
    expect(p("14-17")).toContain("14 to 17");
    expect(p("14-17")).toContain("18+ only");
    expect(p("18+")).not.toContain("AGE (takes priority");
    expect(p()).not.toContain("AGE (takes priority");
    expect(p("18+")).toBe(p());
  });
  it("cache key: same as before without an age, different per age", async () => {
    const v = validateAssistant(base) as AssistantInput;
    const k0 = await assistantCacheKey(v);
    const ku = await assistantCacheKey(validateAssistant({ ...base, age_group: "u14" }) as AssistantInput);
    const kt = await assistantCacheKey(validateAssistant({ ...base, age_group: "14-17" }) as AssistantInput);
    expect(new Set([k0, ku, kt]).size).toBe(3);
    expect(k0).toBe(await assistantCacheKey({ ...v }));
  });
  it("ping lists assistant_age", () => {
    expect(FEATURES).toContain("assistant_age");
  });
});
