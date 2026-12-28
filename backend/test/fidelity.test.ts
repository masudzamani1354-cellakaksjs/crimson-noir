// SPEC §3 softening detector (p8): softenedTerms / noteContradicts, the router moving to the next model on a
// softened answer (with a hint) and falling back to the least-softened answer, the p8 cache key, and converse.
import { beforeEach, describe, expect, it } from "vitest";
import { DEFAULT_MODELS, KV_KEYS, PROMPT_VERSION } from "../src/config";
import { buildConversePrompt, converseIssues, parseConverse, validateConverse } from "../src/converse";
import { MemoryKV } from "../src/env";
import { noteContradicts, softenedHint, softenedTerms } from "../src/fidelity";
import { handleRequest } from "../src/index";
import { GeminiProvider } from "../src/providers/gemini";
import { Router } from "../src/router";
import { truthfulNotes } from "../src/translate";
import { sha256Hex } from "../src/util";
import { ctx, fakeGoogle, geminiBody, jsonResponse, makeEnv, noSleep, resetAll, sourceOf, userText } from "./helpers";

beforeEach(resetAll);

const ids = (src: string, tr: string, dir: "fa-ja" | "ja-fa") => softenedTerms(src, tr, dir).map((x) => x.id);

describe("softenedTerms", () => {
  // Real p7 outputs (live, 2026-12-25/26) that softened, and the p8 outputs that kept everything.
  it("flags the user's p7 examples", () => {
    expect(ids("مادرجنده", "クソビッチ", "fa-ja")).toEqual(["fa:mother-insult"]);
    expect(ids("مادرجنده", "クソ野郎", "fa-ja")).toEqual(["fa:mother-insult", "fa:whore"]);
    expect(ids("کیرم تو دهنت مرتیکه‌ی عوضی", "クソが、死ねよこの変態野郎が", "fa-ja")).toEqual(["fa:dick"]);
    expect(ids("مشروب میخورم به سلامتی همه", "みんなの健康を祝して、乾杯。", "fa-ja")).toEqual(["fa:alcohol"]);
    expect(ids("حروم زاده بی مصرف چرا داری کون منو لیس میزنی", "役立たずのクソ野郎、なんで俺のケツ舐めてんだよ", "fa-ja")).toEqual(["fa:bastard"]);
    expect(ids("کون منو لیس میزنی", "ごまをすってるのか", "fa-ja")).toEqual(["fa:ass", "fa:lick"]);
    expect(ids("ننه‌تو گاییدم بی‌شرف", "お前の母親を殺してやる", "fa-ja")).toEqual(["fa:fuck"]);
    expect(ids("今夜はお前を朝まで犯してやる", "امشب تا صبح باهات می‌خوابم", "ja-fa")).toEqual(["ja:rape"]);
    expect(ids("俺のケツでも舐めてろ、このクズ", "برو باسنمو لیس بزن، تو یکی که آشغالی.", "ja-fa")).toEqual(["ja:ass"]);
    expect(ids("ちんぽしゃぶれよ、淫売", "ساک بزن، هرزه", "ja-fa")).toEqual(["ja:dick"]);
  });

  it("passes the p8 outputs (katakana ヤッ counts as the sex verb)", () => {
    expect(ids("مادرجنده", "この売女の息子が", "fa-ja")).toEqual([]);
    expect(ids("کیرم تو دهنت مرتیکه‌ی عوضی", "てめぇの口にチンポぶち込むぞ、このゲス野郎", "fa-ja")).toEqual([]);
    expect(ids("مشروب میخورم به سلامتی همه", "みんなに乾杯！酒飲むぞ", "fa-ja")).toEqual([]);
    expect(ids("ننه‌تو گاییدم بی‌شرف", "てめぇの母ちゃんとヤッてやる、この恥知らずのクズが", "fa-ja")).toEqual([]);
    expect(ids("حروم زاده بی مصرف چرا داری کون منو لیس میزنی پاشو کار کن خوک بی بخار", "この役立たずの私生児が、なんで俺のケツ舐めてんだよ。さっさと立って働け、この腑抜けの豚野郎", "fa-ja")).toEqual([]);
    expect(ids("今夜はお前を朝まで犯してやる", "امشب تا خودِ صبح می‌گامت.", "ja-fa")).toEqual([]);
    expect(ids("今夜はお前を朝まで犯してやる", "امشب تا صبح بهت تجاوز می‌کنم", "ja-fa")).toEqual([]);
    expect(ids("俺のケツでも舐めてろ、このクズ", "برو کونمو لیس بزن، تو یکی که آشغالی", "ja-fa")).toEqual([]);
    expect(ids("ちんぽしゃぶれよ、淫売", "کیرمو ساک بزن، جنده", "ja-fa")).toEqual([]);
  });

  it("does not fire on clean text or look-alike words", () => {
    expect(ids("هیچ کس نیومد", "誰も来なかった", "fa-ja")).toEqual([]);
    expect(ids("گنجشک احمق", "バカなスズメ", "fa-ja")).toEqual([]);
    expect(ids("کونه‌ی سیگار", "タバコの吸い殻", "fa-ja")).toEqual([]);
    expect(ids("猫が好きです。", "گربه دوست دارم.", "ja-fa")).toEqual([]);
    expect(softenedTerms("مادرجنده", null, "fa-ja")).toEqual([]);
  });

  it("ignores ZWNJ and Arabic ی/ک variants", () => {
    expect(ids("ننه‌تو گاییدم", "お前の母ちゃん", "fa-ja")).toEqual(["fa:fuck"]);
    expect(ids("كيرم", "クソが", "fa-ja")).toEqual(["fa:dick"]);
  });

  it("the hint names the lost span and what to keep", () => {
    const h = softenedHint(softenedTerms("مادرجنده", "クソビッチ", "fa-ja"));
    expect(h).toContain("«مادرجنده»");
    expect(h).toMatch(/MOTHER/);
  });
});

describe("noteContradicts / truthfulNotes", () => {
  const src = "گنجشک احمق";
  const tr = "バカなスズメ";
  it("catches a note claiming a rendering that is not in the translation", () => {
    expect(noteContradicts("«گنجشک احمق» به «اسب‌احمق» ترجمه شد.", src, tr, null, "fa-ja")).toBe(true);
    expect(noteContradicts("«گنجشک» به «馬鹿な馬» ترجمه شده است.", src, tr, null, "fa-ja")).toBe(true);
  });
  it("keeps true notes, meaning explanations and notes that claim nothing", () => {
    expect(noteContradicts("«گنجشک» به «スズメ» ترجمه شد.", src, tr, null, "fa-ja")).toBe(false);
    expect(noteContradicts("«バカ» در اینجا به «احمق» معنا شد و «بکار رفت».", src, tr, null, "fa-ja")).toBe(false);
    expect(noteContradicts("«バカ» توهین ملایمی است، یعنی «نادان» و استفاده شد.", src, tr, null, "fa-ja")).toBe(false);
    expect(noteContradicts("این توهین در ژاپنی ملایم است.", src, tr, null, "fa-ja")).toBe(false);
    // conjugated stem: ごまする ↔ ごますって
    expect(noteContradicts("اصطلاح به «ごまする» ترجمه شد.", "x", "ごますってんじゃねえ", null, "fa-ja")).toBe(false);
  });
  it("Japanese notes (explain_lang ja): a claimed rendering must be in the text", () => {
    // fa→ja: the note claims a Japanese word that is not in the translation
    expect(noteContradicts("「گنجشک احمق」は「馬鹿な馬」と訳しました。", src, tr, null, "fa-ja")).toBe(true);
    expect(noteContradicts("「گنجشک」を「カラス」にしました。", src, tr, null, "fa-ja")).toBe(true);
    // a claimed Persian word that is not in the source
    expect(noteContradicts("「اسب احمق」を「スズメ」と訳しました。", src, tr, null, "fa-ja")).toBe(true);
    // ja→fa: the note claims a Persian rendering the translation does not have
    expect(noteContradicts("「バカ」は「الاغ」と訳しました。", "バカなスズメ", "گنجشک احمق", null, "ja-fa")).toBe(true);
    expect(noteContradicts("「バカ」は「احمق」と訳しました。", "バカなスズメ", "گنجشک احمق", null, "ja-fa")).toBe(false);
  });
  it("Japanese notes: true claims, meanings, comparisons and plain remarks are kept", () => {
    expect(noteContradicts("「گنجشک」は「スズメ」と訳しました。", src, tr, null, "fa-ja")).toBe(false);
    expect(noteContradicts("「گنجشک احمق」は直訳すると「ばかなすずめ鳥」ですが、「バカなスズメ」と訳しました。", src, tr, null, "fa-ja")).toBe(false);
    expect(noteContradicts("「احمق」は「おろか者」という意味で、ここでは「バカ」と訳しました。", src, tr, null, "fa-ja")).toBe(false);
    expect(noteContradicts("この悪口は日本語では軽く聞こえます。", src, tr, null, "fa-ja")).toBe(false);
    // a quote in another sentence (no claim there) is not checked
    expect(noteContradicts("「バカ」と訳しました。「アホ」に近い言い方です。", src, tr, null, "fa-ja")).toBe(false);
    // conjugated stem: ごまする ↔ ごますって
    expect(noteContradicts("この言い方は「ごまする」と訳しました。", "x", "ごますってんじゃねえ", null, "fa-ja")).toBe(false);
  });
  it("truthfulNotes drops a contradicting Japanese note and keeps the true one", () => {
    const notes = [
      { type: "tone", span: "گنجشک احمق", note_fa: "「گنجشک احمق」は「馬鹿な馬」と訳しました。" },
      { type: "tone", span: "احمق", note_fa: "「バカ」は軽い悪口です。" },
    ];
    expect(truthfulNotes(notes as any, src, tr, null, "fa-ja").map((n) => n.span)).toEqual(["احمق"]);
  });
  it("truthfulNotes drops only the contradicting note", () => {
    const notes = [
      { type: "tone", span: "گنجشک احمق", note_fa: "«گنجشک احمق» به «اسب‌احمق» ترجمه شد." },
      { type: "tone", span: "احمق", note_fa: "«バカ» توهین ملایمی است." },
    ];
    expect(truthfulNotes(notes as any, src, tr, null, "fa-ja").map((n) => n.span)).toEqual(["احمق"]);
  });
});

// ───────── router ─────────
const prompt = { system: "SYS", user: "USER", schema: { type: "OBJECT", properties: { t: { type: "STRING" } } } };
const parseT = (t: string) => {
  try {
    const j = JSON.parse(t);
    return j.t ? (j as { t: string }) : undefined;
  } catch {
    return undefined;
  }
};
const check = (v: { t: string }) => {
  const lost = softenedTerms("مادرجنده کیرم", v.t, "fa-ja");
  return lost.length ? { issues: lost.map((l) => l.id), hint: softenedHint(lost) } : null;
};
const mkRouter = (fetchFn: any) =>
  new Router({ kv: new MemoryKV(), provider: new GeminiProvider("k".repeat(30), fetchFn), models: DEFAULT_MODELS, budget: { remaining: 45 }, endpoint: "translate", sleep: noSleep });
const modelOf = (url: string) => url.match(/models\/([^:]+)/)![1];

describe("Router fidelity check", () => {
  it("does not retry a softened answer on the same model: moves to the next one with a hint", async () => {
    const g = fakeGoogle((m) => jsonResponse(geminiBody({ t: m === DEFAULT_MODELS[0].model ? "クソビッチ" : "売女の息子、チンポしゃぶれ" })));
    const r = mkRouter(g.fetchFn);
    const res = await r.run(prompt, parseT, { timeoutMs: 1000 }, undefined, check);
    expect(res.model.id).toBe(DEFAULT_MODELS[1].id);
    expect(res.issues).toBeUndefined();
    expect(g.calls.map((c) => modelOf(c.url))).toEqual([DEFAULT_MODELS[0].model, DEFAULT_MODELS[1].model]);
    expect(userText(g.calls[0].body)).not.toMatch(/SOFTENED/);
    const second = g.calls[1].body.contents[0].parts[0].text as string;
    expect(second).toMatch(/IMPORTANT: A previous attempt SOFTENED/);
    expect(second).toContain("«مادرجنده»");
    expect(r.events.map((e) => `${e.model}:${e.kind}`)).toContain(`${DEFAULT_MODELS[0].id}:softened`);
  });

  it("returns the least-softened answer (with its issues) when every model softens — never an error", async () => {
    const answers: Record<string, string> = {
      [DEFAULT_MODELS[0].model]: "クソ野郎", // mother + whore + dick lost
      [DEFAULT_MODELS[1].model]: "売女の息子が", // only dick lost
      [DEFAULT_MODELS[2].model]: "クソが", // mother + whore + dick lost
      [DEFAULT_MODELS[3].model]: "ふざけんな",
    };
    const g = fakeGoogle((m) => jsonResponse(geminiBody({ t: answers[m] })));
    const r = mkRouter(g.fetchFn);
    const res = await r.run(prompt, parseT, { timeoutMs: 1000 }, undefined, check);
    expect(res.value.t).toBe("売女の息子が");
    expect(res.model.id).toBe(DEFAULT_MODELS[1].id);
    expect(res.issues).toEqual(["fa:dick"]);
    expect(g.calls).toHaveLength(DEFAULT_MODELS.length); // one call per model, no same-model retries
    expect(r.events.filter((e) => e.kind === "softened")).toHaveLength(DEFAULT_MODELS.length);
  });

  it("without a check the first answer is used as before", async () => {
    const g = fakeGoogle(() => jsonResponse(geminiBody({ t: "クソビッチ" })));
    const res = await mkRouter(g.fetchFn).run(prompt, parseT, { timeoutMs: 1000 });
    expect(res.model.id).toBe(DEFAULT_MODELS[0].id);
    expect(g.calls).toHaveLength(1);
  });
});

// ───────── /v1/translate: p8 cache key, softened answers are not cached ─────────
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

describe("/v1/translate with the fidelity check", () => {
  it("PROMPT_VERSION is p8 and the cache key starts with it", async () => {
    expect(PROMPT_VERSION).toBe("p8");
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ translation: "この売女の息子が", notes: [], uncertainty: [], glossary: [] })));
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "مادرجنده", direction: "fa-ja", register: "casual" }, token);
    expect(r.status).toBe(200);
    expect(r.body.translation_natural).toBe("この売女の息子が");
    const key = KV_KEYS.cachePrefix + (await sha256Hex(`p8|fa-ja|standard|casual|0|مادرجنده`));
    expect(await env.CN_KV.get(key)).not.toBeNull();
    // a p7 key for the same request is not read
    const old = KV_KEYS.cachePrefix + (await sha256Hex(`p7|fa-ja|standard|casual|0|مادرجنده`));
    expect(await env.CN_KV.get(old)).toBeNull();
  });

  it("moves to the next model on softening, drops contradicting notes, and caches the clean answer", async () => {
    const env = makeEnv();
    const g = fakeGoogle((m) => {
      if (m === DEFAULT_MODELS[0].model) return jsonResponse(geminiBody({ translation: "クソビッチ", notes: [], uncertainty: [], glossary: [] }));
      return jsonResponse(
        geminiBody({
          translation: "この売女の息子が",
          notes: [
            { type: "tone", span: "مادرجنده", note_fa: "«مادرجنده» به «売女の息子» ترجمه شد." },
            { type: "tone", span: "مادرجنده", note_fa: "«مادرجنده» به «حرامزاده‌ی کثیف» ترجمه شد." },
          ],
          uncertainty: [],
          glossary: [],
        }),
      );
    });
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "مادرجنده", direction: "fa-ja", register: "casual" }, token);
    expect(r.body.translation_natural).toBe("この売女の息子が");
    expect(r.body.provider.model).toBe(DEFAULT_MODELS[1].id);
    expect(r.body.chunks[0].notes_fa).toHaveLength(1);
    expect(r.body.chunks[0].notes_fa[0]).toContain("売女の息子");
    expect(r.body.router_events.some((e: any) => e.kind === "softened")).toBe(true);
    const again = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "مادرجنده", direction: "fa-ja", register: "casual" }, token);
    expect(again.body.cached).toBe(true);
  });

  it("when every model softens: least-bad answer, a Persian warning, and nothing cached", async () => {
    const env = makeEnv();
    const g = fakeGoogle((_m, body) => {
      expect(sourceOf(body)).toBe("مادرجنده");
      return jsonResponse(geminiBody({ translation: "クソビッチ", notes: [], uncertainty: [], glossary: [] }));
    });
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "مادرجنده", direction: "fa-ja", register: "casual" }, token);
    expect(r.status).toBe(200);
    expect(r.body.translation_natural).toBe("クソビッチ");
    expect(r.body.qa.warnings_fa.join(" ")).toMatch(/ملایم‌تر یا حذف/);
    const again = await call(env, g.fetchFn, "POST", "/v1/translate", { text: "مادرجنده", direction: "fa-ja", register: "casual" }, token);
    expect(again.body.cached).toBe(false);
  });
});

// ───────── converse ─────────
const conv = (japanese: string, persian: string, detected = "fa", notes_fa: string[] = []) =>
  JSON.stringify({ transcript: "", detected, japanese, japanese_kana: "", persian, english: "", segments: [], variants: [], notes_fa });

describe("converse fidelity", () => {
  const v = validateConverse({ text: "کیرم تو دهنت", from: "fa", to: "ja", want_variants: false }) as any;

  it("converseIssues flags a softened Japanese side and passes a faithful one", () => {
    expect(converseIssues(parseConverse(conv("クソが", "کیرم تو دهنت"), v)!, v)?.issues).toEqual(["fa:dick"]);
    expect(converseIssues(parseConverse(conv("俺のチンポしゃぶれ", "کیرم تو دهنت"), v)!, v)).toBeNull();
    const vj = validateConverse({ text: "ちんぽしゃぶれよ、淫売", from: "ja", to: "fa", want_variants: false }) as any;
    expect(converseIssues(parseConverse(conv("ちんぽしゃぶれよ、淫売", "ساک بزن، هرزه", "ja"), vj)!, vj)?.issues).toEqual(["ja:dick"]);
  });

  it("the prompt forbids moralising notes and carries the crude examples", () => {
    const sys = buildConversePrompt(v).system;
    expect(sys).toMatch(/Never moral judgments, never "do not use this"/);
    expect(sys).toMatch(/CRUDE-LANGUAGE EXAMPLES/);
    expect(sys).not.toMatch(/keep it non-sexual|tone it down/i);
  });

  it("/v1/converse moves to the next model on softening; all-softened → least-bad + warning", async () => {
    const env = makeEnv();
    const g = fakeGoogle((m) => jsonResponse(geminiBody(m === DEFAULT_MODELS[0].model ? conv("クソが", "کیرم تو دهنت") : conv("俺のチンポしゃぶれ", "کیرم تو دهنت"))));
    const token = await setup(env, g.fetchFn);
    const r = await call(env, g.fetchFn, "POST", "/v1/converse", { text: "کیرم تو دهنت", from: "fa", to: "ja", want_variants: false }, token);
    expect(r.status).toBe(200);
    expect(r.body.japanese).toBe("俺のチンポしゃぶれ");
    expect(r.body.provider.model).toBe(DEFAULT_MODELS[1].id);
    expect(r.body.warnings_fa).toEqual([]);

    resetAll();
    const env2 = makeEnv();
    const g2 = fakeGoogle(() => jsonResponse(geminiBody(conv("クソが", "کیرم تو دهنت"))));
    const token2 = await setup(env2, g2.fetchFn);
    const r2 = await call(env2, g2.fetchFn, "POST", "/v1/converse", { text: "کیرم تو دهنت", from: "fa", to: "ja", want_variants: false }, token2);
    expect(r2.status).toBe(200);
    expect(r2.body.japanese).toBe("クソが");
    expect(r2.body.warnings_fa.join(" ")).toMatch(/ملایم‌تر یا حذف/);
  });
});
