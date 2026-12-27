// Explanations in the learner's language (PARITY D1–D3): `explain_lang: "ja"` (alias `learner: "ja"`) makes
// translator notes, word analysis, dictionary AI notes and conversation notes Japanese; translations and Persian
// meanings stay as they are; the Persian side (no parameter) gets exactly the old prompt and cache key.
import { beforeEach, describe, expect, it } from "vitest";
import { buildConversePrompt, converseCacheKey, validateConverse } from "../src/converse";
import { explainLangOf, retagSchema, say, TRANSLATE_EXPLAIN, withExplainLang } from "../src/explain_lang";
import { handleRequest } from "../src/index";
import { buildAnalyzePrompt, buildTranslatePrompt } from "../src/prompts";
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
const sys = (body: any) => String(body?.systemInstruction?.parts?.[0]?.text ?? "") + "\n" + userText(body);
const RULE = /EXPLANATION LANGUAGE: JAPANESE/;

describe("explain_lang parameter", () => {
  it("/v1/ping lists explain_lang next to the older features", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({})));
    const r = await call(env, g.fetchFn, "GET", "/v1/ping");
    expect(r.body.features).toEqual(expect.arrayContaining(["explain_lang", "dictionary_batch", "converse_memory", "packs-meta", "learn"]));
  });

  it("reads explain_lang or learner; anything else is fa", () => {
    expect(explainLangOf({ explain_lang: "ja" })).toBe("ja");
    expect(explainLangOf({ learner: "ja" })).toBe("ja");
    expect(explainLangOf({ explain_lang: "en" })).toBe("fa");
    expect(explainLangOf({})).toBe("fa");
    expect(explainLangOf(null)).toBe("fa");
    expect(say("ja", "فا", "日")).toBe("日");
    expect(say("fa", "فا", "日")).toBe("فا");
  });

  it("fa leaves a prompt untouched; ja adds the rule, a reminder and Japanese schema descriptions", () => {
    const p = buildTranslatePrompt({ direction: "ja-fa", mode: "standard", wantLiteral: false, source: "先輩、待って。" });
    expect(withExplainLang(p, "fa", TRANSLATE_EXPLAIN.fields, TRANSLATE_EXPLAIN.keep)).toBe(p);
    const j = withExplainLang(p, "ja", TRANSLATE_EXPLAIN.fields, TRANSLATE_EXPLAIN.keep);
    expect(j.system.startsWith(p.system)).toBe(true);
    expect(j.system).toMatch(RULE);
    expect(j.system).toMatch(/"note_fa"/);
    expect(j.system).toMatch(/never softens/);
    expect(j.user).toMatch(/REMINDER/);
    const s = JSON.stringify(j.schema);
    expect(s).toMatch(/plain Japanese explanation/);
    // the translation field keeps its Persian description
    expect((j.schema as any).properties.translation.description).toMatch(/Persian/);
    expect((j.schema as any).properties.notes.items.properties.note_fa.description).toMatch(/plain Japanese/);
  });

  it("retagSchema reaches nested arrays of strings", () => {
    const out = retagSchema(buildAnalyzePrompt("猫が好き。").schema, new Set(["meaning_fa", "honorifics_fa"])) as any;
    expect(out.properties.words.items.properties.meaning_fa.description).toMatch(/plain Japanese/);
    expect(out.properties.honorifics_fa.items.description).toMatch(/plain Japanese/);
    expect(out.properties.words.items.properties.surface.description).toBeUndefined();
  });
});

describe("/v1/translate", () => {
  it("ja: the model is asked for Japanese notes, the cache keys differ, the answer says explain_lang", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() =>
      jsonResponse(geminiBody({ translation: "سلام، خوبی؟", notes: [{ type: "register", span: "元気ですか", note_fa: "「خوبی؟」は友だちどうしのくだけた言い方です。" }], uncertainty: [], glossary: [] })),
    );
    const token = await setup(env, g.fetchFn);
    const before = g.calls.length;
    const fa = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "こんにちは、元気ですか。", direction: "ja-fa" }, token);
    expect(fa.status).toBe(200);
    expect(fa.body.explain_lang).toBeUndefined();
    const faPrompt = sys(g.calls[g.calls.length - 1].body);
    expect(faPrompt).not.toMatch(RULE);
    const n1 = g.calls.length;
    const ja = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "こんにちは、元気ですか。", direction: "ja-fa", explain_lang: "ja" }, token);
    expect(ja.status).toBe(200);
    expect(ja.body.cached).toBe(false); // not served from the Persian-side cache
    expect(g.calls.length).toBeGreaterThan(n1);
    expect(sys(g.calls[g.calls.length - 1].body)).toMatch(RULE);
    expect(ja.body.explain_lang).toBe("ja");
    expect(ja.body.translation_natural).toBe("سلام، خوبی؟");
    expect(ja.body.chunks[0].notes[0].note_fa).toMatch(/くだけた/);
    // the Persian side's cache still answers the Persian side
    const fa2 = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "こんにちは、元気ですか。", direction: "ja-fa" }, token);
    expect(fa2.body.cached).toBe(true);
    expect(fa2.body.explain_lang).toBeUndefined();
    expect(before).toBeGreaterThan(0);
  });

  it("ja: the server's own warnings are Japanese (direction mismatch)", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ translation: "سلام", notes: [], uncertainty: [], glossary: [] })));
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "سلام دوست من", direction: "ja-fa", learner: "ja" }, token);
    expect(r.status).toBe(200);
    const w = r.body.qa.warnings_fa.join(" ");
    expect(w).toMatch(/翻訳の向き/);
    expect(w).not.toMatch(/[\u0600-\u06ff]{3}/);
  });
});

describe("/v1/analyze and /v1/dictionary/explain", () => {
  it("analyze ja: rule in the prompt, explain_lang in the answer, automatic check in Japanese", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() =>
      jsonResponse(geminiBody({
        japanese_sentence: "猫が好き。",
        words: [{ surface: "猫", lemma: "猫", reading_kana: "ねこ", romaji: "neko", meaning_fa: "ねこ（動物）", grammar_role_fa: "名詞", formation_fa: "", usage_fa: "", formality: "neutral" }],
        alternatives: [{ style: "casual", japanese: "猫好き", romaji: "neko suki", persian: "عاشق گربه‌ام", difference_fa: "友だちに", frequency: "very_common" }],
        most_natural_style: "casual", honorifics_fa: [], uncertainty_fa: [],
      })),
    );
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/analyze", { sentence: "猫が好き。", explain_lang: "ja" }, token);
    expect(r.status).toBe(200);
    expect(sys(g.calls[g.calls.length - 1].body)).toMatch(RULE);
    expect(r.body.explain_lang).toBe("ja");
    expect(r.body.alternatives[0].persian).toBe("عاشق گربه‌ام");
    expect(r.body.uncertainty_fa.join(" ")).toMatch(/自動チェック/);
    // Persian side unchanged
    const f = await call(env, g.fetchFn, "POST", "/v1/analyze", { sentence: "猫が好き。" }, token);
    expect(sys(g.calls[g.calls.length - 1].body)).not.toMatch(RULE);
    expect(f.body.explain_lang).toBeUndefined();
    expect(f.body.uncertainty_fa.join(" ")).toMatch(/بررسی خودکار/);
  });

  it("dictionary ja: Persian meanings kept, notes and warnings Japanese, label_ja", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() =>
      jsonResponse(geminiBody({
        summary_fa: "目上の仲間",
        senses: [
          { sense_index: 0, pos_fa: "名詞", meanings_fa: ["ارشد"], misc_fa: [], usage_note_fa: "" },
          { sense_index: 5, pos_fa: "名詞", meanings_fa: ["معنی ساختگی"], misc_fa: [], usage_note_fa: "" },
        ],
        examples: [], warnings_fa: [],
      })),
    );
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/dictionary/explain", { word: "先輩", reading: "せんぱい", entry: { senses: [{ pos: ["n"], glosses: ["senior"] }] }, explain_lang: "ja" }, token);
    expect(r.status).toBe(200);
    const prompt = sys(g.calls[g.calls.length - 1].body);
    expect(prompt).toMatch(RULE);
    expect(prompt).toMatch(/"meanings_fa" and each example's "fa" stay in PERSIAN/);
    expect(r.body.explain_lang).toBe("ja");
    expect(r.body.label_ja).toMatch(/JMdict/);
    expect(r.body.senses[0].meanings_fa).toEqual(["ارشد"]);
    expect(r.body.warnings_fa.join(" ")).toMatch(/消しました/);
  });
});

describe("/v1/converse", () => {
  it("ja: roles swap, notes rule, separate cache key; fa: prompt and key unchanged", async () => {
    const vFa = validateConverse({ text: "こんにちは", from: "ja", to: "fa", want_variants: false, context: [{ who: "them", text: "سلام" }] }) as any;
    const vJa = validateConverse({ text: "こんにちは", from: "ja", to: "fa", want_variants: false, context: [{ who: "them", text: "سلام" }], explain_lang: "ja" }) as any;
    expect(vFa.explain).toBeUndefined();
    expect(vJa.explain).toBe("ja");
    const pFa = buildConversePrompt(vFa);
    const pJa = buildConversePrompt(vJa);
    expect(pFa.system).not.toMatch(RULE);
    expect(pFa.user).toMatch(/Japanese person: سلام/);
    expect(pJa.system).toMatch(RULE);
    expect(pJa.system).toMatch(/THE USER of this app is a JAPANESE speaker/);
    expect(pJa.user).toMatch(/Persian speaker: سلام/);
    expect(await converseCacheKey(vFa)).not.toBe(await converseCacheKey(vJa));
    // the fa key is what it was before this change (no explain field in it)
    const { explain: _e, ...plain } = vJa;
    expect(await converseCacheKey(plain)).toBe(await converseCacheKey(vFa));
  });

  it("ja end to end: explain_lang in the answer, notes as the model wrote them", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() =>
      jsonResponse(geminiBody({ transcript: "こんにちは", detected: "ja", japanese: "こんにちは", japanese_kana: "こんにちは", persian: "سلام", english: "Hello", segments: [{ ja: "こんにちは", fa: "سلام", en: "Hello" }], variants: [], notes_fa: ["「سلام」はいつでも使えるあいさつです。"] })),
    );
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/converse", { text: "こんにちは", from: "ja", to: "fa", want_variants: false, explain_lang: "ja" }, token);
    expect(r.status).toBe(200);
    expect(r.body.explain_lang).toBe("ja");
    expect(r.body.notes_fa[0]).toMatch(/あいさつ/);
    expect(sys(g.calls[g.calls.length - 1].body)).toMatch(RULE);
  });
});
