import { beforeEach, describe, expect, it } from "vitest";
import { KV_KEYS } from "../src/config";
import { handleRequest } from "../src/index";
import { sha256Hex } from "../src/util";
import { ctx, fakeGoogle, geminiBody, googleError, jsonResponse, makeEnv, noSleep, resetAll, sourceOf, userText } from "./helpers";

beforeEach(resetAll);

const BASE = "https://api.test";

async function call(env: any, fetchFn: any, method: string, path: string, body?: unknown, token?: string) {
  const headers: Record<string, string> = { "content-type": "application/json" };
  if (token) headers["x-cn-token"] = token;
  const res = await handleRequest(new Request(BASE + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) }), env, ctx, { fetchFn, sleep: noSleep });
  await Promise.all(ctx.pending.splice(0));
  return { status: res.status, body: (await res.json()) as any };
}

/** Fake Gemini that "translates" by echoing each source line prefixed with ت: (keeps line structure). */
function echoTranslator(opts: { failSource?: (src: string) => boolean } = {}) {
  return fakeGoogle((_m, body) => {
    const src = sourceOf(body);
    if (opts.failSource?.(src)) return googleError(503, "high demand", "UNAVAILABLE");
    const translation = src.split("\n").map((l) => (l.trim() ? `ترجمه: ${l} می روم` : "")).join("\n");
    return jsonResponse(geminiBody({ translation, literal: translation, notes: [{ type: "tone", span: "x", note_fa: "یادداشت" }], uncertainty: [], glossary: [{ source: "ミナト", target: "میناتو" }] }));
  });
}

async function setup(env: any, fetchFn: any) {
  const r = await call(env, fetchFn, "POST", "/v1/setup", { setup_code: "test-setup-code-123", gemini_key: "AIza" + "x".repeat(35) });
  expect(r.status).toBe(200);
  return r.body.access_token as string;
}

describe("voice packs", () => {
  it("GET /v1/packs/<name> serves the stored bytes without auth; unknown pack 404", async () => {
    const env = makeEnv();
    const raw = new Uint8Array([0, 1, 2, 250, 255, 65]);
    await env.CN_KV.put("pack:irodori-dialogues", btoa(String.fromCharCode(...raw)));
    const res = await handleRequest(new Request(BASE + "/v1/packs/irodori-dialogues"), env, ctx, {});
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toBe("application/x-tar");
    expect(new Uint8Array(await res.arrayBuffer())).toEqual(raw);
    const miss = await handleRequest(new Request(BASE + "/v1/packs/nope"), env, ctx, {});
    expect(miss.status).toBe(404);
    const bad = await handleRequest(new Request(BASE + "/v1/packs/../cfg"), env, ctx, {});
    expect(bad.status).toBe(404);
  });

  it("slang JSON packs: meta route, JSON content type, version + sha256 headers; meta 404 without packmeta", async () => {
    const env = makeEnv();
    const body = new TextEncoder().encode(JSON.stringify({ pack: "slang-ja", version: 2, entries: [] }));
    const sha = [...new Uint8Array(await crypto.subtle.digest("SHA-256", body))].map((b) => b.toString(16).padStart(2, "0")).join("");
    await env.CN_KV.put("pack:slang-ja", btoa(String.fromCharCode(...body)));
    expect((await handleRequest(new Request(BASE + "/v1/packs/slang-ja/meta"), env, ctx, {})).status).toBe(404);
    await env.CN_KV.put("packmeta:slang-ja", JSON.stringify({ version: 2, sha256: sha, bytes: body.length, content_type: "application/json; charset=utf-8" }));
    const m = await handleRequest(new Request(BASE + "/v1/packs/slang-ja/meta"), env, ctx, {});
    expect(m.status).toBe(200);
    expect(await m.json()).toEqual({ name: "slang-ja", version: 2, sha256: sha, bytes: body.length });
    const r = await handleRequest(new Request(BASE + "/v1/packs/slang-ja"), env, ctx, {});
    expect(r.status).toBe(200);
    expect(r.headers.get("content-type")).toBe("application/json; charset=utf-8");
    expect(r.headers.get("x-pack-version")).toBe("2");
    expect(r.headers.get("x-pack-sha256")).toBe(sha);
    expect(new Uint8Array(await r.arrayBuffer())).toEqual(body);
    // cfg:* is never reachable through the pack route
    expect((await handleRequest(new Request(BASE + "/v1/packs/cfg:token_hash"), env, ctx, {})).status).toBe(404);
  });
});

describe("ping / auth / setup", () => {
  it("ping needs no auth", async () => {
    const r = await call(makeEnv(), null, "GET", "/v1/ping");
    expect(r.body).toMatchObject({ ok: true, version: expect.any(String) });
  });

  it("ping reports version 1.2.0+ with the endpoints the app needs; an unknown route answers 404 not_found", async () => {
    const r = await call(makeEnv(), null, "GET", "/v1/ping");
    const [maj, min] = String(r.body.version).split(".").map(Number);
    expect(maj * 100 + min).toBeGreaterThanOrEqual(102);
    expect(r.body.features).toEqual(expect.arrayContaining(["converse", "readings", "tts", "analyze"]));
    const nf = await call(makeEnv(), null, "POST", "/v1/does-not-exist", {});
    expect(nf.status).toBe(404);
    expect(nf.body.error.kind).toBe("not_found");
    expect(nf.body.server_version).toBe(r.body.version);
  });

  it("before setup, endpoints answer no_key; setup stores the key and only a token hash", async () => {
    const env = makeEnv();
    const g = echoTranslator();
    expect((await call(env, g.fetchFn, "GET", "/v1/health", undefined, "x")).body.error.kind).toBe("no_key");
    const bad = await call(env, g.fetchFn, "POST", "/v1/setup", { setup_code: "wrong", gemini_key: "AIza" + "x".repeat(35) });
    expect(bad.status).toBe(401);
    const token = await setup(env, g.fetchFn);
    expect(token.length).toBeGreaterThan(30);
    expect(await env.CN_KV.get(KV_KEYS.tokenHash)).toBe(await sha256Hex(token));
    expect([...env.CN_KV.store.values()].some((v) => v.v === token)).toBe(false);
    // second setup without token is refused
    expect((await call(env, g.fetchFn, "POST", "/v1/setup", { setup_code: "test-setup-code-123", gemini_key: "AIza" + "y".repeat(35) })).status).toBe(409);
    // rotation with the token works and issues a new token
    const rot = await call(env, g.fetchFn, "POST", "/v1/setup", { gemini_key: "AIza" + "z".repeat(35) }, token);
    expect(rot.status).toBe(200);
    expect(rot.body.rotated).toBe(true);
    expect(await env.CN_KV.get(KV_KEYS.geminiKey)).toBe("AIza" + "z".repeat(35));
  });

  it("rejects an invalid Gemini key at setup", async () => {
    const env = makeEnv();
    const fetchFn = async () => googleError(400, "API key not valid. Please pass a valid API key.", "INVALID_ARGUMENT");
    const r = await call(env, fetchFn, "POST", "/v1/setup", { setup_code: "test-setup-code-123", gemini_key: "AIza" + "x".repeat(35) });
    expect(r.status).toBe(400);
    expect(r.body.error.kind).toBe("invalid_key");
    expect(await env.CN_KV.get(KV_KEYS.geminiKey)).toBeNull();
  });

  it("rejects a wrong token", async () => {
    const env = makeEnv();
    const g = echoTranslator();
    await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "猫" }, "wrong");
    expect(r.status).toBe(401);
    expect(r.body.error.kind).toBe("unauthorized");
    expect(r.body.error.message_fa).toMatch(/توکن/);
  });
});

describe("/v1/translate", () => {
  it("translates a short text with the full contract shape and Persian orthography repair", async () => {
    const env = makeEnv();
    const g = echoTranslator();
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "「おい！」\n猫だ。", direction: "auto", mode: "standard", want_literal: true }, token);
    expect(r.status).toBe(200);
    const b = r.body;
    expect(b).toMatchObject({ detected: "ja", direction: "ja-fa", source_text: "「おい！」\n猫だ。", japanese_text: "「おい！」\n猫だ。", cached: false, provider: { id: "gemini", model: "gemini-3.1-flash-lite" } });
    expect(b.chunks).toHaveLength(1);
    expect(b.translation_natural).toBe("ترجمه: 「おい！」 می‌روم\nترجمه: 猫だ。 می‌روم");
    expect(b.translation_literal).toBe(b.translation_natural);
    expect(b.chunks[0].notes_fa).toEqual(["x: یادداشت"]);
    expect(b.qa.all_chunks_returned).toBe(true);
    expect(Array.isArray(b.uncertainty)).toBe(true);
    // the prompt carries zero-censorship + orthography rules and the safety settings are off
    const sent = g.calls.find((c) => c.url.includes("generateContent"))!;
    expect(sent.body.systemInstruction.parts[0].text).toMatch(/ZERO CENSORSHIP/);
    expect(sent.body.systemInstruction.parts[0].text).toMatch(/ZWNJ/);
    expect(sent.body.safetySettings.every((s: any) => s.threshold === "BLOCK_NONE")).toBe(true);
  });

  it("serves the second identical request from the KV cache", async () => {
    const env = makeEnv();
    const g = echoTranslator();
    const token = await setup(env, g.fetchFn);
    await call(env, g.fetchFn, "POST", "/v1/translate", { text: "猫だ。" }, token);
    const n = g.calls.length;
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "猫だ。" }, token);
    expect(r.body.cached).toBe(true);
    expect(g.calls.length).toBe(n);
    // different mode → different cache key
    const m = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "猫だ。", mode: "manga" }, token);
    expect(m.body.cached).toBe(false);
  });

  it("chunks long texts, carries context + glossary forward, and keeps paragraphs", async () => {
    const env = makeEnv();
    const g = echoTranslator();
    const token = await setup(env, g.fetchFn);
    const para = "ミナトは坂を上った。".repeat(150); // 1500 chars
    const text = [para, para, "", para, para].join("\n");
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text, direction: "ja-fa" }, token);
    expect(r.status).toBe(200);
    expect(r.body.chunks.length).toBeGreaterThan(1);
    const gen = g.calls.filter((c) => c.url.includes("generateContent"));
    expect(userText(gen[0].body)).not.toMatch(/CONTEXT_SOURCE/);
    expect(userText(gen[1].body)).toMatch(/CONTEXT_SOURCE/);
    expect(userText(gen[1].body)).toMatch(/ミナト → میناتو/);
    expect(r.body.translation_natural.split("\n").filter((l: string) => l.trim()).length).toBe(4);
    expect(r.body.translation_natural).toContain("\n\n");
    expect(r.body.qa.all_chunks_returned).toBe(true);
  });

  it("never drops a failed chunk: returns it with null + warning", async () => {
    const env = makeEnv();
    const bad = "これは失敗する段落です。".repeat(320);
    const g = echoTranslator({ failSource: (s) => s.includes("失敗") });
    const token = await setup(env, g.fetchFn);
    const good = "これは成功する段落です。".repeat(320);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: [good, bad, good].join("\n\n") }, token);
    expect(r.status).toBe(200);
    const chunks = r.body.chunks;
    expect(chunks).toHaveLength(3);
    expect(chunks[1].translation_natural).toBeNull();
    expect(chunks[1].source).toBe(bad);
    expect(chunks[1].error.kind).toBe("model_overloaded");
    expect(chunks[2].translation_natural).not.toBeNull();
    expect(r.body.qa.all_chunks_returned).toBe(false);
    expect(r.body.qa.warnings_fa.join(" ")).toMatch(/بخش ۲|بخش 2/);
    expect(r.body.translation_natural).toContain("⟦بخش 2 ترجمه نشد⟧");
    // incomplete results are not cached
    const again = await call(env, g.fetchFn, "POST", "/v1/translate", { text: [good, bad, good].join("\n\n") }, token);
    expect(again.body.cached).toBe(false);
  });

  it("returns a classified error when nothing could be translated", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => googleError(400, "User location is not supported for the API use.", "FAILED_PRECONDITION"));
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "猫だ。" }, token);
    expect(r.status).toBe(502);
    expect(r.body.error.kind).toBe("region_blocked");
    expect(r.body.error.fix_fa).toBeTruthy();
    const h = await call(env, g.fetchFn, "GET", "/v1/health", undefined, token);
    expect(h.body.last_errors.some((e: any) => e.kind === "region_blocked")).toBe(true);
  });

  it("splits a chunk whose output was truncated (MAX_TOKENS)", async () => {
    const env = makeEnv();
    const g = fakeGoogle((_m, body) => {
      const src = sourceOf(body);
      if (src.length > 300) return jsonResponse(geminiBody('{"translation":"cut', "MAX_TOKENS"));
      return jsonResponse(geminiBody({ translation: "ت".repeat(src.length * 2), notes: [], uncertainty: [], glossary: [] }));
    });
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "猫が好きです。".repeat(70) }, token);
    expect(r.status).toBe(200);
    expect(r.body.qa.all_chunks_returned).toBe(true);
    expect(r.body.translation_natural.length).toBeGreaterThan(400);
  });

  it("re-asks once when lines look dropped, and warns if still short", async () => {
    const env = makeEnv();
    let n = 0;
    const g = fakeGoogle(() => {
      n++;
      return jsonResponse(geminiBody({ translation: "فقط یک خط", notes: [], uncertainty: [], glossary: [] }));
    });
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "一行目です。\n二行目です。\n三行目です。\n四行目です。" }, token);
    expect(n).toBe(2);
    const sent = g.calls.filter((c) => c.url.includes("generateContent"));
    expect(userText(sent[1].body)).toMatch(/Translate EVERY line/);
    expect(r.body.qa.warnings_fa.join(" ")).toMatch(/خطوط/);
  });

  it("FA→JA: detects Persian, passes register, back-translation is Persian", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ translation: "明日の会議を延期できますか。", back_translation_fa: "آیا می توانیم جلسه را عقب بیندازیم؟", notes: [], uncertainty: [], glossary: [] })));
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "می‌شه جلسه رو عقب بندازیم؟", register: "casual", want_literal: true }, token);
    expect(r.body).toMatchObject({ detected: "fa", direction: "fa-ja", register: "casual", japanese_text: "明日の会議を延期できますか。", translation_literal: "آیا می‌توانیم جلسه را عقب بیندازیم؟" });
    const sent = g.calls.find((c) => c.url.includes("generateContent"))!;
    expect(userText(sent.body)).toMatch(/CASUAL/);
  });

  it("validates input", async () => {
    const env = makeEnv();
    const g = echoTranslator();
    const token = await setup(env, g.fetchFn);
    expect((await call(env, g.fetchFn, "POST", "/v1/translate", { text: "" }, token)).status).toBe(400);
    expect((await call(env, g.fetchFn, "POST", "/v1/translate", { text: "hello" }, token)).body.error.kind).toBe("bad_request");
    expect((await call(env, g.fetchFn, "POST", "/v1/translate", { text: "猫", direction: "xx" }, token)).status).toBe(400);
    expect((await call(env, g.fetchFn, "POST", "/v1/translate", { text: "猫".repeat(20001) }, token)).status).toBe(400);
  });
});

describe("/v1/health", () => {
  it("probes every model live, caches ~60s, and reports classified errors + quota", async () => {
    const env = makeEnv();
    const g = fakeGoogle((m) => (m.startsWith("gemma") ? googleError(503, "This model is currently experiencing high demand.", "UNAVAILABLE") : jsonResponse(geminiBody("ok"))));
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "GET", "/v1/health", undefined, token);
    expect(r.body.overall).toBe("degraded");
    expect(r.body.providers).toHaveLength(4);
    const gemma = r.body.providers.find((p: any) => p.id === "gemma-4-31b-it");
    expect(gemma).toMatchObject({ status: "error", error: { kind: "model_overloaded", http_status: 503 } });
    expect(gemma.error.message_fa).toMatch(/شلوغ/);
    const flash = r.body.providers.find((p: any) => p.id === "gemini-3.1-flash-lite");
    expect(flash).toMatchObject({ status: "ok", quota: { used_today: 1, est_limit: 500 } });
    const probe = g.calls.find((c) => c.url.includes("flash-lite:generateContent"))!;
    expect(probe.body.generationConfig.maxOutputTokens).toBeLessThanOrEqual(64);
    const n = g.calls.length;
    const r2 = await call(env, g.fetchFn, "GET", "/v1/health", undefined, token);
    expect(r2.body.cached).toBe(true);
    expect(g.calls.length).toBe(n);
  });

  it("does not probe a model already out of daily quota", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody("ok")));
    const token = await setup(env, g.fetchFn);
    await env.CN_KV.put(KV_KEYS.routerState, JSON.stringify({ exhausted: { "gemini-3.1-flash-lite": Date.now() + 3600_000 } }));
    const r = await call(env, g.fetchFn, "GET", "/v1/health?force=1", undefined, token);
    expect(r.body.providers[0]).toMatchObject({ status: "error", probed: false, error: { kind: "quota_exhausted" } });
    expect(g.calls.some((c) => c.url.includes("3.1-flash-lite:generateContent"))).toBe(false);
  });
});

describe("/v1/analyze and /v1/dictionary/explain", () => {
  it("analyze filters punctuation entries and invalid styles, flags incomplete coverage", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() =>
      jsonResponse(geminiBody({
        japanese_sentence: "猫が好き。",
        words: [
          { surface: "猫", lemma: "猫", reading_kana: "ねこ", romaji: "Neko", meaning_fa: "گربه", grammar_role_fa: "اسم", formation_fa: "", usage_fa: "", formality: "neutral" },
          { surface: "。", lemma: "", reading_kana: "", romaji: "", meaning_fa: "", grammar_role_fa: "", formation_fa: "", usage_fa: "", formality: "neutral" },
        ],
        alternatives: [{ style: "made_up", japanese: "x", romaji: "x", persian: "x", difference_fa: "x", frequency: "common" }, { style: "casual", japanese: "猫好き", romaji: "neko suki", persian: "عاشق گربه‌ام", difference_fa: "خودمانی", frequency: "very_common" }],
        most_natural_style: "casual", honorifics_fa: [], uncertainty_fa: [],
      })),
    );
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/analyze", { sentence: "猫が好き。" }, token);
    expect(r.status).toBe(200);
    expect(r.body.words).toHaveLength(1);
    expect(r.body.words[0].romaji).toBe("neko");
    expect(r.body.alternatives.map((a: any) => a.style)).toEqual(["casual"]);
    expect(r.body.uncertainty_fa.join(" ")).toMatch(/بررسی خودکار/);
  });

  it("dictionary requires JMdict data and removes invented senses/examples", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() =>
      jsonResponse(geminiBody({
        summary_fa: "ارشد",
        senses: [
          { sense_index: 0, pos_fa: "اسم", meanings_fa: ["ارشد"], misc_fa: [], usage_note_fa: "" },
          { sense_index: 5, pos_fa: "اسم", meanings_fa: ["معنی ساختگی"], misc_fa: [], usage_note_fa: "" },
        ],
        examples: [{ ja: "先輩は優しい。", fa: "سنپای مهربان است." }],
        warnings_fa: [],
      })),
    );
    const token = await setup(env, g.fetchFn);
    expect((await call(env, g.fetchFn, "POST", "/v1/dictionary/explain", { word: "先輩" }, token)).status).toBe(400);
    const r = await call(env, g.fetchFn, "POST", "/v1/dictionary/explain", { word: "先輩", reading: "せんぱい", entry: { senses: [{ pos: ["n"], glosses: ["senior"] }] } }, token);
    expect(r.status).toBe(200);
    expect(r.body.senses).toHaveLength(1);
    expect(r.body.senses[0]).toMatchObject({ sense_index: 0, gloss_en: ["senior"] });
    expect(r.body.examples).toEqual([]);
    expect(r.body.ai_translated).toBe(true);
    expect(r.body.warnings_fa.join(" ")).toMatch(/حذف/);
  });
});

describe("/v1/router", () => {
  it("requires the token, then reads and writes cfg:router", async () => {
    const env = makeEnv();
    const g = echoTranslator();
    const token = await setup(env, g.fetchFn);
    expect((await call(env, g.fetchFn, "GET", "/v1/router", undefined, "wrong-token")).status).toBe(401);
    const r0 = await call(env, g.fetchFn, "GET", "/v1/router", undefined, token);
    expect(r0.status).toBe(200);
    expect(r0.body.order[0]).toBe("gemini-3.1-flash-lite");
    const r1 = await call(env, g.fetchFn, "PUT", "/v1/router", { order: ["gemini-3.8-flash", "gemini-3.1-flash-lite"] }, token);
    expect(r1.body.order).toEqual(["gemini-3.8-flash", "gemini-3.1-flash-lite"]);
    expect(JSON.parse((await env.CN_KV.get(KV_KEYS.router))!)).toEqual(["gemini-3.8-flash", "gemini-3.1-flash-lite"]);
    const tr = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "こんにちは、元気ですか。", direction: "ja-fa" }, token);
    expect(tr.body.provider).toMatchObject({ model: "gemini-3.8-flash", label_fa: "3.8 Flash" });
    expect(tr.body.chunks[0].model).toBe("gemini-3.8-flash");
  });
});
