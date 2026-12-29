// POST /v1/assistant — «هوش مصنوعی» / 「AI」: a helper for the app's whole field, even where the app has no content:
// Japanese and Persian language at any level (dialects, writing, history of words), translation of any text,
// literature/poetry, the language of anime/manga/lyrics, culture, etiquette, history and society of Japan and Iran,
// travel/living/studying/working there, laws, exams (JLPT …), and how to use the app. Only clearly unrelated
// questions (general coding, maths homework, weather, other countries with no Japan/Iran/language link) get a
// short, fixed, polite refusal in the side's language.
//
//   in:  { message, side: "fa"|"ja" (the user's side = answer language),
//          history?: [{ role: "user"|"ai", text }]   (recent turns, oldest first; ≤ ASSISTANT_LIMITS.maxTurns),
//          summary?: string                          (rolling memory of older turns, made earlier by this endpoint),
//          summary_update?: { previous, turns: [{ role, text }] }  (older turns to fold into a new summary),
//          context?: { kind: "dictionary"|"slang"|"kinaye"|"proverb"|"law"|"recipe"|"other", title, text } }  (item opened
//          from a dictionary entry / slang detail / laws detail / cooking recipe),
//          age_group?: "u14"|"14-17"|"18+" }  (the course's age gate on that side; absent = not asked yet → as before)
//   out: { reply, off_topic, refused?: "slur", words: [{ text, reading? }], readings_source: "ai", summary?,
//          side, ai: true, label, label_fa, label_ja, cached, provider }
//
// Japanese in a reply carries furigana as 漢字《かな》 so the app draws it with RubyLabel. Those readings come from
// the model: they are labelled AI and the app cross-checks them against its own dictionary (never shown as verified).
// No censorship within scope (slang, swear words, sexual vocabulary explained plainly), with two product exceptions:
// ethnic/religious slurs are not explained, and there are no step-by-step drug/tobacco use instructions or doses.
// Text model only (the router's Gemini/Gemma text cascade), never TTS. KV cache under asst:* (never cfg:*).
// When every model is out of today's free quota: 429 with reset_at and an honest message (never "unlimited").
import { LIMITS } from "./config";
import type { KVLike } from "./env";
import { errorBody, KINDS, makeError } from "./errors";
import { asArray, asString, parseModelJson } from "./jsonparse";
import { normalizePersian } from "./persian";
import type { Prompt } from "./providers/types";
import { Router, RouterError } from "./router";
import { kvWritesToday, recordKvWrite } from "./stats";
import type { Result } from "./translate";
import { UNCENSORED_RULE } from "./uncensored";
import { nextPacificMidnight, sha256Hex } from "./util";

export const ASSISTANT_VERSION = "a4"; // a2: wider scope (the whole field of the app); a3: cooking named + recipe context;
// a4: warmer friendly tone, quick replies, "quiz me" mode (one structured question), allow-listed app actions
export const ASSISTANT_CACHE_PREFIX = "asst:";
export const ASSISTANT_LIMITS = {
  maxMessageChars: 1500,
  maxTurns: 10, // recent turns sent as context
  maxTurnChars: 1200,
  maxSummaryChars: 3000,
  summaryTargetChars: 1200,
  maxFoldTurns: 24,
  maxContextChars: 1500,
  maxWords: 12,
  cacheTtlSec: 7 * 24 * 3600,
  maxOutputTokens: 2048,
  maxQuickReplies: 4,
  maxQuickReplyChars: 60,
  maxActions: 3,
  maxQuizChoices: 4,
} as const;

/** App settings the model may OFFER to change. The app shows each as a button the user must tap, checks it against
 *  its own copy of this list again, and never changes anything else (no server address, no token, no age gate). */
export const THEME_IDS = ["crimson_noir", "miku", "trans", "komi", "yuno", "sunny", "autumn", "santoor", "manga", "yakumo", "rainbow", "zurkhaneh", "vangogh", "davinci", "ocean", "sage", "lavender", "sand"] as const;
export const NOTIFY_SECTIONS = ["daily", "course", "words", "academy", "slang", "proverbs", "cooking", "ency", "conversation"] as const;
export const OPEN_ROUTES = ["settings", "voice", "packs", "notifications", "academy", "ency", "course", "dictionary", "conversation"] as const;
export const ACTION_RULES: Record<string, (v: string) => boolean> = {
  theme: (v) => (THEME_IDS as readonly string[]).includes(v),
  dark: (v) => v === "on" || v === "off",
  voice_gender: (v) => v === "male" || v === "female",
  voice_speed: (v) => ["0.5", "0.75", "1", "1.25", "1.5"].includes(v),
  voice_autoplay: (v) => v === "on" || v === "off",
  voice_repeat: (v) => v === "on" || v === "off",
  notify: (v) => { const [sec, onoff] = v.split(":"); return (NOTIFY_SECTIONS as readonly string[]).includes(sec) && (onoff === "on" || onoff === "off"); },
  server_check: (v) => v === "now",
  open: (v) => (OPEN_ROUTES as readonly string[]).includes(v),
};
export interface AppAction { type: string; value: string }
/** Keeps only allow-listed actions with a valid value (each type once). */
export function filterActions(v: unknown): AppAction[] {
  const out: AppAction[] = [];
  const seen = new Set<string>();
  for (const a of asArray(v)) {
    if (!a || typeof a !== "object") continue;
    const type = asString((a as Record<string, unknown>).type).trim();
    const value = asString((a as Record<string, unknown>).value).trim();
    const rule = ACTION_RULES[type];
    if (!rule || !rule(value) || seen.has(type)) continue;
    seen.add(type);
    out.push({ type, value });
    if (out.length >= ASSISTANT_LIMITS.maxActions) break;
  }
  return out;
}

type Side = "fa" | "ja";
export type Role = "user" | "ai";
export interface Turn {
  role: Role;
  text: string;
}
export type ContextKind = "dictionary" | "slang" | "kinaye" | "proverb" | "law" | "recipe" | "other";
/** The course age gate (app: CourseAge.apiValue). u14 = health/science wording only; 14-17 = everyday sensitive language
 *  without explicit sexual slang or adult jokes; 18+ = the full uncensored rule. */
export type AgeGroup = "u14" | "14-17" | "18+";
const AGE_GROUPS: Record<string, AgeGroup> = { u14: "u14", "<14": "u14", "14-17": "14-17", "18+": "18+", adult: "18+" };

export interface AssistantInput {
  age_group?: AgeGroup;
  message: string;
  side: Side;
  history: Turn[];
  summary: string;
  summary_update?: { previous: string; turns: Turn[] };
  context?: { kind: ContextKind; title: string; text: string };
  /** "quiz" = "quiz me": answer with ONE structured multiple-choice question (topic from the message/memory). */
  mode?: "quiz";
}

export const ASSISTANT_LABEL = {
  fa: "پاسخ هوش مصنوعی — ممکن است اشتباه باشد",
  ja: "AIの回答（まちがいの可能性あり）",
} as const;

/** Fixed refusal for an off-topic question (the model only decides THAT it is off topic). */
export const OFF_TOPIC_REPLY = {
  fa: "ببخشید، این سؤال به ژاپن، ایران یا زبان ژاپنی و فارسی ربطی ندارد. درباره‌ی هر چیزی از این‌ها بپرسید: زبان و ترجمه، ادبیات و شعر، زبان انیمه و آهنگ‌ها، فرهنگ و تاریخ، سفر و زندگی و درس و کار در ژاپن یا ایران، قانون‌ها، آزمون‌هایی مثل JLPT، و طرز کار با برنامه.",
  ja: "ごめんなさい、この質問《しつもん》は日本・イラン・日本語《にほんご》・ペルシア語《ご》と関係《かんけい》がないので答《こた》えられません。ことばと翻訳《ほんやく》、文学《ぶんがく》や詩《し》、アニメや歌《うた》のことば、文化《ぶんか》と歴史《れきし》、日本やイランでの旅行《りょこう》・生活《せいかつ》・留学《りゅうがく》・仕事《しごと》、法律《ほうりつ》、JLPTなどの試験《しけん》、アプリの使い方なら聞いてください。",
} as const;

export const SLUR_REPLY = {
  fa: "این کلمه توهین قومی یا مذهبی است و توضیحش نمی‌دهم. درباره‌ی هر کلمه‌ی دیگری، حتی فحش و کلمه‌های بی‌ادبی، می‌توانم ساده توضیح بدهم.",
  ja: "この言葉《ことば》は民族《みんぞく》や宗教《しゅうきょう》への差別語《さべつご》なので説明《せつめい》しません。ほかの言葉《ことば》なら、悪口《わるくち》や下品《げひん》な言葉《ことば》でもそのまま説明《せつめい》します。",
} as const;

/** Honest quota messages (the app shows them as they are). */
export const QUOTA_MESSAGE = {
  fa: "سهمیه‌ی امروز هوش مصنوعی تمام شد",
  ja: "今日のAI利用上限に達しました",
} as const;

const JA_RE = /[\u3040-\u30ff\u3400-\u9fff]/;
const FA_RE = /[\u0600-\u06ff]/;
const KANA_RE = /^[\u3040-\u309f\u30a0-\u30ff\u30fc・\s]+$/;
const KINDS_CTX: ContextKind[] = ["dictionary", "slang", "kinaye", "proverb", "law", "recipe", "other"];

function turnsOf(v: unknown, max: number): Turn[] {
  const out: Turn[] = [];
  for (const t of asArray(v)) {
    if (!t || typeof t !== "object") continue;
    const o = t as Record<string, unknown>;
    const role: Role = o.role === "ai" || o.role === "assistant" || o.role === "model" ? "ai" : "user";
    const text = asString(o.text).replace(/\s+$/g, "").trim().slice(0, ASSISTANT_LIMITS.maxTurnChars);
    if (text) out.push({ role, text });
  }
  return out.slice(-max);
}

export function validateAssistant(b: Record<string, unknown>): AssistantInput | { error: string; fa: string } {
  const message = asString(b.message).trim();
  if (!message) return { error: "message required", fa: "پیام خالی است." };
  if (message.length > ASSISTANT_LIMITS.maxMessageChars) return { error: "message too long", fa: `پیام حداکثر ${ASSISTANT_LIMITS.maxMessageChars} نویسه است.` };
  if (b.side !== undefined && b.side !== "fa" && b.side !== "ja") return { error: "side must be fa or ja", fa: "side باید fa یا ja باشد." };
  const side: Side = b.side === "ja" ? "ja" : "fa";
  const history = turnsOf(b.history, ASSISTANT_LIMITS.maxTurns);
  const summary = asString(b.summary).trim().slice(-ASSISTANT_LIMITS.maxSummaryChars);
  const su = b.summary_update && typeof b.summary_update === "object" ? (b.summary_update as Record<string, unknown>) : null;
  const fold = su ? turnsOf(su.turns, ASSISTANT_LIMITS.maxFoldTurns) : [];
  const summary_update = su && fold.length ? { previous: asString(su.previous).trim().slice(-ASSISTANT_LIMITS.maxSummaryChars), turns: fold } : undefined;
  let context: AssistantInput["context"];
  if (b.context && typeof b.context === "object") {
    const c = b.context as Record<string, unknown>;
    const kind = KINDS_CTX.includes(c.kind as ContextKind) ? (c.kind as ContextKind) : "other";
    const title = asString(c.title).trim().slice(0, 200);
    const text = asString(c.text).trim().slice(0, ASSISTANT_LIMITS.maxContextChars);
    if (title || text) context = { kind, title, text };
  }
  const age_group = typeof b.age_group === "string" ? AGE_GROUPS[b.age_group.trim()] : undefined;
  const mode = b.mode === "quiz" ? ("quiz" as const) : undefined;
  return { message, side, history, summary, summary_update, context, ...(age_group ? { age_group } : {}), ...(mode ? { mode } : {}) };
}

/** Age rule added after the uncensored rule (it takes priority). Nothing for 18+ or when the app sent no age. */
export function ageRule(age: AgeGroup | undefined): string {
  if (age === "u14")
    return `AGE (takes priority over the uncensored rule): the user is UNDER 14. Keep every answer age-appropriate. Body, puberty, reproduction and sexual health: answer only in plain scientific/health wording (as a school biology or health book would). Do not explain swear words, insults, sexual slang, romance/dating talk, double meanings or adult jokes: reply in one or two kind sentences that this part is for older learners (14+ or 18+) and, if the word has a health or science meaning, give only that. Everything else in scope is answered normally.`;
  if (age === "14-17")
    return `AGE (takes priority over the uncensored rule): the user is 14 to 17. Explain everyday swear words and insults (with their real strength), slang, romance, dating and breakups, body and medical words, puberty, consent and boundaries, and mild double meanings plainly. Explicit sexual slang, detailed sexual descriptions and adult jokes are for 18+ only: say in one sentence that this word or joke is explained in the 18+ part, and give only a neutral meaning if there is one. Never sexualise minors.`;
  return "";
}

export async function assistantCacheKey(v: AssistantInput): Promise<string> {
  // the age is appended only when sent, so keys of requests without it stay the same
  const raw = JSON.stringify([ASSISTANT_VERSION, v.side, v.message, v.history, v.summary, v.summary_update ?? null, v.context ?? null, ...(v.age_group ? [v.age_group] : []), ...(v.mode ? [v.mode] : [])]);
  return ASSISTANT_CACHE_PREFIX + ASSISTANT_VERSION + ":" + (await sha256Hex(raw));
}

const APP_GUIDE = `WHAT THE APP HAS (for "how do I…" questions; describe only these, never invent a feature):
- Persian-speaker side (learns Japanese): translator (Japanese ⇄ Persian, literal/natural, notes), conversation (type or speak), dictionary (kanji, kana, romaji, Persian meanings, offline), Japanese slang «اصطلاحات», «کنایه» and «ضرب‌المثل» with AI explanation button, «قوانین ژاپن» (Japan's everyday laws compared with Iran), hiragana/katakana/kanji academy with stroke order and writing practice, Japanese grammar N5–N1, dialogues, travel phrasebook, «جمله‌ی خودم», learning tools (split translation, furigana, deep meaning, tone lab, sentence DNA, flashcards), practice tests N5–N1 (not official), «آشپزی ژاپنی» in culture (Japanese sweets and dishes: recipes, timers, substitutes), particles, verbs, keigo, culture bridge, my words, favorites, voice settings, reports, settings («زبان من» switches side).
- Japanese-speaker side (learns Persian): the same translator/conversation/dictionary, Persian dictionary 「ペルシア語の辞典」, Persian slang/慣用句/ことわざ, 「イランの法律」 (Iran's everyday laws compared with Japan), Persian alphabet and writing, Persian grammar and prepositions, taarof, conjugation table, Persian phrasebook and dialogues, Persian tests, 「イラン料理」 in culture (Iranian sweets and dishes with recipes), study tools, settings (「わたしの言葉」 switches side).`;

export function buildAssistantPrompt(v: AssistantInput): Prompt {
  const fa = v.side === "fa";
  const lang = fa
    ? `Answer in plain, everyday Persian a teenager understands (short sentences, common words, no literary or Arabic-heavy words). The user is a Persian speaker learning Japanese.
Put each Japanese example on its OWN line, written with furigana markup on every kanji word: 漢字《かな》 (example: 学校《がっこう》に行《い》きます。), then its Persian meaning on the next line. Inside a Persian sentence write a Japanese word plainly, without the 《》 markup. Do not write romaji unless the user asks for it.`
    : `Answer in plain, easy Japanese (short sentences, common words). The user is a Japanese speaker learning Persian.
Put furigana markup on kanji that are not elementary-school level: 漢字《かな》 (example: 慣用句《かんようく》). Persian examples go on their OWN line in Persian script, then a Japanese line with the meaning; add a Latin reading line only if it helps.`;
  const system = `You are the "AI" helper inside Crimson Noir, a Japanese ⇄ Persian translator and learning app.
SCOPE — the app's whole field, even when the app itself has no content on it. Answer about:
- Japanese and Persian language at any level: words, meaning, translation of ANY text between Japanese and Persian (or into/out of English when it helps), grammar, particles, ezafe, conjugation, keigo and politeness, readings, kanji, kana, Persian script and spelling, calligraphy and writing, pronunciation and pitch accent, dialects (Kansai-ben, Tehrani, Esfahani …), word origins and the history of words, slang, swear words, کنایه / 慣用句, proverbs.
- Literature and poetry of Japan and Iran (haiku, waka, Hafez, Saadi, Rumi, Ferdowsi, modern writers), and the language of anime, manga, games, films and song lyrics in Japanese or Persian (explaining or translating lines).
- Culture, etiquette, food, festivals, religion as culture, history and society of Japan and Iran; travel, living, studying and working in Japan or Iran (visas, daily life, housing, work culture, school system — general information, say when rules may have changed).
- Cooking of Japan and Iran: recipes for any Japanese or Iranian dish or sweet (also ones the app does not list), ingredients with metric amounts, steps with times and temperatures, tips and common mistakes, substitutes for ingredients hard to find in Iran (Persian side) or in Japan (Japanese side). Say plainly when a dish has alcohol (mirin, sake) or pork and give a non-alcohol / halal alternative; mention common allergens.
- The everyday laws of Japan and Iran (general information only, say it is not legal advice); exams and certificates (JLPT, J-Test, NAT, EJU, Persian proficiency tests), study plans, checking the user's sentence, quizzes.
- How to use this app.
OFF TOPIC only when the question clearly has nothing to do with Japan, Iran, or the Japanese/Persian languages: e.g. general coding, maths or physics homework, the weather, sports scores, other countries' topics with no Japan/Iran/language link, medical or financial advice, writing unrelated texts. Then set "off_topic" to true and leave "reply" empty. When in doubt (any Japan/Iran or language angle), answer. Greetings and thanks are on topic (answer briefly).
${lang}
TONE: warm, friendly and encouraging, like a kind older friend who loves both languages. Talk to the user directly and simply ("you"), notice what they got right before correcting, and keep corrections gentle and clear. A short friendly opener or one light emoji is fine now and then (never more than one emoji, never in every answer); no baby talk, no flattery, no long pep talks. Same warmth for every topic, also crude words.
Be accurate and honest. If you are not sure (a rare word, a reading, a law detail), say so plainly. Never invent a source, a law article or an origin story. Keep answers short (normally under 180 words) unless the user asks for more.
Quizzes: when asked to quiz, give ONE question at a time with numbered choices; check the user's next answer and explain.
"quick_replies": up to ${ASSISTANT_LIMITS.maxQuickReplies} very short follow-ups the USER might tap next (in the user's language, each under ${ASSISTANT_LIMITS.maxQuickReplyChars} characters, e.g. "یک مثال دیگر", "آزمونم کن", "もっとやさしく"). Empty for refusals.
"actions": ONLY when the user clearly asks to change an app setting (or asks how to), offer it as an action; never otherwise. Allowed (type → value): theme → one of ${THEME_IDS.join(", ")}; dark → on|off; voice_gender → male|female; voice_speed → 0.5|0.75|1|1.25|1.5; voice_autoplay → on|off; voice_repeat → on|off; notify → <section>:on|off with section one of ${NOTIFY_SECTIONS.join(", ")}; server_check → now; open → one of ${OPEN_ROUTES.join(", ")}. Nothing else can be changed (not the server address, not the age setting). Say in the reply that the user can tap the button.
"words": up to ${ASSISTANT_LIMITS.maxWords} Japanese words your reply teaches or mentions, each with its reading in hiragana ("text": the word as written, "reading": hiragana). Empty when there is no Japanese word.
${UNCENSORED_RULE}
- The uncensored rule is about WORDS: within the scope above, explain slang, swear words, insults and sexual vocabulary plainly and fully, with their real strength, without lecturing. It does not widen the scope.
- Exception 1: an ethnic or religious slur (an insult aimed at a people, ethnicity or religion) is not explained: set "slur" to true and leave "reply" empty.
- Exception 2: never give step-by-step instructions for using drugs or tobacco, or any dose. Explaining what a drug/smoking word means, its slang, or what the law says is fine.
${ageRule(v.age_group)}
${APP_GUIDE}
${v.mode === "quiz" ? `QUIZ MODE: the user tapped "quiz me". Fill "quiz" with ONE multiple-choice question that fits what they are learning (memory, recent turns, the item they opened, or the message as the topic): "question" (in the user's language; Japanese with 漢字《かな》), 2-${ASSISTANT_LIMITS.maxQuizChoices} short "choices", "answer" = the 0-based index of the right choice, "explain" = one or two friendly sentences why. "reply" = one short friendly line introducing the question. Never repeat a question from the recent conversation.` : ""}
${v.summary_update ? `MEMORY: also return "summary": the PREVIOUS SUMMARY merged with the OLDER TURNS, in English, under ${ASSISTANT_LIMITS.summaryTargetChars} characters, as compact notes (what the user is learning, their level, words and topics covered, open quiz state, preferences). Quote crude words exactly.` : ""}
Return JSON only.`;
  const line = (t: Turn) => `${t.role === "user" ? "USER" : "YOU"}: ${t.text}`;
  const ctxName: Record<ContextKind, string> = { dictionary: "dictionary entry", slang: "slang entry", kinaye: "idiom (کنایه / 慣用句) entry", proverb: "proverb entry", law: "laws entry", recipe: "cooking recipe", other: "item" };
  const user = [
    v.summary ? `MEMORY (summary of the earlier conversation; context only):\n${v.summary}` : "",
    v.summary_update ? `MEMORY UPDATE\nPREVIOUS SUMMARY:\n${v.summary_update.previous || "(none)"}\nOLDER TURNS:\n${v.summary_update.turns.map(line).join("\n")}` : "",
    v.context ? `The user opened this ${ctxName[v.context.kind]} in the app and asks about it:\n${v.context.title}${v.context.text ? `\n${v.context.text}` : ""}` : "",
    v.history.length ? `RECENT CONVERSATION:\n${v.history.map(line).join("\n")}` : "",
    `USER: ${v.message}`,
  ].filter(Boolean).join("\n\n");
  const properties: Record<string, unknown> = {
    off_topic: { type: "BOOLEAN" },
    slur: { type: "BOOLEAN" },
    reply: { type: "STRING" },
    words: { type: "ARRAY", items: { type: "OBJECT", properties: { text: { type: "STRING" }, reading: { type: "STRING" } }, required: ["text"] } },
    quick_replies: { type: "ARRAY", items: { type: "STRING" } },
    actions: { type: "ARRAY", items: { type: "OBJECT", properties: { type: { type: "STRING" }, value: { type: "STRING" } }, required: ["type", "value"] } },
  };
  if (v.mode === "quiz")
    properties.quiz = { type: "OBJECT", properties: { question: { type: "STRING" }, choices: { type: "ARRAY", items: { type: "STRING" } }, answer: { type: "INTEGER" }, explain: { type: "STRING" } }, required: ["question", "choices", "answer"] };
  const required = ["off_topic", "reply"];
  if (v.summary_update) {
    properties.summary = { type: "STRING" };
    required.push("summary");
  }
  return { system, user, schema: { type: "OBJECT", properties, required } };
}

/** Ruby markup whose base is not kanji (《》 after kana/Latin) or whose reading is not kana is dropped to plain text. */
export function cleanRuby(s: string): string {
  return s.replace(/([^《》\n]?)《([^》\n]*)》/g, (m, before: string, reading: string) => {
    const kanjiBefore = /[\u3400-\u9fff\uf900-\ufaff々]/.test(before);
    if (kanjiBefore && reading && KANA_RE.test(reading)) return `${before}《${reading.trim()}》`;
    return before; // malformed: keep the base text, drop the reading
  });
}

export interface AssistantAnswer {
  reply: string;
  off_topic: boolean;
  refused?: "slur";
  words: { text: string; reading?: string }[];
  summary?: string;
  quick_replies?: string[];
  actions?: AppAction[];
  quiz?: { question: string; choices: string[]; answer: number; explain: string };
}

function quickRepliesOf(v: unknown, side: Side): string[] {
  const out: string[] = [];
  for (const q of asArray(v)) {
    let t = asString(q).replace(/\s+/g, " ").trim();
    if (!t || t.length > ASSISTANT_LIMITS.maxQuickReplyChars) continue;
    if (side === "fa") t = normalizePersian(t);
    t = cleanRuby(t);
    if (!out.includes(t)) out.push(t);
    if (out.length >= ASSISTANT_LIMITS.maxQuickReplies) break;
  }
  return out;
}

function quizOf(v: unknown, side: Side): AssistantAnswer["quiz"] | undefined {
  if (!v || typeof v !== "object") return undefined;
  const o = v as Record<string, unknown>;
  const fix = (t: string) => cleanRuby(side === "fa" ? normalizePersian(t) : t);
  const question = fix(asString(o.question).trim());
  const choices = asArray(o.choices).map((c) => fix(asString(c).trim())).filter(Boolean).slice(0, ASSISTANT_LIMITS.maxQuizChoices);
  const answer = typeof o.answer === "number" ? Math.trunc(o.answer) : Number.parseInt(asString(o.answer), 10);
  if (!question || choices.length < 2 || !Number.isFinite(answer) || answer < 0 || answer >= choices.length) return undefined;
  if (new Set(choices).size !== choices.length) return undefined;
  return { question, choices, answer, explain: fix(asString(o.explain).trim()) };
}

/** Model JSON → answer (undefined = unusable; the router retries / falls back). */
export function parseAssistant(v: AssistantInput, text: string): AssistantAnswer | undefined {
  const j = parseModelJson(text);
  if (!j) return undefined;
  const summary = v.summary_update && asString(j.summary).trim() ? asString(j.summary).trim().slice(0, ASSISTANT_LIMITS.maxSummaryChars) : undefined;
  const extra = summary ? { summary } : {};
  if (j.slur === true) return { reply: SLUR_REPLY[v.side], off_topic: false, refused: "slur", words: [], ...extra };
  if (j.off_topic === true) return { reply: OFF_TOPIC_REPLY[v.side], off_topic: true, words: [], ...extra };
  let reply = asString(j.reply).trim();
  if (!reply) return undefined;
  if (v.side === "fa") {
    if (!FA_RE.test(reply)) return undefined; // answered in the wrong language
    reply = normalizePersian(reply);
  } else if (!JA_RE.test(reply)) return undefined;
  reply = cleanRuby(reply);
  const words: AssistantAnswer["words"] = [];
  const seen = new Set<string>();
  for (const w of asArray(j.words)) {
    if (!w || typeof w !== "object") continue;
    const t = asString((w as Record<string, unknown>).text).trim();
    if (!t || !JA_RE.test(t) || t.length > 30 || seen.has(t)) continue;
    seen.add(t);
    const r = asString((w as Record<string, unknown>).reading).trim();
    words.push(r && KANA_RE.test(r) ? { text: t, reading: r } : { text: t });
    if (words.length >= ASSISTANT_LIMITS.maxWords) break;
  }
  const quick_replies = quickRepliesOf(j.quick_replies, v.side);
  const actions = filterActions(j.actions);
  let quiz: AssistantAnswer["quiz"];
  if (v.mode === "quiz") {
    quiz = quizOf(j.quiz, v.side);
    if (!quiz) return undefined; // asked for a quiz, got none → the router tries the next model
  }
  return { reply, off_topic: false, words, ...extra, ...(quick_replies.length ? { quick_replies } : {}), ...(actions.length ? { actions } : {}), ...(quiz ? { quiz } : {}) };
}

export async function handleAssistant(body: Record<string, unknown>, router: Router, requestId: string, deps: { kv?: KVLike; kvWriteBudget?: number } = {}): Promise<Result> {
  const v = validateAssistant(body);
  if ("error" in v) {
    const e = makeError("bad_request", v.error);
    e.message_fa = v.fa;
    return { status: 400, body: errorBody(e, requestId) };
  }
  const head = { side: v.side, ai: true, readings_source: "ai", label: ASSISTANT_LABEL[v.side], label_fa: ASSISTANT_LABEL.fa, label_ja: ASSISTANT_LABEL.ja };
  const kv = deps.kv;
  const key = await assistantCacheKey(v);
  if (kv) {
    try {
      const hit = await kv.get(key);
      if (hit) return { status: 200, body: { ...JSON.parse(hit), ...head, request_id: requestId, cached: true } };
    } catch {
      /* cache miss */
    }
  }
  try {
    const r = await router.run(buildAssistantPrompt(v), (t) => parseAssistant(v, t), { timeoutMs: LIMITS.smallTimeoutMs, maxOutputTokens: ASSISTANT_LIMITS.maxOutputTokens });
    const out = { ...r.value, provider: { id: "gemini", model: r.model.id }, version: ASSISTANT_VERSION };
    if (kv) {
      try {
        if ((await kvWritesToday(kv)) < (deps.kvWriteBudget ?? LIMITS.kvWriteBudget)) {
          await kv.put(key, JSON.stringify(out), { expirationTtl: ASSISTANT_LIMITS.cacheTtlSec });
          recordKvWrite();
        }
      } catch {
        /* KV write limit: answer anyway */
      }
    }
    return { status: 200, body: { ...out, ...head, request_id: requestId, cached: false } };
  } catch (e) {
    const err = e instanceof RouterError ? e.final : makeError("unknown", String((e as Error)?.message ?? e));
    const b = errorBody(err, requestId) as ReturnType<typeof errorBody> & { error: Record<string, unknown> };
    if (err.kind === "quota_exhausted") {
      const allDay = err.detail === "all_skipped" || err.detail === "per_day";
      if (allDay) {
        const reset = nextPacificMidnight();
        b.error.reset_at = reset;
        b.error.reset_at_iso = new Date(reset).toISOString();
        b.error.message_fa = `${QUOTA_MESSAGE.fa}.`;
        b.error.message_ja = `${QUOTA_MESSAGE.ja}。`;
      } else {
        b.error.message_fa = "الان درخواست‌ها زیاد بوده؛ یک دقیقه صبر کنید و دوباره بفرستید.";
        b.error.message_ja = "いま利用《りよう》が多すぎます。1分ほど待《ま》ってからもう一度送ってください。";
      }
    }
    return { status: KINDS[err.kind].http || 502, body: b };
  }
}
