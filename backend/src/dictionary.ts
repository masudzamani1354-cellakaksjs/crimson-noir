// POST /v1/dictionary/explain — Persian rendering of a JMdict entry supplied by the app.
// Contract addition: the app sends the JMdict entry it already has offline in `entry`
// (the Worker has no dictionary). Without it we refuse rather than let the model invent senses.

import { LIMITS } from "./config";
import { errorBody, KINDS, makeError } from "./errors";
import { asArray, asString, asStringArray, parseModelJson } from "./jsonparse";
import { normalizePersianDeep } from "./persian";
import { buildDictionaryPrompt } from "./prompts";
import { Router, RouterError } from "./router";
import type { Result } from "./translate";
import { DICTIONARY_EXPLAIN, explainLangOf, say, withExplainLang } from "./explain_lang";

interface InSense {
  glosses: string[];
  pos: string[];
  misc: string[];
}

/** Accepts {senses:[{gloss|glosses, pos, misc, field, dial, info}]} (+ optional examples). */
export function normalizeEntry(entry: any): { senses: InSense[]; examples: { ja: string; en?: string }[]; kanji: string[]; kana: string[] } | null {
  if (!entry || typeof entry !== "object") return null;
  const senses = asArray(entry.senses ?? entry.sense).map((s: any) => ({
    glosses: asStringArray(s?.glosses ?? s?.gloss),
    pos: asStringArray(s?.pos),
    misc: [...asStringArray(s?.misc), ...asStringArray(s?.field), ...asStringArray(s?.dial), ...asStringArray(s?.info)],
  })).filter((s) => s.glosses.length);
  if (!senses.length) return null;
  const examples = asArray(entry.examples).map((x: any) => ({ ja: asString(x?.ja ?? x?.japanese), en: asString(x?.en ?? x?.english) || undefined })).filter((x) => x.ja);
  return { senses, examples, kanji: asStringArray(entry.kanji ?? entry.k_ele), kana: asStringArray(entry.kana ?? entry.readings ?? entry.r_ele) };
}

export async function handleDictionaryExplain(input: { word?: unknown; reading?: unknown; entry?: unknown; explain_lang?: unknown; learner?: unknown }, router: Router, requestId: string): Promise<Result> {
  const ex = explainLangOf(input);
  const badReq = (fa: string) => {
    const e = makeError("bad_request", fa);
    e.message_fa = fa;
    return { status: 400, body: errorBody(e, requestId) };
  };
  if (typeof input.word !== "string" || !input.word.trim()) return badReq("واژه خالی است.");
  const entry = normalizeEntry(input.entry);
  if (!entry) return badReq("دادهٔ JMdict این واژه (entry با senses و glosses) ارسال نشده است؛ بدون آن معنی ساخته نمی‌شود تا چیزی از خود ساخته نشود.");
  if (JSON.stringify(entry).length > 12000) return badReq("دادهٔ واژه بیش از حد بزرگ است.");
  const reading = typeof input.reading === "string" ? input.reading : undefined;
  const indexed = { ...entry, senses: entry.senses.map((s, i) => ({ sense_index: i, ...s })) };

  const parse = (text: string) => {
    const j = parseModelJson(text);
    if (!j) return undefined;
    const senses = asArray(j.senses)
      .map((s: any, i: number) => ({
        sense_index: Number.isInteger(s?.sense_index) ? s.sense_index : i,
        pos_fa: asString(s?.pos_fa),
        meanings_fa: asStringArray(s?.meanings_fa),
        misc_fa: asStringArray(s?.misc_fa),
        usage_note_fa: asString(s?.usage_note_fa),
      }))
      .filter((s) => s.meanings_fa.length);
    if (!senses.length) return undefined;
    return {
      summary_fa: asString(j.summary_fa),
      senses,
      examples: asArray(j.examples).map((x: any) => ({ ja: asString(x?.ja), fa: asString(x?.fa) })).filter((x) => x.ja && x.fa),
      warnings_fa: asStringArray(j.warnings_fa),
    };
  };

  try {
    const r = await router.run(withExplainLang(buildDictionaryPrompt(input.word, reading, indexed), ex, DICTIONARY_EXPLAIN.fields, DICTIONARY_EXPLAIN.keep), parse, { timeoutMs: LIMITS.smallTimeoutMs });
    const v = normalizePersianDeep(r.value);
    // Guard: no invented senses, no invented examples.
    const n = entry.senses.length;
    const before = v.senses.length;
    v.senses = v.senses.filter((s) => s.sense_index >= 0 && s.sense_index < n);
    const seen = new Set<number>();
    v.senses = v.senses.filter((s) => (seen.has(s.sense_index) ? false : (seen.add(s.sense_index), true)));
    if (v.senses.length < before) v.warnings_fa.push(say(ex, "معانی اضافه‌ای که در JMdict نبود حذف شد.", "JMdict になかった意味は消しました。"));
    if (v.senses.length < n) v.warnings_fa.push(say(ex, `${n - v.senses.length} معنی از JMdict ترجمه نشد؛ متن انگلیسی اصلی را ببینید.`, `JMdict の意味のうち ${n - v.senses.length} 個は訳せませんでした。元の英語を見てください。`));
    const allowed = new Set(entry.examples.map((x) => x.ja.trim()));
    v.examples = v.examples.filter((x) => allowed.has(x.ja.trim()));
    const senses = v.senses.map((s) => ({ ...s, gloss_en: entry.senses[s.sense_index].glosses, pos: entry.senses[s.sense_index].pos }));
    return {
      status: 200,
      body: {
        request_id: requestId,
        word: input.word,
        reading: reading ?? null,
        source: "JMdict",
        ai_translated: true,
        label_fa: "ترجمهٔ ماشینی معانی انگلیسی JMdict به فارسی",
        ...(ex === "ja" ? { explain_lang: "ja", label_ja: "JMdict の英語の意味をペルシア語に機械翻訳（説明は日本語）" } : {}),
        summary_fa: v.summary_fa,
        senses,
        examples: v.examples,
        warnings_fa: v.warnings_fa,
        provider: { id: "gemini", model: r.model.id },
      },
    };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    return { status: KINDS[err.kind].http || 502, body: errorBody(err, requestId) };
  }
}
