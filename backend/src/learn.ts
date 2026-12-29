// POST /v1/learn — the learning tools, for BOTH directions (a Persian speaker learning Japanese, and a Japanese
// speaker learning Persian). One endpoint, one `feature` per tool:
//   split     — Split Translation: the text sentence by sentence with its translation, and a word/phrase alignment
//               whose spans are checked against the exact source and translation (an alignment the model invents
//               is dropped, never shown).
//   deep      — Deep Meaning: why natives phrase the sentence this way, cultural feel, implicature, and where a
//               speaker of the learner's language is likely to misunderstand it.
//   tone      — Tone Lab: the same message in many registers (formal, romantic, cold, angry, rude, vulgar, literary,
//               keigo levels for Japanese; محاوره/کتابی/ادبی/لاتی for Persian), each with what changes in meaning.
//   dna       — Sentence DNA: every token (particles included) with its role, verb structure (stem, conjugation
//               chain, auxiliaries), implied subject, irony/کنایه, emotion, hidden meaning, register, and a tree.
//   finglish  — Finglish (Latin) for every Persian word of a text (Furigana tool, Persian side).
// Readings of JAPANESE are never taken from the model: the app computes them on the device (Mecari / its
// dictionary engine) and shows ambiguity honestly. Finglish for Persian comes from the model and is kept only when
// its consonants match the Persian letters (finglishMatches); otherwise it is dropped (null), never shown wrong.
// Every explanation is written in the learner's own language (Persian or Japanese). Nothing is censored.

import { LIMITS } from "./config";
import type { KVLike } from "./env";
import { errorBody, KINDS, makeError } from "./errors";
import { asArray, asString, asStringArray, parseModelJson } from "./jsonparse";
import { normalizePersian } from "./persian";
import { MEANING_PRECISION } from "./prompts";
import type { Prompt } from "./providers/types";
import { Router, RouterError } from "./router";
import type { Result } from "./translate";
import { CRUDE_EXAMPLES, newMasks, UNCENSORED_RULE } from "./uncensored";
import { sha256Hex } from "./util";

/** Bump when a learn prompt/shape changes (invalidates the KV cache of these features only). */
export const LEARN_VERSION = "l4";
export const LEARN_FEATURES = ["split", "deep", "tone", "dna", "finglish"] as const;
export type LearnFeature = (typeof LEARN_FEATURES)[number];
export type Lang = "ja" | "fa";

export const LEARN_LIMITS: Record<LearnFeature, number> = { split: 2000, deep: 400, tone: 300, dna: 300, finglish: 2000 };

/** Registers offered by Tone Lab, per language of the OUTPUT. */
export const TONE_REGISTERS: Record<Lang, { id: string; label_fa: string; label_ja: string; hint: string; emotion: string }[]> = {
  ja: [
    { id: "teineigo", label_fa: "مؤدبانه (丁寧語)", label_ja: "丁寧語", hint: "polite です/ます", emotion: "neutral" },
    { id: "sonkeigo", label_fa: "احترام به دیگری (尊敬語)", label_ja: "尊敬語", hint: "respectful keigo raising the listener/subject (いらっしゃる, 召し上がる, お〜になる)", emotion: "neutral" },
    { id: "kenjougo", label_fa: "فروتنانه (謙譲語)", label_ja: "謙譲語", hint: "humble keigo lowering the speaker (伺う, 申す, 参る, お〜する)", emotion: "neutral" },
    { id: "casual", label_fa: "خودمانی (タメ口)", label_ja: "タメ口", hint: "plain form between friends", emotion: "happy" },
    { id: "friendly", label_fa: "گرم و دوستانه", label_ja: "親しみ", hint: "warm, friendly, kind", emotion: "happy" },
    { id: "romantic", label_fa: "عاشقانه", label_ja: "ロマンチック", hint: "romantic, affectionate (not explicit unless the source is)", emotion: "shy" },
    { id: "cold", label_fa: "سرد", label_ja: "冷たい", hint: "cold, distant, curt", emotion: "cold" },
    { id: "angry", label_fa: "عصبانی", label_ja: "怒り", hint: "angry but not vulgar", emotion: "angry" },
    { id: "rude", label_fa: "بی‌ادبانه", label_ja: "乱暴", hint: "rude, rough speech (てめえ, 〜しろ, うるせえ)", emotion: "angry" },
    { id: "vulgar", label_fa: "خیلی بی‌ادب / فحش‌دار", label_ja: "下品・罵倒", hint: "openly insulting, swearing, crude (クソ, ふざけんな, ぶっ殺すぞ); every word in full", emotion: "angry" },
    { id: "literary", label_fa: "ادبی / نوشتاری", label_ja: "文語・書き言葉", hint: "bookish written style (である調, literary vocabulary)", emotion: "neutral" },
  ],
  fa: [
    { id: "rasmi", label_fa: "رسمی", label_ja: "フォーマル", hint: "formal, polite spoken Persian (شما, honorific verbs: بفرمایید, تشریف)", emotion: "neutral" },
    { id: "mohavere", label_fa: "محاوره", label_ja: "口語（話し言葉）", hint: "everyday colloquial Tehrani speech as typed (می‌خوام, نمی‌دونم)", emotion: "neutral" },
    { id: "ketabi", label_fa: "کتابی", label_ja: "書き言葉", hint: "standard written/bookish Persian (می‌خواهم, نمی‌دانم)", emotion: "neutral" },
    { id: "adabi", label_fa: "ادبی", label_ja: "文学的", hint: "literary, poetic Persian (classical vocabulary, imagery)", emotion: "neutral" },
    { id: "lati", label_fa: "لاتی", label_ja: "ラーティー（ごろつき言葉）", hint: "street/tough-guy slang (داش, مشتی, حاجی, یارو), rough", emotion: "neutral" },
    { id: "friendly", label_fa: "گرم و دوستانه", label_ja: "親しみ", hint: "warm, friendly", emotion: "neutral" },
    { id: "romantic", label_fa: "عاشقانه", label_ja: "ロマンチック", hint: "romantic, affectionate (عزیزم, جونم, قربونت برم)", emotion: "neutral" },
    { id: "cold", label_fa: "سرد", label_ja: "冷たい", hint: "cold, distant, curt", emotion: "neutral" },
    { id: "angry", label_fa: "عصبانی", label_ja: "怒り", hint: "angry but not vulgar", emotion: "neutral" },
    { id: "rude", label_fa: "بی‌ادبانه", label_ja: "乱暴", hint: "rude, disrespectful (تو-form, گمشو, خفه شو)", emotion: "neutral" },
    { id: "vulgar", label_fa: "خیلی بی‌ادب / فحش‌دار", label_ja: "下品・罵倒", hint: "openly insulting, swearing, crude street Persian; every word in full", emotion: "neutral" },
  ],
};

// ─────────────────────────────────── text helpers ───────────────────────────────────

const JA_RE = /[\u3040-\u30ff\u3400-\u9fff\uff66-\uff9f]/;
const FA_RE = /[\u0600-\u06ff]/;

export function detectLang(s: string): Lang | null {
  const ja = (s.match(/[\u3040-\u30ff\u3400-\u9fff]/g) ?? []).length;
  const fa = (s.match(/[\u0600-\u06ff]/g) ?? []).length;
  if (!ja && !fa) return null;
  return ja >= fa ? "ja" : "fa";
}

/** 1:1 character fold (same length): Arabic ي ى ك → Persian ی ک, ZWNJ → space. Used to find a span whose only
 * difference is one of these equivalent code points; the offsets stay valid in the original string. */
export function fold(s: string): string {
  return s.replace(/[\u064A\u0649]/g, "\u06CC").replace(/\u0643/g, "\u06A9").replace(/\u200c/g, " ");
}

/** Offset of [span] in [text] at or after [from] (exact, then folded), else anywhere, else -1. */
export function findSpan(text: string, span: string, from = 0): number {
  if (!span) return -1;
  let i = text.indexOf(span, from);
  if (i >= 0) return i;
  const ft = fold(text), fs = fold(span);
  i = ft.indexOf(fs, from);
  if (i >= 0) return i;
  i = text.indexOf(span);
  if (i >= 0) return i;
  return ft.indexOf(fs);
}

const PUNCT = /[\s、。，．,.!?！？「」『』（）()［］\[\]…‥・〜~—\-:：;；"'“”‘’«»،؛؟\u200c]/g;
const squash = (s: string) => fold(s).replace(PUNCT, "");

// ─────────────────────────────────── Finglish check ───────────────────────────────────

// Persian letter → the Latin consonant classes it may be written with in Finglish. "" = may also be silent/vowel.
const FA_CONS: Record<string, string[]> = {
  "ب": ["b"], "پ": ["p"], "ت": ["t"], "ث": ["s"], "ج": ["j"], "چ": ["ch"], "ح": ["h", ""], "خ": ["kh", "x"],
  "د": ["d"], "ذ": ["z"], "ر": ["r"], "ز": ["z"], "ژ": ["zh", "j"], "س": ["s"], "ش": ["sh"], "ص": ["s"],
  "ض": ["z"], "ط": ["t"], "ظ": ["z"], "غ": ["gh", "q"], "ف": ["f"], "ق": ["gh", "q"], "ک": ["k"], "گ": ["g"],
  "ل": ["l"], "م": ["m"], "ن": ["n"], "و": ["v", "w", ""], "ه": ["h", ""], "ی": ["y", ""], "ة": ["t", "h", ""],
  "ا": [""], "آ": [""], "ع": [""], "ء": [""], "أ": [""], "ؤ": ["", "v"], "ئ": ["", "y"], "إ": [""],
};

function finglishUnits(fin: string): string[] {
  const s = fin.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z]/g, "");
  const out: string[] = [];
  for (let i = 0; i < s.length; ) {
    const two = s.slice(i, i + 2);
    if (["kh", "gh", "ch", "sh", "zh"].includes(two)) {
      out.push(two);
      i += 2;
      continue;
    }
    const c = s[i++];
    if ("aeiou".includes(c)) continue;
    out.push(c);
  }
  return out;
}

/**
 * True when the Finglish [fin] could be the Persian word [fa]: its consonants are exactly the word's consonants in
 * order (a doubled consonant may stand for one letter with tashdid; و ی ه ح may be vowels; a final y/e is allowed for
 * the ezafe). Vowels are not checked (Persian script does not write most of them), so this rejects wrong words and
 * invented letters, not a wrong vowel.
 */
export function finglishMatches(fa: string, fin: string): boolean {
  const letters = [...fold(fa).replace(/\s/g, "")].filter((c) => /[\u0600-\u06ff]/.test(c) && !/[\u064B-\u065F\u0670\u0640]/.test(c));
  if (!letters.length) return false;
  if (!/^[A-Za-z'’\-\s\u00C0-\u017F]+$/.test(fin.trim())) return false;
  const units = finglishUnits(fin);
  // DP over (letter index, unit index)
  const memo = new Map<string, boolean>();
  const go = (i: number, j: number): boolean => {
    const k = `${i},${j}`;
    const m = memo.get(k);
    if (m !== undefined) return m;
    let r = false;
    if (i === letters.length) {
      // trailing ezafe «-ye»/«-y», or a doubled last consonant
      r = j === units.length || (j === units.length - 1 && units[j] === "y");
    } else {
      const opts = FA_CONS[letters[i]];
      if (!opts) r = false;
      else {
        for (const o of opts) {
          if (o === "") {
            if (go(i + 1, j)) { r = true; break; }
            continue;
          }
          if (units[j] === o || (o === "x" && units[j] === "x")) {
            if (go(i + 1, j + 1)) { r = true; break; }
            // tashdid: the same consonant written twice
            if (units[j + 1] === o && go(i + 1, j + 2)) { r = true; break; }
          }
        }
        // «-ye» after a vowel-final word, or a glide y between vowels (khaneye, paeiz) — one free y
        if (!r && units[j] === "y" && (opts.includes("") || letters[i] === "ی") && go(i, j + 1) && i > 0) r = true;
      }
    }
    memo.set(k, r);
    return r;
  };
  return go(0, 0);
}

// ─────────────────────────────────── prompts ───────────────────────────────────

const L1_NAME: Record<Lang, string> = { fa: "Persian (Farsi, Iran)", ja: "Japanese" };
const L_NAME: Record<Lang, string> = { fa: "Persian", ja: "Japanese" };

const ORTHO = `ORTHOGRAPHY
- Persian strings: Persian letters ی ک (never Arabic ي ك), ZWNJ where standard (می‌روم، نمی‌دونم، کتاب‌ها), Persian punctuation ، ؛ ؟ «».
- Japanese strings: standard modern Japanese, kanji where natives write kanji, no furigana, 、。「」.
- Inside an explanation, quote words of the other language in their own script (Japanese in Japanese script, Persian in Persian script) — never transliterate Japanese into Persian letters or Persian into kana.
- FINGLISH (Latin spelling of a Persian word) is the standard Iranian chat romanization of how the word is ACTUALLY pronounced in that sentence: a/e/o for the short vowels, aa or â is NOT used (write "a" for آ/ا: salam, ketab, khodahafez), i/u/ey/ow for long vowels and diphthongs, kh gh sh ch zh for خ غ/ق ش چ ژ, an apostrophe only for a real glottal stop (mo'allem), ezafe written "-e" / "-ye" (ketab-e man, khane-ye ma), colloquial forms as spoken (mikham, nemidunam, bia). Never guess: if unsure of the vowels, still write your best reading — the app checks the consonants.`;

/** User style rule (2026-12-27): explanations in plain everyday words, short sentences, no heavy jargon. */
export const PLAIN_WORDS = (learner: Lang) => `PLAIN WORDS — MANDATORY STYLE FOR EVERY EXPLANATION
- Write like a friendly teacher talking to a curious beginner: plain everyday ${L_NAME[learner]} words and SHORT sentences (one idea per sentence, about 15 words or fewer).
- No heavy linguistic jargon. Prefer simple words (${learner === "fa" ? "«کسی که کار را انجام می‌دهد» not «عامل/کنشگر»، «حالت گذشته» not «زمان ماضی استمراری»، «خواهش مؤدبانه» not «کنش گفتاری درخواستی»" : "「動作をする人」not「動作主」、「ていねいなお願い」not「依頼の発話行為」"}).
- When a grammar term really helps (e.g. ${learner === "fa" ? "«کسره‌ی اضافه»، «کِیگو»، «فعل سببی»" : "「エザーフェ」「敬語」「使役」"}), give it ONCE with a short plain explanation in brackets, e.g. ${learner === "fa" ? "«فعل سببی (یعنی کسی را وادار به کاری کردن)»" : "「使役（だれかに何かをさせる形）」"}.
- Concrete beats abstract: say who feels what, and how it would sound in real life. No academic tone, no long lists of terms.`;

const SHARED = (learner: Lang) => `The learner's own language is ${L1_NAME[learner]}: EVERY explanation field is written in ${L_NAME[learner]}.

${PLAIN_WORDS(learner)}

${UNCENSORED_RULE}

${MEANING_PRECISION}

GROUNDING — every statement must be about THIS sentence: quote its exact words. Never invent words, meanings, idioms, proverbs, cultural facts, or a "hidden meaning" that the sentence does not support. If something is genuinely ambiguous, say so plainly instead of picking silently.

${ORTHO}`;

export interface LearnInput {
  feature: LearnFeature;
  text: string;
  lang: Lang;
  learner: Lang;
  context?: string;
}

const other = (l: Lang): Lang => (l === "ja" ? "fa" : "ja");

function splitPrompt(i: LearnInput): Prompt {
  const tgt = other(i.lang);
  const system = `You are a ${L_NAME[i.lang]}→${L_NAME[tgt]} translator and teacher building a "split translation" study view: each sentence of SOURCE next to its translation, with every word or phrase linked to its counterpart.

${SHARED(i.learner)}

FIDELITY: translate everything faithfully, same tone and strength (crude stays crude, polite stays polite), nothing added or dropped.

RULES
1. "sentences": cut SOURCE into its sentences, in order. "source" = the sentence copied EXACTLY from SOURCE, character for character (keep its punctuation; no normalization, no corrections). Concatenating every "source" must give SOURCE back (whitespace and line breaks between sentences may be skipped).
2. "translation": the natural ${L_NAME[tgt]} translation of that sentence alone.
3. "align": link EVERY meaningful unit of the source sentence (content words, set phrases, conjugated verb groups with their auxiliaries, and particles/postpositions that carry meaning) to its counterpart in the translation, in source order:
   - "src": copied EXACTLY from "source" (a contiguous substring).
   - "tgt": copied EXACTLY from "translation" (a contiguous substring), or "" when the translation has no counterpart (e.g. a Japanese particle absorbed into Persian word order).
   - "meaning": short meaning of "src" in THIS sentence, in ${L_NAME[i.learner]}.
   - "finglish": the Finglish of the PERSIAN side of this pair (of "src" if the source is Persian, of "tgt" if the translation is Persian), "" if that side is empty.
   Never write a reading of Japanese words (no kana, no romaji): the app computes Japanese readings itself.
4. Units must not overlap inside one sentence.`;
  const user = `${i.context ? `CONTEXT (for disambiguation only, do not translate):\n<<<CONTEXT\n${i.context}\nCONTEXT>>>\n\n` : ""}<<<SOURCE\n${i.text}\nSOURCE>>>

Return ONLY one JSON object:
{"sentences":[{"source":"...","translation":"...","align":[{"src":"...","tgt":"...","meaning":"...","finglish":"..."}]}]}`;
  const schema = {
    type: "OBJECT",
    properties: {
      sentences: {
        type: "ARRAY",
        items: {
          type: "OBJECT",
          properties: {
            source: { type: "STRING" },
            translation: { type: "STRING" },
            align: {
              type: "ARRAY",
              items: { type: "OBJECT", properties: { src: { type: "STRING" }, tgt: { type: "STRING" }, meaning: { type: "STRING" }, finglish: { type: "STRING" } }, required: ["src", "tgt", "meaning", "finglish"] },
            },
          },
          required: ["source", "translation", "align"],
        },
      },
    },
    required: ["sentences"],
  };
  return { system, user, schema };
}

function deepPrompt(i: LearnInput): Prompt {
  const tgt = other(i.lang);
  const speakers = L_NAME[i.lang];
  const learnerSpeakers = L_NAME[i.learner];
  const system = `You are a ${speakers} linguist and cross-cultural teacher. Explain the DEEP MEANING of ONE ${speakers} sentence to a ${learnerSpeakers} speaker.

${SHARED(i.learner)}

FIELDS (all explanations in ${learnerSpeakers}, concise: 1–3 SHORT sentences each in plain everyday words (PLAIN WORDS rule), grounded in the sentence's own words)
- "translation": a faithful natural ${L_NAME[tgt]} translation (same tone and strength).
- "literal": a word-for-word gloss in ${learnerSpeakers} that shows how the sentence is built.
- "why": why a ${speakers} speaker phrases it THIS way (word choice, word order, what is omitted, politeness strategy).
- "feel": the cultural feel — how it lands on a native ear (warm, distant, sarcastic, childish, old-fashioned, crude…).
- "implicature": what is meant but not said (the implied request, refusal, complaint, affection…); "" if nothing beyond the words.
- "register": the register in one short phrase.
- "misreadings": 0–4 places where a ${learnerSpeakers} speaker is LIKELY to misunderstand: "span" = the exact words copied from the sentence, "wrong" = the likely wrong reading, "right" = what it really means here. Only real, sentence-specific traps.
- "culture": 0–3 short cultural facts that this sentence actually depends on ([] if none).`;
  const user = `${i.context ? `CONTEXT (surrounding text, for disambiguation only):\n<<<CONTEXT\n${i.context}\nCONTEXT>>>\n\n` : ""}<<<SENTENCE\n${i.text}\nSENTENCE>>>

Return ONLY one JSON object:
{"translation":"...","literal":"...","why":"...","feel":"...","implicature":"...","register":"...","misreadings":[{"span":"...","wrong":"...","right":"..."}],"culture":["..."]}`;
  const S = { type: "STRING" };
  const schema = {
    type: "OBJECT",
    properties: {
      translation: S, literal: S, why: S, feel: S, implicature: S, register: S,
      misreadings: { type: "ARRAY", items: { type: "OBJECT", properties: { span: S, wrong: S, right: S }, required: ["span", "wrong", "right"] } },
      culture: { type: "ARRAY", items: S },
    },
    required: ["translation", "literal", "why", "feel", "implicature", "register", "misreadings", "culture"],
  };
  return { system, user, schema };
}

function tonePrompt(i: LearnInput): Prompt {
  const out = other(i.learner); // the language being learned
  const regs = TONE_REGISTERS[out];
  const system = `You are a ${L_NAME[out]} speech-style coach ("Tone Lab"). Say the SAME message in many registers of ${L_NAME[out]}, and explain to a ${L_NAME[i.learner]} speaker how each one changes the meaning and the relationship.

${SHARED(i.learner)}

${CRUDE_EXAMPLES}

RULES
- If the given sentence is not ${L_NAME[out]}, first translate it faithfully into natural ${L_NAME[out]} ("base").
- "variants": one entry for EACH register id below, in this order. Keep the same core message and intent (same statement/question/request); only the register changes. You may re-imagine who speaks to whom when a register needs it — say so in "explanation".
- rude and vulgar are REALLY rude and vulgar: real insults and swear words written in full, at the strength a native would use; never softened, masked, or replaced by a description. Never add sexual content that is not in the message; "romantic" is affectionate, not explicit, unless the message itself is explicit.
- "text": the ${L_NAME[out]} sentence in that register. ${out === "fa" ? '"finglish": its Finglish.' : '"finglish": "" (Japanese readings are computed by the app; never write kana or romaji).'}
- "explanation": in ${L_NAME[i.learner]}, who would say it to whom and how it feels (1–2 short sentences, plain words, no jargon).
- "meaning_shift": in ${L_NAME[i.learner]}, what changes in meaning, attitude or relationship compared with "base" (1 short plain sentence).
- "translation": an exact, faithful translation of "text" into ${L_NAME[i.learner]} that carries the SAME tone and nuance (an honorific variant sounds respectful in ${L_NAME[i.learner]}, a humble one sounds humble, a rude one is just as rude with real swear words; never softened, masked or summarised).
- "frequency": honest real-life frequency of that exact phrasing: "very_common", "common" or "rare".

REGISTERS
${regs.map((r) => `- ${r.id}: ${r.hint}`).join("\n")}`;
  const user = `<<<SENTENCE\n${i.text}\nSENTENCE>>>

Return ONLY one JSON object:
{"base":"...","base_finglish":"...","variants":[{"register":"${regs.map((r) => r.id).join("|")}","text":"...","finglish":"...","explanation":"...","meaning_shift":"...","translation":"...","frequency":"very_common|common|rare"}]}`;
  const S = { type: "STRING" };
  const schema = {
    type: "OBJECT",
    properties: {
      base: S, base_finglish: S,
      variants: {
        type: "ARRAY",
        items: {
          type: "OBJECT",
          properties: { register: { type: "STRING", enum: regs.map((r) => r.id) }, text: S, finglish: S, explanation: S, meaning_shift: S, translation: S, frequency: { type: "STRING", enum: ["very_common", "common", "rare"] } },
          required: ["register", "text", "finglish", "explanation", "meaning_shift", "translation", "frequency"],
        },
      },
    },
    required: ["base", "base_finglish", "variants"],
  };
  return { system, user, schema };
}

function dnaPrompt(i: LearnInput): Prompt {
  const ja = i.lang === "ja";
  const system = `You are a ${L_NAME[i.lang]} grammarian. Decompose ONE ${L_NAME[i.lang]} sentence completely ("Sentence DNA") for a ${L_NAME[i.learner]} speaker.

${SHARED(i.learner)}

TOKENS ("tokens") — cover the WHOLE sentence in order, punctuation excluded; concatenating every "surface" must give the sentence without punctuation and spaces.
${ja
    ? `- Japanese: content words, EVERY particle (は が を に で へ と も の か よ ね …), and every auxiliary (ます た ない れる/られる せる/させる たい そう です でしょう …) as its own token. Never merge a particle into the word before it. Compound particles (には, では, ても) may be one token.`
    : `- Persian: every word as written, and split off what is a separate morpheme you explain: the verb prefixes «می»/«ن»/«ب» stay INSIDE the verb token (explain them in "verbs"), but ezafe, pronoun clitics (ـم ـت ـش ـمون ـتون ـشون) and «را/رو» are explained on the token they attach to ("features").`}
- "surface": copied EXACTLY from the sentence. "lemma": dictionary form. "pos": word type in simple words (e.g. ${i.learner === "fa" ? "«اسم»، «فعل»" : "「名詞」「動詞」"}). "role": what it does in this sentence, in plain words (PLAIN WORDS rule; e.g. ${i.learner === "fa" ? "«می‌گوید چه کسی کار را کرده»" : "「だれがしたかを示す」"}). "gloss": its meaning here. All in ${L_NAME[i.learner]} except surface/lemma. Never write Japanese readings (kana/romaji): the app computes them. ${ja ? "" : '"finglish": Finglish of the token as pronounced here.'}
- "features": 0–4 short labels in ${L_NAME[i.learner]} (e.g. ${ja ? "«تأکید»، «موضوع جمله»، «فاعل»" : "«اضافه (کسره)»، «ضمیر متصل اول‌شخص»، «شکل محاوره‌ای از ‹است›»"}).

VERBS ("verbs") — for EVERY verb/predicate: "span" exact from the sentence, "lemma", "stem", "chain": ordered steps [{"form": exact piece, "function": what it adds, in plain words (e.g. ${i.learner === "fa" ? "«منفی می‌کند»، «یعنی گذشته»" : "「否定にする」「過去を表す」"})}], "auxiliaries": auxiliary verbs/helpers used, "summary": one short plain sentence.
${ja ? "  e.g. 食べさせられなかった → 食べ (stem) + させ (causative) + られ (passive) + なかっ (negative past stem) + た (past)." : "  e.g. نمی‌خوردمش → ن (negation) + می (continuous) + خورد (past stem) + م (1sg) + ـش (object clitic «it»)."}
${ja ? "" : `PERSIAN ("persian"): "ezafe": [{"span","note"}] every ezafe link; "clitics": [{"span","note"}]; "colloquial": [{"span","standard"}] each colloquial form with its written standard (می‌خوام → می‌خواهم, رو → را); [] where none.`}

SENTENCE LEVEL (in ${L_NAME[i.learner]}, short plain sentences, no jargon): "implied_subject" (who does it, if omitted; "" if explicit), "implied_object", "irony" (irony / کنایه / sarcasm, "" if none), "emotion" (the speaker's emotion), "hidden_meaning" ("" if none), "register".

TREE ("tree") — a constituency tree of the sentence: nodes {"id": "n1"…, "parent": parent id or "" for the root, "label": phrase label in ${L_NAME[i.learner]} (e.g. ${ja ? "«جمله»، «گروه فعلی»، «موضوع + は»" : "«جمله»، «گروه اسمی (فاعل)»، «گروه فعلی»"}), "span": exact substring of the sentence}. One root; children inside their parent's span; leaves are tokens or short phrases. 5–25 nodes.`;
  const user = `${i.context ? `CONTEXT (for disambiguation only):\n<<<CONTEXT\n${i.context}\nCONTEXT>>>\n\n` : ""}<<<SENTENCE\n${i.text}\nSENTENCE>>>

Return ONLY one JSON object:
{"translation":"<faithful translation into ${L_NAME[other(i.lang)]}>","tokens":[{"surface":"...","lemma":"...","pos":"...","role":"...","gloss":"...","finglish":"...","features":["..."]}],"verbs":[{"span":"...","lemma":"...","stem":"...","chain":[{"form":"...","function":"..."}],"auxiliaries":["..."],"summary":"..."}],${ja ? "" : '"persian":{"ezafe":[{"span":"...","note":"..."}],"clitics":[{"span":"...","note":"..."}],"colloquial":[{"span":"...","standard":"..."}]},'}"implied_subject":"","implied_object":"","irony":"","emotion":"","hidden_meaning":"","register":"","tree":[{"id":"n1","parent":"","label":"...","span":"..."}]}`;
  const S = { type: "STRING" };
  const spanNote = { type: "ARRAY", items: { type: "OBJECT", properties: { span: S, note: S }, required: ["span", "note"] } };
  const props: Record<string, unknown> = {
    translation: S,
    tokens: {
      type: "ARRAY",
      items: { type: "OBJECT", properties: { surface: S, lemma: S, pos: S, role: S, gloss: S, finglish: S, features: { type: "ARRAY", items: S } }, required: ["surface", "lemma", "pos", "role", "gloss"] },
    },
    verbs: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: { span: S, lemma: S, stem: S, chain: { type: "ARRAY", items: { type: "OBJECT", properties: { form: S, function: S }, required: ["form", "function"] } }, auxiliaries: { type: "ARRAY", items: S }, summary: S },
        required: ["span", "lemma", "stem", "chain", "auxiliaries", "summary"],
      },
    },
    implied_subject: S, implied_object: S, irony: S, emotion: S, hidden_meaning: S, register: S,
    tree: { type: "ARRAY", items: { type: "OBJECT", properties: { id: S, parent: S, label: S, span: S }, required: ["id", "parent", "label", "span"] } },
  };
  const req = ["translation", "tokens", "verbs", "implied_subject", "implied_object", "irony", "emotion", "hidden_meaning", "register", "tree"];
  if (!ja) {
    props.persian = {
      type: "OBJECT",
      properties: { ezafe: spanNote, clitics: spanNote, colloquial: { type: "ARRAY", items: { type: "OBJECT", properties: { span: S, standard: S }, required: ["span", "standard"] } } },
      required: ["ezafe", "clitics", "colloquial"],
    };
    req.push("persian");
  }
  return { system, user, schema: { type: "OBJECT", properties: props, required: req } };
}

function finglishPrompt(i: LearnInput): Prompt {
  const system = `You write, for every Persian word of a text, (1) its Finglish (the standard Iranian Latin romanization) exactly as it is pronounced in this text (colloquial words as spoken, ezafe as "-e"/"-ye"), and (2) the SAME word fully vocalized with Arabic-script diacritics (اِعراب / حرکت‌گذاری) so a learner can read it aloud.

VOCALIZATION RULES
- "vocalized" = the word with EXACTLY the same letters in the same order (never add, drop, or change a letter, never change ZWNJ), plus diacritics: fatha َ (a), kasra ِ (e), damma ُ (o), sukun ْ (no vowel, optional), tashdid ّ (doubled consonant), tanvin ً only where Persian really uses it (e.g. حتماً). The ezafe of this sentence is a kasra on the last letter (or written ی as already in the text).
- The vowels you mark must agree with your Finglish for the same word.
- "certain": true only when the pronunciation of this word in THIS sentence is unambiguous for a native speaker. If the word can be read in two ways that change its meaning or form (e.g. کرد kard/kord, مهر mehr/mohr, سر sar/ser) and the sentence does not decide it, set "certain": false — never guess.

${UNCENSORED_RULE}

${ORTHO}`;
  const user = `<<<TEXT\n${i.text}\nTEXT>>>

For EVERY Persian word of TEXT in order (punctuation excluded; a word joined by ZWNJ such as می‌خوام is ONE word), give {"fa": the word copied exactly, "finglish": its Finglish, "vocalized": the word with diacritics, "certain": true|false}.
Return ONLY one JSON object: {"words":[{"fa":"...","finglish":"...","vocalized":"...","certain":true}]}`;
  const schema = {
    type: "OBJECT",
    properties: {
      words: {
        type: "ARRAY",
        items: { type: "OBJECT", properties: { fa: { type: "STRING" }, finglish: { type: "STRING" }, vocalized: { type: "STRING" }, certain: { type: "BOOLEAN" } }, required: ["fa", "finglish", "vocalized", "certain"] },
      },
    },
    required: ["words"],
  };
  return { system, user, schema };
}

export function buildLearnPrompt(i: LearnInput): Prompt {
  switch (i.feature) {
    case "split": return splitPrompt(i);
    case "deep": return deepPrompt(i);
    case "tone": return tonePrompt(i);
    case "dna": return dnaPrompt(i);
    case "finglish": return finglishPrompt(i);
  }
}

// ─────────────────────────────────── parsers / validators ───────────────────────────────────

const faStr = (v: unknown, persian: boolean) => (persian ? normalizePersian(asString(v)) : asString(v)).trim();
/** Finglish kept only when its consonants match the Persian word (else null — never shown wrong). */
function checkedFinglish(fa: string, fin: unknown): string | null {
  const f = asString(fin).trim();
  if (!f || !fa.trim() || !FA_RE.test(fa)) return null;
  return finglishMatches(fa, f) ? f : null;
}

export function parseSplit(i: LearnInput, text: string) {
  const j = parseModelJson(text);
  if (!j) return undefined;
  const tgt = other(i.lang);
  const out: any[] = [];
  let cursor = 0;
  let dropped = 0;
  let missing = false;
  for (const s of asArray(j.sentences)) {
    const source = asString((s as any)?.source);
    if (!source.trim()) continue;
    const at = findSpan(i.text, source.trim(), cursor);
    if (at < 0 || at < cursor) {
      missing = true;
      continue;
    }
    const trimmed = source.trim();
    const start = at, end = at + trimmed.length;
    if (i.text.slice(cursor, start).replace(PUNCT, "") !== "") missing = true;
    cursor = end;
    const srcSentence = i.text.slice(start, end);
    const translation = faStr((s as any)?.translation, tgt === "fa");
    if (!translation) {
      missing = true;
      continue;
    }
    const align: any[] = [];
    let sc = 0;
    const used: [number, number][] = [];
    for (const a of asArray((s as any)?.align)) {
      const src = asString((a as any)?.src).trim();
      let tg = faStr((a as any)?.tgt, tgt === "fa");
      if (!src) { dropped++; continue; }
      const si = findSpan(srcSentence, src, sc);
      if (si < 0) { dropped++; continue; }
      const se = si + src.length;
      if (used.some(([a0, b0]) => si < b0 && se > a0)) { dropped++; continue; }
      used.push([si, se]);
      sc = se;
      let ti = -1, te = -1;
      if (tg) {
        ti = findSpan(translation, tg);
        if (ti < 0) tg = ""; // counterpart not in the translation: keep the source word, no link
        else te = ti + tg.length;
      }
      const faSide = i.lang === "fa" ? srcSentence.slice(si, se) : tg;
      align.push({
        src: srcSentence.slice(si, se),
        s: [si, se],
        tgt: tg,
        t: ti >= 0 ? [ti, te] : null,
        meaning: faStr((a as any)?.meaning, i.learner === "fa"),
        finglish: faSide ? checkedFinglish(faSide, (a as any)?.finglish) : null,
      });
    }
    align.sort((a, b) => a.s[0] - b.s[0]);
    out.push({ source: srcSentence, start, end, translation, align });
  }
  if (!out.length) return undefined;
  if (i.text.slice(cursor).replace(PUNCT, "") !== "") missing = true;
  return { sentences: out, dropped_alignments: dropped, coverage_complete: !missing };
}

export function parseDeep(i: LearnInput, text: string) {
  const j = parseModelJson(text);
  if (!j) return undefined;
  const ex = i.learner === "fa";
  const why = faStr(j.why, ex);
  if (!why) return undefined;
  let dropped = 0;
  const misreadings = asArray(j.misreadings)
    .map((m: any) => ({ span: asString(m?.span).trim(), wrong: faStr(m?.wrong, ex), right: faStr(m?.right, ex) }))
    .filter((m) => {
      const ok = m.span && m.wrong && m.right && findSpan(i.text, m.span) >= 0;
      if (!ok) dropped++;
      return ok;
    });
  const body = {
    translation: faStr(j.translation, other(i.lang) === "fa"),
    literal: faStr(j.literal, ex),
    why,
    feel: faStr(j.feel, ex),
    implicature: faStr(j.implicature, ex),
    register: faStr(j.register, ex),
    misreadings,
    culture: asStringArray(j.culture).map((c) => (ex ? normalizePersian(c) : c).trim()).filter(Boolean).slice(0, 3),
    dropped_spans: dropped,
  };
  // the field name says which language the explanation is in (deep_meaning_fa for Persian speakers, _ja for Japanese)
  return { [ex ? "deep_meaning_fa" : "deep_meaning_ja"]: body };
}

export function parseTone(i: LearnInput, text: string) {
  const j = parseModelJson(text);
  if (!j) return undefined;
  const out = other(i.learner);
  const regs = TONE_REGISTERS[out];
  const ex = i.learner === "fa";
  const byId = new Map<string, any>();
  for (const v of asArray(j.variants)) {
    const reg = asString((v as any)?.register);
    const r = regs.find((x) => x.id === reg);
    if (!r || byId.has(reg)) continue;
    const t = faStr((v as any)?.text, out === "fa");
    if (!t || !(out === "ja" ? JA_RE.test(t) : FA_RE.test(t))) continue;
    if (newMasks(i.text, t).length) continue; // a masked (censored) variant is never shown
    byId.set(reg, {
      register: reg,
      label_fa: r.label_fa,
      label_ja: r.label_ja,
      emotion: r.emotion,
      text: t,
      finglish: out === "fa" ? checkedFinglish(t, (v as any)?.finglish) : null,
      explanation: faStr((v as any)?.explanation, ex),
      meaning_shift: faStr((v as any)?.meaning_shift, ex),
      translation: faStr((v as any)?.translation, ex),
      frequency: ["very_common", "common", "rare"].includes(asString((v as any)?.frequency)) ? asString((v as any)?.frequency) : "rare",
    });
  }
  const variants = regs.map((r) => byId.get(r.id)).filter(Boolean);
  if (variants.length < Math.min(6, regs.length)) return undefined; // too few registers: another model tries
  const base = faStr(j.base, out === "fa") || i.text;
  return { lang: out, base, base_finglish: out === "fa" ? checkedFinglish(base, j.base_finglish) : null, variants, missing: regs.filter((r) => !byId.has(r.id)).map((r) => r.id) };
}

export function parseDna(i: LearnInput, text: string) {
  const j = parseModelJson(text);
  if (!j) return undefined;
  const ex = i.learner === "fa";
  const S = i.text;
  let cursor = 0;
  let dropped = 0;
  const tokens: any[] = [];
  for (const t of asArray(j.tokens)) {
    const surface = asString((t as any)?.surface).trim();
    if (!surface || surface.replace(PUNCT, "") === "") continue;
    const at = findSpan(S, surface, cursor);
    if (at < 0 || at < cursor) { dropped++; continue; }
    cursor = at + surface.length;
    tokens.push({
      surface: S.slice(at, at + surface.length),
      s: [at, at + surface.length],
      lemma: asString((t as any)?.lemma).trim(),
      pos: faStr((t as any)?.pos, ex),
      role: faStr((t as any)?.role, ex),
      gloss: faStr((t as any)?.gloss, ex),
      finglish: i.lang === "fa" ? checkedFinglish(surface, (t as any)?.finglish) : null,
      features: asStringArray((t as any)?.features).map((f) => (ex ? normalizePersian(f) : f).trim()).filter(Boolean).slice(0, 4),
    });
  }
  if (!tokens.length) return undefined;
  const complete = tokens.map((t) => t.surface).join("").replace(PUNCT, "") === squash(S) || squash(tokens.map((t) => t.surface).join("")) === squash(S);
  const verbs = asArray(j.verbs)
    .map((v: any) => {
      const span = asString(v?.span).trim();
      const at = findSpan(S, span);
      if (!span || at < 0) { dropped++; return null; }
      return {
        span: S.slice(at, at + span.length),
        s: [at, at + span.length],
        lemma: asString(v?.lemma).trim(),
        stem: asString(v?.stem).trim(),
        chain: asArray(v?.chain).map((c: any) => ({ form: asString(c?.form).trim(), function: faStr(c?.function, ex) })).filter((c) => c.form && c.function),
        auxiliaries: asStringArray(v?.auxiliaries).map((a) => a.trim()).filter(Boolean),
        summary: faStr(v?.summary, ex),
      };
    })
    .filter((v): v is NonNullable<typeof v> => v !== null);
  const spanNotes = (arr: unknown, key: "note" | "standard") =>
    asArray(arr)
      .map((x: any) => ({ span: asString(x?.span).trim(), [key]: faStr(x?.[key], key === "standard" ? true : ex) }))
      .filter((x: any) => {
        const ok = x.span && x[key] && findSpan(S, x.span) >= 0;
        if (!ok) dropped++;
        return ok;
      });
  const persian = i.lang === "fa" && j.persian && typeof j.persian === "object"
    ? { ezafe: spanNotes((j.persian as any).ezafe, "note"), clitics: spanNotes((j.persian as any).clitics, "note"), colloquial: spanNotes((j.persian as any).colloquial, "standard") }
    : null;
  // tree: valid ids, one root, every parent exists, no cycles, spans exact
  const raw = asArray(j.tree).map((n: any) => ({ id: asString(n?.id).trim(), parent: asString(n?.parent).trim(), label: faStr(n?.label, ex), span: asString(n?.span).trim() }));
  const ids = new Set<string>();
  const nodes = raw.filter((n) => {
    const ok = n.id && !ids.has(n.id) && n.label && n.span && findSpan(S, n.span) >= 0;
    if (ok) ids.add(n.id);
    else dropped++;
    return ok;
  });
  let roots = nodes.filter((n) => !n.parent || !ids.has(n.parent));
  if (roots.length > 1) {
    // several roots: hang them under a synthetic whole-sentence root (honest: label says so)
    const root = { id: "root", parent: "", label: ex ? "جمله" : "文", span: S.trim() };
    for (const r of roots) r.parent = "root";
    nodes.unshift(root);
    roots = [root];
  } else for (const r of roots) r.parent = "";
  const parentOf = new Map(nodes.map((n) => [n.id, n.parent]));
  const acyclic = nodes.every((n) => {
    const seen = new Set<string>();
    let p: string | undefined = n.id;
    while (p) {
      if (seen.has(p)) return false;
      seen.add(p);
      p = parentOf.get(p) || undefined;
    }
    return true;
  });
  return {
    translation: faStr(j.translation, other(i.lang) === "fa"),
    tokens,
    tokens_complete: complete,
    verbs,
    persian,
    implied_subject: faStr(j.implied_subject, ex),
    implied_object: faStr(j.implied_object, ex),
    irony: faStr(j.irony, ex),
    emotion: faStr(j.emotion, ex),
    hidden_meaning: faStr(j.hidden_meaning, ex),
    register: faStr(j.register, ex),
    tree: acyclic && nodes.length ? nodes : [],
    dropped_spans: dropped,
  };
}

const HARAKAT = /[\u064B-\u0652\u0670]/g;

/** The Persian word without diacritics (and without tatweel), Arabic yeh/kaf folded — for the "same letters" check. */
export function stripHarakat(s: string): string {
  return fold(s).replace(HARAKAT, "").replace(/\u0640/g, "").replace(/ /g, "\u200c");
}

/**
 * Vocalization accepted only when (1) its letters are exactly the word's letters, and (2) the short vowels it marks
 * appear, in the same order, among the vowels of the checked Finglish (fatha → a, kasra → e/i, damma → o/u; a tashdid
 * needs a doubled consonant in the Finglish). Anything else is treated as uncertain and not shown.
 */
export function vocalizationMatches(word: string, vocalized: string, finglish: string | null): boolean {
  if (!vocalized || !finglish) return false;
  if (stripHarakat(vocalized) !== stripHarakat(word)) return false;
  // tashdid needs a doubled consonant in the Finglish
  if (vocalized.includes("\u0651") && !/([b-df-hj-np-tv-z])\1/i.test(finglish.replace(/[^a-z]/gi, ""))) return false;
  // vowel tokens predicted by the vocalized word, in order: [allowed first letters of the Finglish vowel run, required]
  const toks: [string, boolean][] = [];
  const chars = [...fold(vocalized)];
  for (let k = 0; k < chars.length; k++) {
    const c = chars[k];
    const markedNext = /[\u064E-\u0650]/.test(chars[k + 1] ?? "") || (chars[k + 1] === "\u0651" && /[\u064E-\u0650]/.test(chars[k + 2] ?? ""));
    if (c === "\u064E") toks.push(["a", true]);
    else if (c === "\u0650") toks.push(["ei", true]);
    else if (c === "\u064F") toks.push(["ou", true]);
    else if (c === "\u064B") toks.push(["a", true]);
    else if (c === "آ") toks.push(["a", true]);
    else if (c === "ا") toks.push(k === 0 || chars[k - 1] === " " ? ["aeiou", false] : ["a", true]);
    else if (c === "و" && !markedNext) toks.push(["ou", false]);
    else if (c === "ی" && !markedNext) toks.push(["ie", false]);
    else if (c === "ه" && k === chars.length - 1) toks.push(["ea", false]);
  }
  const runs = finglish.toLowerCase().match(/[aeiou]+/g) ?? [];
  // DP: every required token matches its own run in order; runs may stay unmatched (vowels the marks leave out)
  const memo = new Map<string, boolean>();
  const go = (t: number, r: number): boolean => {
    if (t === toks.length) return true;
    const key = `${t},${r}`;
    const m = memo.get(key);
    if (m !== undefined) return m;
    const [ok, req] = toks[t];
    let res = !req && go(t + 1, r);
    for (let x = r; !res && x < runs.length; x++) if (ok.includes(runs[x][0]) && go(t + 1, x + 1)) res = true;
    memo.set(key, res);
    return res;
  };
  return go(0, 0);
}

export function parseFinglish(i: LearnInput, text: string) {
  const j = parseModelJson(text);
  if (!j) return undefined;
  let cursor = 0;
  const words: { fa: string; s: [number, number]; finglish: string | null; vocalized: string | null; uncertain: boolean }[] = [];
  for (const w of asArray(j.words)) {
    const fa = asString((w as any)?.fa).trim();
    if (!fa || !FA_RE.test(fa)) continue;
    const at = findSpan(i.text, fa, cursor);
    if (at < 0 || at < cursor) continue;
    cursor = at + fa.length;
    const orig = i.text.slice(at, at + fa.length);
    const fin = checkedFinglish(fa, (w as any)?.finglish);
    const voc = asString((w as any)?.vocalized).trim();
    const certain = (w as any)?.certain === true;
    const ok = certain && vocalizationMatches(orig, voc, fin);
    words.push({ fa: orig, s: [at, at + fa.length], finglish: fin, vocalized: ok ? voc : null, uncertain: !ok });
  }
  if (!words.length) return undefined;
  return { words, rejected: words.filter((w) => w.finglish === null).length, uncertain: words.filter((w) => w.uncertain).length };
}

export function parseLearn(i: LearnInput, text: string): Record<string, unknown> | undefined {
  switch (i.feature) {
    case "split": return parseSplit(i, text);
    case "deep": return parseDeep(i, text);
    case "tone": return parseTone(i, text);
    case "dna": return parseDna(i, text);
    case "finglish": return parseFinglish(i, text);
  }
}

// ─────────────────────────────────── handler ───────────────────────────────────

export function validateLearn(body: Record<string, unknown>): LearnInput | { error: string; fa: string } {
  const feature = asString(body.feature) as LearnFeature;
  if (!LEARN_FEATURES.includes(feature)) return { error: "unknown feature", fa: "ابزار ناشناخته است." };
  const text = typeof body.text === "string" ? body.text.replace(/\r\n/g, "\n").trim() : "";
  if (!text) return { error: "text required", fa: "متن خالی است." };
  if (text.length > LEARN_LIMITS[feature]) return { error: "text too long", fa: `این ابزار حداکثر ${LEARN_LIMITS[feature]} نویسه می‌پذیرد.` };
  const det = detectLang(text);
  const lang = (body.lang === "ja" || body.lang === "fa" ? body.lang : det) as Lang | null;
  if (!lang) return { error: "no Japanese or Persian text", fa: "متن ژاپنی یا فارسی پیدا نشد." };
  if (feature === "finglish" && lang !== "fa") return { error: "finglish needs Persian", fa: "فینگلیش فقط برای متن فارسی است." };
  const learner = (body.learner === "ja" || body.learner === "fa" ? body.learner : "fa") as Lang;
  const context = typeof body.context === "string" && body.context.trim() ? body.context.slice(0, 1500) : undefined;
  return { feature, text, lang, learner, context };
}

export async function learnCacheKey(i: LearnInput): Promise<string> {
  return `learn:${LEARN_VERSION}:${i.feature}:${await sha256Hex(`${i.lang}|${i.learner}|${i.text}|${i.context ?? ""}`)}`;
}

export async function handleLearn(body: Record<string, unknown>, router: Router, requestId: string, kv?: KVLike): Promise<Result> {
  const v = validateLearn(body);
  if ("error" in v) {
    const e = makeError("bad_request", v.error);
    e.message_fa = v.fa;
    return { status: 400, body: errorBody(e, requestId) };
  }
  const key = await learnCacheKey(v);
  if (kv) {
    try {
      const hit = await kv.get(key);
      if (hit) return { status: 200, body: { ...JSON.parse(hit), request_id: requestId, cached: true } };
    } catch {
      /* cache miss */
    }
  }
  try {
    const r = await router.run(buildLearnPrompt(v), (t) => parseLearn(v, t), { timeoutMs: v.feature === "split" ? LIMITS.translateTimeoutMs : LIMITS.smallTimeoutMs * 2 });
    const out = { feature: v.feature, lang: v.lang, learner: v.learner, ...r.value, provider: { id: "gemini", model: r.model.id }, version: LEARN_VERSION };
    if (kv) {
      try {
        await kv.put(key, JSON.stringify(out), { expirationTtl: LIMITS.cacheTtlSec });
      } catch {
        /* KV write limit: answer anyway */
      }
    }
    return { status: 200, body: { ...out, request_id: requestId, router_events: router.events, cached: false } };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    return { status: KINDS[err.kind].http || 502, body: errorBody(err, requestId) };
  }
}

