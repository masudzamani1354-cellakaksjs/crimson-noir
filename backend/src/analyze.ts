// POST /v1/analyze — deep analysis of ONE sentence (on tap).

import { LIMITS } from "./config";
import { errorBody, KINDS, makeError } from "./errors";
import { asArray, asString, asStringArray, parseModelJson } from "./jsonparse";
import { normalizePersian } from "./persian";
import { buildAnalyzePrompt } from "./prompts";
import { Router, RouterError } from "./router";
import type { Result } from "./translate";
import { ANALYZE_EXPLAIN, explainLangOf, say, withExplainLang } from "./explain_lang";

const STYLES = new Set(["formal", "casual", "polite", "very_casual", "literary", "romantic", "internet", "youth_slang", "dramatic", "natural"]);
const FREQ = new Set(["very_common", "common", "rare"]);
const FORMALITY = new Set(["very_casual", "casual", "neutral", "polite", "honorific", "humble", "literary", "vulgar"]);

const PUNCT = /[\s、。，．,.!?！？「」『』（）()［］\[\]…‥・〜~ー—\-:：;；"'“”‘’«»،؛؟]/g;

export function parseAnalysis(text: string) {
  const j = parseModelJson(text);
  if (!j) return undefined;
  const words = asArray(j.words)
    .map((w: any) => ({
      surface: asString(w?.surface),
      lemma: asString(w?.lemma),
      reading_kana: asString(w?.reading_kana),
      romaji: asString(w?.romaji).toLowerCase(),
      meaning_fa: normalizePersian(asString(w?.meaning_fa)),
      grammar_role_fa: normalizePersian(asString(w?.grammar_role_fa)),
      formation_fa: normalizePersian(asString(w?.formation_fa)),
      usage_fa: normalizePersian(asString(w?.usage_fa)),
      formality: FORMALITY.has(asString(w?.formality)) ? asString(w?.formality) : "neutral",
    }))
    .filter((w) => w.surface && w.surface.replace(PUNCT, "") !== "");
  if (!words.length) return undefined;
  const alternatives = asArray(j.alternatives)
    .map((a: any) => ({
      style: asString(a?.style),
      japanese: asString(a?.japanese),
      romaji: asString(a?.romaji),
      persian: normalizePersian(asString(a?.persian)),
      difference_fa: normalizePersian(asString(a?.difference_fa)),
      frequency: FREQ.has(asString(a?.frequency)) ? asString(a?.frequency) : "rare",
    }))
    .filter((a) => STYLES.has(a.style) && a.japanese);
  let most = asString(j.most_natural_style);
  if (!STYLES.has(most)) most = alternatives[0]?.style ?? "natural";
  return {
    japanese_sentence: asString(j.japanese_sentence),
    words,
    alternatives,
    most_natural_style: most,
    honorifics_fa: asStringArray(j.honorifics_fa).map(normalizePersian),
    uncertainty_fa: asStringArray(j.uncertainty_fa).map(normalizePersian),
  };
}

export async function handleAnalyze(input: { sentence?: unknown; context?: unknown; explain_lang?: unknown; learner?: unknown }, router: Router, requestId: string): Promise<Result> {
  const ex = explainLangOf(input);
  if (typeof input.sentence !== "string" || !input.sentence.trim()) {
    const e = makeError("bad_request", "sentence required");
    e.message_fa = "جمله خالی است.";
    return { status: 400, body: errorBody(e, requestId) };
  }
  const sentence = input.sentence.trim();
  if (sentence.length > LIMITS.maxAnalyzeChars) {
    const e = makeError("bad_request", "sentence too long");
    e.message_fa = `تحلیل عمیق برای یک جمله است (حداکثر ${LIMITS.maxAnalyzeChars} نویسه).`;
    return { status: 400, body: errorBody(e, requestId) };
  }
  const context = typeof input.context === "string" ? input.context.slice(0, 1500) : undefined;
  try {
    const r = await router.run(withExplainLang(buildAnalyzePrompt(sentence, context), ex, ANALYZE_EXPLAIN.fields, ANALYZE_EXPLAIN.keep), parseAnalysis, { timeoutMs: LIMITS.translateTimeoutMs });
    const v = r.value;
    // QA: the word list must cover the sentence.
    const jp = (v.japanese_sentence || sentence).replace(PUNCT, "");
    const joined = v.words.map((w) => w.surface).join("").replace(PUNCT, "");
    if (/[\u3040-\u30ff\u4e00-\u9fff]/.test(sentence) && joined !== jp) {
      v.uncertainty_fa.push(say(ex, "بررسی خودکار: کنار هم گذاشتن کلمات دقیقاً همان جمله را نمی‌سازد؛ ممکن است بخشی از جمله در تحلیل کلمه‌به‌کلمه جا افتاده یا تکرار شده باشد.", "自動チェック：単語をならべても元の文とぴったり同じになりません。単語ごとの分析で、文の一部がぬけたか、くり返されたかもしれません。"));
    }
    return {
      status: 200,
      body: { request_id: requestId, ...(ex === "ja" ? { explain_lang: "ja" } : {}), ...v, provider: { id: "gemini", model: r.model.id }, router_events: router.events, readings_are_advisory: true },
    };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    return { status: KINDS[err.kind].http || 502, body: errorBody(err, requestId) };
  }
}
