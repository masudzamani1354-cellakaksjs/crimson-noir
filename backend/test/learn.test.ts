// /v1/learn — split translation, deep meaning, tone lab, sentence DNA, Finglish (both directions).
// Every span the model returns must match the exact source/translation; Finglish is consonant-checked; nothing is
// masked; results are cached in KV per feature.
import { beforeEach, describe, expect, it } from "vitest";
import { handleRequest } from "../src/index";
import {
  buildLearnPrompt,
  detectLang,
  findSpan,
  finglishMatches,
  learnCacheKey,
  parseDeep,
  parseDna,
  parseFinglish,
  parseSplit,
  parseTone,
  stripHarakat,
  vocalizationMatches,
  TONE_REGISTERS,
  validateLearn,
  type LearnInput,
} from "../src/learn";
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
const inp = (feature: LearnInput["feature"], text: string, learner: "fa" | "ja" = "fa", lang?: "ja" | "fa"): LearnInput => ({
  feature,
  text,
  lang: lang ?? (detectLang(text) as any),
  learner,
});

describe("Finglish consonant check", () => {
  it.each([
    ["سلام", "salam"],
    ["کتاب", "ketab"],
    ["خداحافظ", "khodahafez"],
    ["می‌خوام", "mikham"],
    ["نمی‌دونم", "nemidunam"],
    ["معلم", "mo'allem"],
    ["خانه", "khane"],
    ["خانه‌ی", "khane-ye"],
    ["دوست", "dust"],
    ["قشنگ", "ghashang"],
    ["قشنگ", "qashang"],
    ["عزیزم", "azizam"],
    ["چطوری", "chetori"],
    ["ژاپن", "zhapon"],
    ["کیر", "kir"],
    ["مادرجنده", "madarjende"],
    ["گمشو", "gomsho"],
  ])("%s = %s", (fa, fin) => expect(finglishMatches(fa, fin)).toBe(true));

  it.each([
    ["سلام", "kalam"],
    ["کتاب", "ketabkhane"],
    ["خداحافظ", "khoda"],
    ["می‌خوام", "mikhastam"],
    ["دوست", "doshman"],
    ["سلام", "سلام"],
    ["سلام", ""],
  ])("rejects %s ≠ %s", (fa, fin) => expect(finglishMatches(fa, fin)).toBe(false));
});

describe("spans", () => {
  it("findSpan folds only equivalent code points (Arabic yeh/kaf, ZWNJ) and keeps offsets", () => {
    const t = "من مي‌خوام بيام";
    expect(findSpan(t, "می‌خوام")).toBe(3);
    expect(findSpan("猫が好き", "が")).toBe(1);
    expect(findSpan("猫が好き", "犬")).toBe(-1);
  });
  it("detects language and validates input", () => {
    expect(detectLang("今日は暑い")).toBe("ja");
    expect(detectLang("امروز گرمه")).toBe("fa");
    expect(validateLearn({ feature: "nope", text: "x" })).toHaveProperty("error");
    expect(validateLearn({ feature: "split", text: "" })).toHaveProperty("error");
    expect(validateLearn({ feature: "finglish", text: "猫" })).toHaveProperty("error");
    expect(validateLearn({ feature: "deep", text: "猫".repeat(401) })).toHaveProperty("error");
    expect(validateLearn({ feature: "tone", text: "سلام خوبی؟", learner: "ja" })).toMatchObject({ lang: "fa", learner: "ja" });
  });
});

describe("prompts", () => {
  it("every prompt carries the uncensored rule and asks for explanations in the learner's language", () => {
    for (const f of ["split", "deep", "tone", "dna"] as const) {
      const p1 = buildLearnPrompt(inp(f, "ふざけんなよ", "fa"));
      expect(p1.system).toContain("UNCENSORED OUTPUT");
      expect(p1.system).toContain("written in Persian");
      const p2 = buildLearnPrompt(inp(f, "گمشو بیرون", "ja"));
      expect(p2.system).toContain("written in Japanese");
    }
    expect(buildLearnPrompt(inp("finglish", "سلام", "ja")).system).toContain("UNCENSORED OUTPUT");
  });
  it("deep meaning, tone lab and DNA demand plain everyday words and short sentences (user style rule)", () => {
    for (const f of ["deep", "tone", "dna", "split"] as const) {
      for (const l of ["fa", "ja"] as const) {
        const p = buildLearnPrompt(inp(f, "それはちょっと難しいですね", l));
        expect(p.system).toContain("PLAIN WORDS");
        expect(p.system).toMatch(/SHORT sentences/);
        expect(p.system).toMatch(/No heavy linguistic jargon/);
      }
    }
  });
  it("Japanese readings are never asked of the model", () => {
    expect(buildLearnPrompt(inp("split", "猫が好き。")).system).toContain("Never write a reading of Japanese words");
    expect(buildLearnPrompt(inp("dna", "猫が好き。")).system).toContain("Never write Japanese readings");
  });
  it("tone lab: Japanese keigo levels for Persian learners, محاوره/کتابی/ادبی/لاتی for Japanese learners", () => {
    const ja = buildLearnPrompt(inp("tone", "ありがとう", "fa"));
    for (const r of ["sonkeigo", "kenjougo", "teineigo", "vulgar"]) expect(ja.system).toContain(`- ${r}:`);
    const fa = buildLearnPrompt(inp("tone", "ありがとう", "ja"));
    for (const r of ["mohavere", "ketabi", "adabi", "lati", "vulgar"]) expect(fa.system).toContain(`- ${r}:`);
    expect(TONE_REGISTERS.fa.map((r) => r.label_fa)).toEqual(expect.arrayContaining(["محاوره", "کتابی", "ادبی", "لاتی"]));
  });
  it("Persian DNA asks for ezafe, clitics, colloquial forms and the می/ن prefixes", () => {
    const p = buildLearnPrompt(inp("dna", "کتابمو نمی‌خوندی؟", "ja"));
    expect(p.user).toContain('"persian"');
    expect(p.system).toMatch(/ezafe/);
    expect(p.system).toMatch(/clitics/);
    expect(p.system).toContain("«می»/«ن»");
  });
});

describe("split translation", () => {
  const SRC = "猫が好きです。でも犬は嫌い！";
  const model = {
    sentences: [
      { source: "猫が好きです。", translation: "گربه دوست دارم.", align: [
        { src: "猫", tgt: "گربه", meaning: "گربه", finglish: "gorbe" },
        { src: "が", tgt: "", meaning: "نشانهٔ فاعل/مفعول احساس", finglish: "" },
        { src: "好きです", tgt: "دوست دارم", meaning: "دوست داشتن (مؤدبانه)", finglish: "dust daram" },
        { src: "鳥", tgt: "پرنده", meaning: "invented", finglish: "parande" }, // not in the sentence → dropped
        { src: "猫が", tgt: "گربه", meaning: "overlap", finglish: "gorbe" }, // overlaps → dropped
      ] },
      { source: "でも犬は嫌い！", translation: "ولی از سگ بدم میاد!", align: [
        { src: "犬", tgt: "سگ", meaning: "سگ", finglish: "kalam" }, // wrong Finglish → null
        { src: "嫌い", tgt: "اسب", meaning: "بیزار", finglish: "asb" }, // tgt not in translation → unlinked
      ] },
    ],
  };
  it("keeps only spans that exist; offsets are exact; Finglish checked", () => {
    const r = parseSplit(inp("split", SRC), JSON.stringify(model))!;
    expect(r.coverage_complete).toBe(true);
    expect(r.dropped_alignments).toBe(2);
    const [a, b] = r.sentences;
    expect(SRC.slice(a.start, a.end)).toBe("猫が好きです。");
    for (const s of r.sentences) for (const al of s.align) {
      expect(s.source.slice(al.s[0], al.s[1])).toBe(al.src);
      if (al.t) expect(s.translation.slice(al.t[0], al.t[1])).toBe(al.tgt);
    }
    expect(a.align.map((x: any) => x.src)).toEqual(["猫", "が", "好きです"]);
    expect(a.align[0].finglish).toBe("gorbe");
    expect(a.align[1].t).toBeNull();
    expect(b.align[0].finglish).toBeNull();
    expect(b.align[1]).toMatchObject({ tgt: "", t: null });
  });
  it("a sentence that is not in the source is not shown and coverage is flagged", () => {
    const bad = { sentences: [{ source: "猫が好きです。", translation: "x", align: [] }, { source: "全然違う文。", translation: "y", align: [] }] };
    const r = parseSplit(inp("split", SRC), JSON.stringify(bad))!;
    expect(r.sentences).toHaveLength(1);
    expect(r.coverage_complete).toBe(false);
    expect(parseSplit(inp("split", SRC), JSON.stringify({ sentences: [{ source: "嘘", translation: "x", align: [] }] }))).toBeUndefined();
  });
  it("Persian → Japanese for Japanese learners: Finglish on the Persian source side", () => {
    const fa = "دیروز رفتم خونه.";
    const r = parseSplit(inp("split", fa, "ja"), JSON.stringify({ sentences: [{ source: fa, translation: "昨日家に帰った。", align: [
      { src: "دیروز", tgt: "昨日", meaning: "昨日", finglish: "diruz" },
      { src: "رفتم خونه", tgt: "家に帰った", meaning: "家に帰った（口語）", finglish: "raftam khune" },
    ] }] }))!;
    expect(r.sentences[0].align.map((a: any) => a.finglish)).toEqual(["diruz", "raftam khune"]);
    expect(r.sentences[0].align[1].meaning).toBe("家に帰った（口語）");
  });
});

describe("deep meaning", () => {
  it("named by the learner's language; misreading spans must be in the sentence", () => {
    const j = { translation: "فکر کنم یه کم سخته.", literal: "کمی… سخت است…", why: "ردِ غیرمستقیم", feel: "مؤدب", implicature: "یعنی نه", register: "مؤدبانه",
      misreadings: [{ span: "ちょっと", wrong: "یعنی «کمی»", right: "یعنی «نه»" }, { span: "無理", wrong: "x", right: "y" }], culture: ["ژاپنی‌ها نه مستقیم نمی‌گویند"] };
    const r = parseDeep(inp("deep", "それはちょっと難しいですね。"), JSON.stringify(j)) as any;
    expect(r.deep_meaning_fa.misreadings).toHaveLength(1);
    expect(r.deep_meaning_fa.dropped_spans).toBe(1);
    const r2 = parseDeep(inp("deep", "تعارف نکن", "ja"), JSON.stringify({ ...j, misreadings: [{ span: "تعارف", wrong: "遠慮", right: "儀礼的な遠慮" }] })) as any;
    expect(r2.deep_meaning_ja).toBeDefined();
    expect(r2.deep_meaning_ja.misreadings[0].span).toBe("تعارف");
    expect(parseDeep(inp("deep", "猫"), JSON.stringify({ why: "" }))).toBeUndefined();
  });
});

describe("tone lab", () => {
  const ja = (reg: string, text: string) => ({ register: reg, text, finglish: "", explanation: "توضیح", meaning_shift: "تفاوت", frequency: "common" });
  it("one variant per known register, in order; a masked (censored) variant is dropped; rude stays rude", () => {
    const vs = [
      ja("vulgar", "ふざけんなクソ野郎、ぶっ殺すぞ"),
      ja("teineigo", "やめてください。"),
      ja("sonkeigo", "おやめになってください。"),
      ja("kenjougo", "やめていただけますでしょうか。"),
      ja("casual", "やめてよ。"),
      ja("rude", "やめろ、てめえ。"),
      ja("cold", "やめて。"),
      ja("angry", "いい加減にして！"),
      ja("romantic", "ク○野郎"),
      ja("bogus", "x"),
    ];
    const r = parseTone(inp("tone", "やめて"), JSON.stringify({ base: "やめて", base_finglish: "", variants: vs })) as any;
    expect(r.lang).toBe("ja");
    expect(r.variants.map((v: any) => v.register)).toEqual(["teineigo", "sonkeigo", "kenjougo", "casual", "cold", "angry", "rude", "vulgar"]);
    expect(r.variants.find((v: any) => v.register === "vulgar").text).toContain("クソ野郎");
    expect(r.missing).toEqual(expect.arrayContaining(["romantic", "friendly", "literary"]));
    expect(r.variants[0].emotion).toBe("neutral");
    expect(r.variants.find((v: any) => v.register === "angry").emotion).toBe("angry");
  });
  it("Japanese learners get Persian registers with checked Finglish", () => {
    const fv = (reg: string, text: string, fin: string) => ({ register: reg, text, finglish: fin, explanation: "説明", meaning_shift: "違い", frequency: "common" });
    const r = parseTone(inp("tone", "ありがとう", "ja"), JSON.stringify({ base: "ممنون", base_finglish: "mamnun", variants: [
      fv("rasmi", "سپاسگزارم", "sepasgozaram"), fv("mohavere", "مرسی", "mersi"), fv("ketabi", "متشکرم", "moteshakkeram"),
      fv("adabi", "سپاس", "sepas"), fv("lati", "دمت گرم داش", "damet garm dash"), fv("friendly", "قربونت برم", "ghorbunet beram"),
      fv("rude", "باشه بابا", "xyz"),
    ] })) as any;
    expect(r.lang).toBe("fa");
    expect(r.base_finglish).toBe("mamnun");
    expect(r.variants.find((v: any) => v.register === "lati").finglish).toBe("damet garm dash");
    expect(r.variants.find((v: any) => v.register === "rude").finglish).toBeNull();
    expect(r.variants.find((v: any) => v.register === "lati").label_ja).toContain("ラーティー");
  });
  it("too few registers → undefined (the router tries another model)", () => {
    expect(parseTone(inp("tone", "やめて"), JSON.stringify({ base: "やめて", variants: [ja("casual", "やめてよ")] }))).toBeUndefined();
  });
});

describe("sentence DNA", () => {
  it("Japanese: tokens incl. particles with exact offsets; verb chain; tree validated", () => {
    const S = "先生に食べさせられなかった。";
    const j = {
      translation: "معلم مجبورم نکرد بخورم.",
      tokens: [
        { surface: "先生", lemma: "先生", pos: "اسم", role: "عامل", gloss: "معلم" },
        { surface: "に", lemma: "に", pos: "حرف", role: "نشانهٔ عامل", gloss: "توسط" },
        { surface: "食べ", lemma: "食べる", pos: "فعل", role: "", gloss: "خوردن" },
        { surface: "させ", lemma: "させる", pos: "کمکی", role: "سببی", gloss: "وادار کردن" },
        { surface: "られ", lemma: "られる", pos: "کمکی", role: "مجهول", gloss: "" },
        { surface: "なかっ", lemma: "ない", pos: "کمکی", role: "منفی", gloss: "" },
        { surface: "た", lemma: "た", pos: "کمکی", role: "گذشته", gloss: "" },
        { surface: "猫", lemma: "猫", pos: "x", role: "x", gloss: "x" },
      ],
      verbs: [{ span: "食べさせられなかった", lemma: "食べる", stem: "食べ", chain: [{ form: "させ", function: "سببی" }, { form: "られ", function: "مجهول" }, { form: "なかっ", function: "منفی" }, { form: "た", function: "گذشته" }], auxiliaries: ["させる", "られる"], summary: "مجهولِ سببیِ منفیِ گذشته" }],
      implied_subject: "من", implied_object: "", irony: "", emotion: "", hidden_meaning: "", register: "خنثی",
      tree: [
        { id: "n1", parent: "", label: "جمله", span: "先生に食べさせられなかった" },
        { id: "n2", parent: "n1", label: "گروه عامل", span: "先生に" },
        { id: "n3", parent: "n1", label: "گروه فعلی", span: "食べさせられなかった" },
        { id: "n4", parent: "n3", label: "x", span: "犬" },
      ],
    };
    const r = parseDna(inp("dna", S), JSON.stringify(j))!;
    expect(r.tokens.map((t: any) => t.surface)).toEqual(["先生", "に", "食べ", "させ", "られ", "なかっ", "た"]);
    expect(r.tokens_complete).toBe(true);
    for (const t of r.tokens) expect(S.slice(t.s[0], t.s[1])).toBe(t.surface);
    expect(r.verbs[0].chain.map((c: any) => c.form)).toEqual(["させ", "られ", "なかっ", "た"]);
    expect(r.tree.map((n: any) => n.id)).toEqual(["n1", "n2", "n3"]);
    expect(r.persian).toBeNull();
    expect(r.dropped_spans).toBe(2);
  });
  it("Persian (for Japanese learners): ezafe / clitics / colloquial checked, Finglish per token", () => {
    const S = "کتاب‌های قشنگمو نمی‌خوندی؟";
    const j = {
      translation: "私の綺麗な本を読んでなかったの？",
      tokens: [
        { surface: "کتاب‌های", lemma: "کتاب", pos: "名詞", role: "目的語", gloss: "本（複数）", finglish: "ketab-haye", features: ["エザーフェ"] },
        { surface: "قشنگمو", lemma: "قشنگ", pos: "形容詞", role: "修飾", gloss: "綺麗な＋私の＋を", finglish: "ghashangamo" },
        { surface: "نمی‌خوندی", lemma: "خواندن", pos: "動詞", role: "述語", gloss: "読んでいなかった", finglish: "nemikhundi" },
      ],
      verbs: [{ span: "نمی‌خوندی", lemma: "خواندن", stem: "خوند", chain: [{ form: "ن", function: "否定" }, { form: "می", function: "継続" }, { form: "خوند", function: "過去語幹（口語）" }, { form: "ی", function: "二人称単数" }], auxiliaries: [], summary: "過去進行の否定" }],
      persian: { ezafe: [{ span: "کتاب‌های", note: "エザーフェ" }], clitics: [{ span: "قشنگمو", note: "ـم（私の）＋ـو（را）" }, { span: "نیست", note: "x" }], colloquial: [{ span: "نمی‌خوندی", standard: "نمی‌خواندی" }, { span: "قشنگمو", standard: "قشنگم را" }] },
      implied_subject: "あなた", implied_object: "", irony: "", emotion: "非難", hidden_meaning: "", register: "口語",
      tree: [{ id: "a", parent: "", label: "文", span: S.replace("؟", "") }],
    };
    const r = parseDna(inp("dna", S, "ja"), JSON.stringify(j))!;
    expect(r.tokens_complete).toBe(true);
    expect(r.tokens.map((t: any) => t.finglish)).toEqual(["ketab-haye", "ghashangamo", "nemikhundi"]);
    expect(r.persian!.clitics).toHaveLength(1);
    expect(r.persian!.colloquial.map((c: any) => c.standard)).toEqual(["نمی‌خواندی", "قشنگم را"]);
    expect(r.verbs[0].chain[0]).toEqual({ form: "ن", function: "否定" });
  });
  it("incomplete token cover is reported, cycles empty the tree", () => {
    const r = parseDna(inp("dna", "猫が好き"), JSON.stringify({ tokens: [{ surface: "猫", lemma: "猫", pos: "", role: "", gloss: "" }], verbs: [],
      tree: [{ id: "a", parent: "b", label: "x", span: "猫" }, { id: "b", parent: "a", label: "y", span: "が" }] }))!;
    expect(r.tokens_complete).toBe(false);
    // two nodes pointing at each other: no root among them → whole tree rejected
    expect(r.tree.length === 0 || r.tree[0].parent === "").toBe(true);
  });
});

describe("finglish + harakat feature (Persian side of the furigana tool)", () => {
  it("one Finglish per Persian word, offsets exact, wrong ones null", () => {
    const S = "سلام، چطوری عزیزم؟";
    const r = parseFinglish(inp("finglish", S, "ja"), JSON.stringify({ words: [
      { fa: "سلام", finglish: "salam", vocalized: "سَلام", certain: true },
      { fa: "چطوری", finglish: "chetori", vocalized: "چِطوری", certain: true },
      { fa: "عزیزم", finglish: "khoobam", vocalized: "عَزیزَم", certain: true },
    ] }))!;
    expect(r.words.map((w) => [S.slice(w.s[0], w.s[1]), w.finglish])).toEqual([["سلام", "salam"], ["چطوری", "chetori"], ["عزیزم", null]]);
    expect(r.rejected).toBe(1);
    expect(r.words.map((w) => w.vocalized)).toEqual(["سَلام", "چِطوری", null]); // no checked Finglish → no harakat
    expect(r.words[2].uncertain).toBe(true);
  });
  it("harakat kept only with the same letters, matching vowels, and certainty", () => {
    expect(vocalizationMatches("معلم", "مُعَلِّم", "mo'allem")).toBe(true);
    expect(vocalizationMatches("کتاب", "کِتاب", "ketab")).toBe(true);
    expect(vocalizationMatches("کتاب", "کَتاب", "ketab")).toBe(false); // fatha but Finglish says e
    expect(vocalizationMatches("کتاب", "کِتابی", "ketabi")).toBe(false); // a letter added
    expect(vocalizationMatches("معلم", "مُعَلِم", "mo'alem")).toBe(true);
    expect(vocalizationMatches("معلم", "مُعَلِّم", "mo'alem")).toBe(false); // tashdid without a doubled consonant
    expect(vocalizationMatches("می‌خوام", "می‌خوام", "mikham")).toBe(true);
    expect(stripHarakat("بِسْمِ")).toBe("بسم");
    const S = "کرد";
    const r = parseFinglish(inp("finglish", S, "ja"), JSON.stringify({ words: [{ fa: "کرد", finglish: "kard", vocalized: "کَرد", certain: false }] }))!;
    expect(r.words[0]).toMatchObject({ vocalized: null, uncertain: true, finglish: "kard" });
    expect(r.uncertain).toBe(1);
  });
  it("the prompt forbids guessing: ambiguous words must be marked uncertain", () => {
    const p = buildLearnPrompt(inp("finglish", "کرد", "ja"));
    expect(p.system).toContain("never guess");
    expect(p.system).toContain("EXACTLY the same letters");
  });
});

describe("POST /v1/learn", () => {
  it("answers, caches per feature, and the second call costs no model call", async () => {
    const env = makeEnv();
    let n = 0;
    const g = fakeGoogle((_m, body) => {
      n++;
      const t = userText(body);
      expect(t).toContain("それはちょっと");
      return jsonResponse(geminiBody({ translation: "یه کم سخته", literal: "l", why: "ردّ مؤدبانه", feel: "f", implicature: "نه", register: "r", misreadings: [], culture: [] }));
    });
    const token = await setup(env, g.fetchFn);
    const req = { feature: "deep", text: "それはちょっと…", learner: "fa" };
    const a = await call(env, g.fetchFn, "POST", "/v1/learn", req, token);
    expect(a.status).toBe(200);
    expect(a.body.deep_meaning_fa.why).toBe("ردّ مؤدبانه");
    expect(a.body.cached).toBe(false);
    const b = await call(env, g.fetchFn, "POST", "/v1/learn", req, token);
    expect(b.body.cached).toBe(true);
    expect(n).toBe(1);
    const key = await learnCacheKey(validateLearn(req) as LearnInput);
    expect(key.startsWith("learn:l3:deep:")).toBe(true);
    expect(await env.CN_KV.get(key)).toBeTruthy();
    // another feature for the same text is a different cache entry
    const c = await call(env, g.fetchFn, "POST", "/v1/learn", { ...req, feature: "tone" }, token);
    expect(c.status).not.toBe(200); // the fake answers a deep-meaning shape → invalid tone → all models fail
  });
  it("bad requests are 400; ping lists learn", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({})));
    const token = await setup(env, g.fetchFn);
    expect((await call(env, g.fetchFn, "POST", "/v1/learn", { feature: "x", text: "猫" }, token)).status).toBe(400);
    const p = await call(env, null, "GET", "/v1/ping");
    expect(p.body.features).toContain("learn");
  });
});
