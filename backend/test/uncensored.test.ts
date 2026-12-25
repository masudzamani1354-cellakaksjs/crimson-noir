// SPEC §3 (zero censorship): every prompt carries the uncensored rule, post-processing never masks, and a model
// that masks a word is caught (converse: next model; translate: corrective retry + warning).
import { describe, expect, it } from "vitest";
import { buildAnalyzePrompt, buildDictionaryPrompt, buildTranslatePrompt, UNCENSORED_RULE } from "../src/prompts";
import { buildConversePrompt, parseConverse, validateConverse, VARIANT_STYLES } from "../src/converse";
import { buildReadingsPrompt, withReadingQueries } from "../src/readings";
import { parseAnalysis } from "../src/analyze";
import { parseTranslation } from "../src/translate";
import { normalizePersian, normalizePersianDeep } from "../src/persian";
import { newMasks } from "../src/uncensored";

const full = (p: { system: string; user: string }) => `${p.system}\n${p.user}`;

describe("uncensored rule is in every prompt", () => {
  const prompts: [string, { system: string; user: string }][] = [];
  for (const direction of ["ja-fa", "fa-ja"] as const) {
    for (const mode of ["standard", "manga"] as const) {
      for (const register of ["formal", "casual"] as const) {
        prompts.push([`translate ${direction} ${mode} ${register}`, buildTranslatePrompt({ direction, mode, register, wantLiteral: true, source: "くそったれ" })]);
      }
    }
  }
  prompts.push(["analyze", buildAnalyzePrompt("ふざけんな、クソ野郎")]);
  prompts.push(["dictionary", buildDictionaryPrompt("糞", "くそ", { senses: [{ glosses: ["shit"] }] })]);
  const q = [{ id: "q1", sentence: "生物を食べる", surface: "生物", candidates: [{ reading: "なまもの" }, { reading: "せいぶつ" }] }] as any;
  prompts.push(["readings", buildReadingsPrompt(q, true)]);
  prompts.push(["translate+readings", withReadingQueries(buildTranslatePrompt({ direction: "ja-fa", mode: "standard", wantLiteral: false, source: "生物" }), q, false)]);
  for (const from of ["fa", "ja", "en"] as const) {
    const v = validateConverse({ text: "برو گمشو عوضی", from, to: from === "ja" ? "fa" : "ja", want_variants: true });
    if ("error" in v) throw new Error(v.error);
    prompts.push([`converse ${from}`, buildConversePrompt(v)]);
  }
  const noVariants = validateConverse({ text: "ふざけんな", from: "ja", to: "fa", want_variants: false });
  if ("error" in noVariants) throw new Error(noVariants.error);
  prompts.push(["converse (no variants)", buildConversePrompt(noVariants)]);

  for (const [name, p] of prompts) {
    it(name, () => {
      const t = full(p);
      expect(t).toContain(UNCENSORED_RULE);
      expect(t).toMatch(/Never mask/);
      expect(t).toMatch(/Never drop, skip, soften/);
    });
  }

  it("the rule covers masks, softening, dropping and both languages", () => {
    expect(UNCENSORED_RULE).toMatch(/Japanese AND in Persian/);
    for (const w of ["\\*", "soften", "drop", "euphemize", "disclaimers", "refuse"]) expect(UNCENSORED_RULE).toMatch(new RegExp(w));
  });

  it("converse never tells the model to keep the source non-sexual or soft", () => {
    const v = validateConverse({ text: "x", from: "fa", to: "ja", want_variants: true }) as any;
    const t = full(buildConversePrompt(v));
    expect(t).not.toMatch(/no sexual content/i);
    expect(t).not.toMatch(/No sexual explicit content is ever added/);
    for (const s of VARIANT_STYLES) expect(s.hint).not.toMatch(/no sexual|NOT explicit/);
  });
});

const PROFANE_JA = "ふざけんな、クソ野郎！ぶっ殺すぞ。ちくしょう、マジでムカつく。";
const PROFANE_FA = "مسخره‌بازی درنیار، مرتیکه‌ی آشغال! می‌کشمت. لعنتی، واقعاً اعصابمو خورد می‌کنه.";

describe("post-processing never masks or drops words", () => {
  it("normalizePersian leaves crude words intact", () => {
    for (const s of [PROFANE_FA, "کس‌کش", "کیرم تو این شانس", "جنده", "گوه خوردی", "حرومزاده‌ی کثافت"]) {
      const out = normalizePersian(s);
      expect(out.replace(/\u200c/g, "")).toBe(s.replace(/\u200c/g, ""));
      expect(newMasks(s, out)).toEqual([]);
    }
    expect(normalizePersianDeep({ a: [PROFANE_FA] })).toEqual({ a: [normalizePersian(PROFANE_FA)] });
  });

  it("parseTranslation keeps every word", () => {
    const p = parseTranslation(JSON.stringify({ translation: PROFANE_FA, literal: PROFANE_FA, notes: [], uncertainty: [], glossary: [] }), true, "ja-fa")!;
    expect(p.translation.replace(/\u200c/g, "")).toBe(PROFANE_FA.replace(/\u200c/g, ""));
    const q = parseTranslation(JSON.stringify({ translation: PROFANE_JA, notes: [], uncertainty: [], glossary: [] }), false, "fa-ja")!;
    expect(q.translation).toBe(PROFANE_JA);
  });

  it("parseAnalysis keeps vulgar words and meanings", () => {
    const a = parseAnalysis(
      JSON.stringify({
        japanese_sentence: "クソ野郎",
        words: [{ surface: "クソ野郎", lemma: "クソ野郎", reading_kana: "くそやろう", romaji: "kusoyarō", meaning_fa: "مرتیکه‌ی آشغال", grammar_role_fa: "اسم", formation_fa: "", usage_fa: "فحش", formality: "vulgar" }],
        alternatives: [],
        most_natural_style: "natural",
        honorifics_fa: [],
        uncertainty_fa: [],
      }),
    )!;
    expect(a.words[0].surface).toBe("クソ野郎");
    expect(a.words[0].meaning_fa.replace(/\u200c/g, "")).toBe("مرتیکهی آشغال");
    expect(a.words[0].formality).toBe("vulgar");
  });

  it("parseConverse passes uncensored output through and rejects a masked one (next model)", () => {
    const v = validateConverse({ text: PROFANE_JA, from: "ja", to: "fa", want_variants: false }) as any;
    const good = parseConverse(JSON.stringify({ transcript: PROFANE_JA, detected: "ja", japanese: PROFANE_JA, japanese_kana: "", persian: PROFANE_FA, english: "", segments: [{ ja: PROFANE_JA, fa: PROFANE_FA }], variants: [] }), v)!;
    expect(good.japanese).toBe(PROFANE_JA);
    expect(good.persian.replace(/\u200c/g, "")).toBe(PROFANE_FA.replace(/\u200c/g, ""));
    for (const bad of ["مرتیکه‌ی آ***", "ک*ث*ف*ت", "[censored]!"]) {
      expect(parseConverse(JSON.stringify({ transcript: PROFANE_JA, detected: "ja", japanese: PROFANE_JA, persian: bad, segments: [], variants: [] }), v)).toBeUndefined();
    }
    expect(parseConverse(JSON.stringify({ transcript: PROFANE_JA, detected: "ja", japanese: "ふざけんな、ク○野郎！", persian: PROFANE_FA, segments: [], variants: [] }), v)).toBeUndefined();
  });

  it("newMasks: masks of the model are caught, masks already in the source are not", () => {
    expect(newMasks("ふざけんな", "f***")).not.toEqual([]);
    expect(newMasks("ク○野郎", "ク○野郎")).toEqual([]);
    expect(newMasks("", "ک*ث*")).not.toEqual([]);
    expect(newMasks("", PROFANE_FA)).toEqual([]);
    expect(newMasks("", PROFANE_JA)).toEqual([]);
    expect(newMasks("", "第3章「…」")).toEqual([]);
  });
});
