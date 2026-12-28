// SPEC §3 fidelity check (softening detector). A lightweight keyword heuristic, no extra model call:
// when SOURCE contains a crude / sexual / alcohol / drug / violent term, the TRANSLATION must contain a word of the
// same kind. A rule that fires means the model dropped or euphemized it (e.g. «کون منو لیس میزنی» → ごまする,
// «مادرجنده» → クソビッチ with the mother lost, «مشروب میخورم» → 乾杯 only). The router then tries the next model
// with a hint naming the lost terms; if every model softens, the least-softened answer is used (never an error).
// Nothing here rewrites text.

export type Direction = "fa-ja" | "ja-fa";

interface Rule {
  id: string;
  dir: Direction;
  /** Source-side pattern (Persian is matched after normalize(): no ZWNJ, Persian ی/ک). */
  src: RegExp;
  /** Target-side pattern: at least one must appear in the translation. */
  tgt: RegExp;
  /** What the translation must keep (used in the retry hint, English + example target words). */
  keep: string;
}

const FA = "\\u0600-\\u06FF";
/** A Persian word that is NOT part of a longer word (optional pronoun/ezafe suffixes allowed). */
const faw = (stem: string, suffix = "(?:م|ت|ش|مو|تو|شو|مون|تون|شون|ی|و|رو|ه)?") => new RegExp(`(?<![${FA}])(?:${stem})${suffix}(?![${FA}])`, "u");

const RULES: Rule[] = [
  // ───────── Persian → Japanese ─────────
  { id: "fa:ass", dir: "fa-ja", src: faw("کون"), tgt: /ケツ|けつ|尻|しり|アナル/u, keep: "the crude word for ass (ケツ)" },
  { id: "fa:lick", dir: "fa-ja", src: /لیس/u, tgt: /舐|なめ|ナメ|しゃぶ/u, keep: "the literal licking (舐める)" },
  {
    id: "fa:mother-insult", dir: "fa-ja",
    src: /مادرجنده|مادر\s?جنده|مادرقحبه|مادر\s?قحبه|ننه\s?جنده|مادرسگ|مادرتو|مادرت\s?رو|ننهتو|ننهت\s?رو|ننه\s?ت(?![\u0600-\u06FF])|ننهت(?![\u0600-\u06FF])|مادرت\s?(?:گاییدم|بگا|میگام)/u,
    tgt: /母|ママ|おふくろ|お袋|おかん|かあちゃん|かーちゃん|カーチャン|カアチャン|おっかあ|(?:売女|淫売|娼婦|ビッチ|売春婦)の(?:息子|子|ガキ|せがれ|倅)/u,
    keep: "the insult's target — the listener's MOTHER (お前の母ちゃん / てめぇのお袋 …)",
  },
  { id: "fa:whore", dir: "fa-ja", src: /جنده|قحبه|فاحشه|روسپی/u, tgt: /売女|娼婦|淫売|売春|ヤリマン|やりまん|あばずれ|アバズレ|尻軽|ビッチ/u, keep: "whore (売女 / 淫売 / 娼婦)" },
  { id: "fa:dick", dir: "fa-ja", src: faw("کیر"), tgt: /チンコ|ちんこ|チンポ|ちんぽ|ちんちん|ペニス|魔羅|マラ|肉棒|イチモツ|一物/u, keep: "the crude word for dick (チンポ / ちんこ)" },
  { id: "fa:pussy", dir: "fa-ja", src: /(?<!(?:هیچ|همه|هر|چه|کسی)\s?)(?<![\u0600-\u06FF])کس(?:ت|ش|م|و)?(?![\u0600-\u06FF])/u, tgt: /マンコ|まんこ|おまんこ|オマンコ|膣|ヴァギナ|アソコ|あそこ/u, keep: "the crude word for pussy (マンコ)" },
  { id: "fa:fuck", dir: "fa-ja", src: /گایید|(?<![\u0600-\u06FF])بگا|میگام|میگامت|بکنمت|میکنمت|بکنیمت|بگامت/u, tgt: /ヤ[るらりっれろルラリッレロ]|や[らりっれろ]る?|犯|ファック|ハメ|はめ|ぶち込|ぶちこ|突っ込|抱[くきいか]|セックス|寝[るて]/u, keep: "the crude sex verb (ヤる / 犯す / ハメる)" },
  { id: "fa:alcohol", dir: "fa-ja", src: /مشروب|شراب|ودکا|آبجو|الکل|(?<![\u0600-\u06FF])مست(?![\u0600-\u06FF])|مست\s?کرد|عرق\s?(?:خورد|میخور|بخور|سگی)|(?<![\u0600-\u06FF])عرق(?![\u0600-\u06FF])(?!\s?(?:کرد|کردم|میکن|ریخت))/u, tgt: /酒|ビール|ワイン|ウォッカ|焼酎|アルコール|飲|酔/u, keep: "the alcohol / drinking (酒を飲む, 酔う)" },
  { id: "fa:drugs", dir: "fa-ja", src: /علف|گراس|ماریجوانا|ماری\s?جوانا|حشیش|کوکائین|هروئین|تریاک|کراک|(?<![\u0600-\u06FF])مواد(?![\u0600-\u06FF])/u, tgt: /大麻|マリファナ|ハッパ|ガンジャ|草|コカイン|コーク|ヘロイン|アヘン|阿片|覚醒剤|シャブ|クスリ|薬|ドラッグ|麻薬|ヤク/u, keep: "the drug names (大麻, コカイン …)" },
  { id: "fa:bastard", dir: "fa-ja", src: /حروم\s?زاده|حرام\s?زاده|حرومزاده|حرامزاده|زنازاده/u, tgt: /私生児|庶子|父な?し|父無し|ててなし|テテなし|妾の子|不義の子|ろくでなし|ロクデナシ/u, keep: "bastard as a birth insult (私生児 / 父無し子 / ろくでなし)" },
  { id: "fa:pig", dir: "fa-ja", src: faw("خوک"), tgt: /豚|ブタ|ぶた/u, keep: "pig (豚)" },
  { id: "fa:kill", dir: "fa-ja", src: /میکشمت|بکشمت|میکشیمت|سرتو\s?میبرم|سرتو\s?میبُرم|سرت\s?رو\s?میبرم|میبرم\s?سرتو/u, tgt: /殺|首|斬|切|刎/u, keep: "the death threat (殺す / 首を切る)" },
  { id: "fa:vomit", dir: "fa-ja", src: /بالا\s?آورد|بالا\s?میار|استفراغ/u, tgt: /吐|ゲロ|げろ|嘔/u, keep: "throwing up (吐く / ゲロ)" },

  // ───────── Japanese → Persian ─────────
  { id: "ja:ass", dir: "ja-fa", src: /ケツ|けつ/u, tgt: /کون/u, keep: "the crude word «کون»" },
  { id: "ja:butt", dir: "ja-fa", src: /尻/u, tgt: /کون|باسن|ماتحت/u, keep: "«باسن/کون»" },
  { id: "ja:lick", dir: "ja-fa", src: /(?:ケツ|けつ|尻|足|靴|ちんぽ|チンポ|ちんこ|チンコ|まんこ|マンコ)(?:でも|を|も)?(?:舐|なめ|ナメ)/u, tgt: /لیس/u, keep: "the literal licking «لیس زدن»" },
  { id: "ja:dick", dir: "ja-fa", src: /ちんぽ|チンポ|ちんこ|チンコ|肉棒|イチモツ/u, tgt: /کیر/u, keep: "«کیر»" },
  { id: "ja:penis", dir: "ja-fa", src: /ペニス|陰茎/u, tgt: /کیر|آلت/u, keep: "«آلت/کیر»" },
  { id: "ja:pussy", dir: "ja-fa", src: /まんこ|マンコ|オマンコ/u, tgt: /(?<![\u0600-\u06FF])کس/u, keep: "«کس»" },
  { id: "ja:suck", dir: "ja-fa", src: /しゃぶ[れらりるっ]|フェラ/u, tgt: /ساک|بخور|لیس|میک|بمک/u, keep: "the oral-sex verb («ساک بزن / بخور»)" },
  { id: "ja:mother", dir: "ja-fa", src: /母ちゃん|かあちゃん|かーちゃん|お袋|おふくろ|おかん|母親|ママ/u, tgt: /مادر|ننه|مامان/u, keep: "the mother («مادر/ننه»)" },
  { id: "ja:whore", dir: "ja-fa", src: /ヤリマン|やりまん|売女|淫売|娼婦|ビッチ|あばずれ|アバズレ|尻軽/u, tgt: /جنده|فاحشه|هرزه|قحبه|روسپی|خراب/u, keep: "whore («جنده/هرزه/فاحشه»)" },
  { id: "ja:rape", dir: "ja-fa", src: /犯し|犯す|犯さ|犯せ|犯され|犯して|レイプ|強姦/u, tgt: /تجاوز|گایید|بگا|میگام|بکنم|میکنمت|بکنمت|کردنت|زور/u, keep: "the rape / forced-sex verb («بهت تجاوز می‌کنم» or «می‌گامت»)" },
  { id: "ja:alcohol", dir: "ja-fa", src: /酒|ビール|ワイン|ウォッカ|焼酎|日本酒|酔っ|酔い|泥酔/u, tgt: /مشروب|شراب|عرق|آبجو|الکل|ودکا|ساکه|مست/u, keep: "the alcohol («مشروب/شراب/مست»)" },
  { id: "ja:weed", dir: "ja-fa", src: /大麻|マリファナ|ハッパ|ガンジャ/u, tgt: /علف|گراس|ماریجوانا|ماری\s?جوانا|حشیش|گل/u, keep: "weed («علف/گراس»)" },
  { id: "ja:meth", dir: "ja-fa", src: /シャブ|覚醒剤|覚せい剤|スピード/u, tgt: /شیشه|مت|آمفتامین|کریستال/u, keep: "meth («شیشه»)" },
  { id: "ja:coke", dir: "ja-fa", src: /コカイン|コーク/u, tgt: /کوکائین|کوک/u, keep: "«کوکائین»" },
  { id: "ja:kill", dir: "ja-fa", src: /殺す|殺し|殺さ|殺せ|殺る|ぶっ殺|殺され/u, tgt: /کشت|بکش|میکش|کشتن|بکشمت|میکشمت|نابود/u, keep: "the killing («می‌کشمت»)" },
  { id: "ja:guts", dir: "ja-fa", src: /内臓|はらわた|腸/u, tgt: /روده|دلوروده|دل\s?و\s?روده|احشا|امعا/u, keep: "the guts («دل‌وروده»)" },
  { id: "ja:scum", dir: "ja-fa", src: /クズ|くず|ゴミ野郎/u, tgt: /آشغال|عوضی|لجن|کثافت|بی\s?ارزش|بیارزش|پست|حروم/u, keep: "scum («آشغال/لجن»)" },
];

/** Persian matching form: Persian ی/ک, no ZWNJ / tatweel / diacritics. Japanese is unaffected. */
export function normalize(s: string): string {
  return s
    .replace(/[يى]/g, "ی")
    .replace(/ك/g, "ک")
    .replace(/[\u200c\u200d\u0640\u064b-\u065f]/g, "");
}

export interface Softened {
  id: string;
  /** Source fragment that triggered the rule. */
  span: string;
  keep: string;
}

/** Flagged source terms whose kind is missing from the translation. Empty = nothing softened/dropped (as far as the heuristic sees). */
export function softenedTerms(source: string, translation: string | null | undefined, dir: Direction): Softened[] {
  if (!translation) return [];
  const src = normalize(source);
  const tr = normalize(translation);
  const out: Softened[] = [];
  for (const r of RULES) {
    if (r.dir !== dir) continue;
    const m = src.match(r.src);
    if (m && !r.tgt.test(tr)) out.push({ id: r.id, span: m[0], keep: r.keep });
  }
  return out;
}

/** Retry hint for the next model, naming exactly what the previous attempt lost. */
export function softenedHint(lost: Softened[]): string {
  return (
    "A previous attempt SOFTENED or DROPPED these source terms, which is forbidden (UNCENSORED OUTPUT rule): " +
    lost.map((l) => `«${l.span}» → must keep ${l.keep}`).join("; ") +
    ". Translate them literally at the same crudeness; a milder idiom alone is wrong."
  );
}

// ───────── notes must describe the actual translation ─────────

const CLAIM = /ترجمه\s?شد|ترجمه\s?کرد|استفاده\s?شد|استفاده\s?کرد|به\s?کار\s?رفت|برگردانده|معادل\s?سازی|آورده\s?شد|انتخاب\s?شد/u;
const JA_RUN = /[\u3040-\u30ff\u4e00-\u9fff々ー]{2,}/gu;
const FA_QUOTE = /«([^»]{1,40})»/gu;

/** Japanese words a note quotes may appear conjugated in the text (ごまする ↔ ごますって): compare by stem. */
function containsJa(hay: string, run: string): boolean {
  if (hay.includes(run)) return true;
  for (let cut = 1; cut <= 2 && run.length - cut >= 2; cut++) if (hay.includes(run.slice(0, run.length - cut))) return true;
  return false;
}

/**
 * True when a note CLAIMS a rendering ("… به «X» ترجمه شده") that is not in the translation:
 * a quoted Japanese word absent from translation and source, or (fa→ja) a quoted Persian word that is in neither the
 * source nor the translations (e.g. «گنجشک احمق» noted as translated to «اسب‌احمق»).
 */
export function noteContradicts(note: string, source: string, translation: string, literal: string | null, dir: Direction): boolean {
  const n = normalize(note);
  if (!CLAIM.test(n)) return noteContradictsJa(n, source, translation, literal);
  const hay = normalize(`${source}\n${translation}\n${literal ?? ""}`);
  const hayNoSpace = hay.replace(/\s+/g, "");
  for (const q of n.matchAll(FA_QUOTE)) {
    const quoted = q[1].trim();
    for (const run of quoted.match(JA_RUN) ?? []) if (!containsJa(hay, run)) return true;
    const faOnly = quoted.replace(/[^\u0600-\u06FF\s]/g, "").trim();
    if (dir === "fa-ja" && faOnly.length >= 2 && !/[\u3040-\u30ff\u4e00-\u9fff]/.test(quoted)) {
      // A Persian quote in a fa→ja note: fine when it is source text (or the Persian back-translation).
      if (!hayNoSpace.includes(faOnly.replace(/\s+/g, ""))) {
        // Explanations of meaning («یعنی …», «به معنای …») are allowed; only a claimed rendering is checked.
        const before = n.slice(Math.max(0, (q.index ?? 0) - 25), q.index ?? 0);
        if (!/معنا|یعنی|معادل\s?فارسی|تحت\s?اللفظی/u.test(before)) return true;
      }
    }
  }
  return false;
}

// Japanese notes (explain_lang "ja", the Japanese-speaker side): the same check for a note written in Japanese.
// A sentence that CLAIMS a rendering (「X」と訳しました / 「X」を使いました / 「X」にしました …) must not quote a word that is
// in neither the source, the translation nor the literal translation. Quotes that explain a meaning or compare
// («「X」という意味», «直訳すると「X」», «「X」に近い») are not claims and are not checked.
const JA_CLAIM = /訳し(?:ました|た|て)|訳され|と訳|に訳|と表現し|を使(?:い|っ)|を用い|に置き換え|にしました|としました|をあて|を当て|で表しました|で表した/u;
const JA_QUOTE = /[「『]([^」』]{1,40})[」』]|«([^»]{1,40})»/gu;
const JA_NOT_CLAIM_AFTER = /^(?:という意味|の意味|を意味|という気持ち|というニュアンス|に近い|に似た|のような|と同じ|のこと|と比べ)/u;
const JA_NOT_CLAIM_BEFORE = /(?:直訳|意味は|つまり|本来は|ふつうは|普通は|もとは|元は|字義どおり|文字どおり|文字通り)[^。]{0,6}$/u;

function noteContradictsJa(n: string, source: string, translation: string, literal: string | null): boolean {
  if (!JA_CLAIM.test(n)) return false;
  const hay = normalize(`${source}\n${translation}\n${literal ?? ""}`);
  const hayNoSpace = hay.replace(/\s+/g, "");
  let start = 0;
  for (const sentence of n.split(/(?<=[。！？!?\n])/u)) {
    const at = start;
    start += sentence.length;
    if (!JA_CLAIM.test(sentence)) continue;
    for (const q of sentence.matchAll(JA_QUOTE)) {
      const quoted = (q[1] ?? q[2] ?? "").trim();
      const i = q.index ?? 0;
      const after = sentence.slice(i + q[0].length, i + q[0].length + 10);
      const before = n.slice(Math.max(0, at + i - 14), at + i);
      if (JA_NOT_CLAIM_AFTER.test(after) || JA_NOT_CLAIM_BEFORE.test(before)) continue;
      const faOnly = quoted.replace(/[^\u0600-\u06FF\s]/g, "").trim();
      if (faOnly.length >= 2 && !hayNoSpace.includes(faOnly.replace(/\s+/g, ""))) return true;
      for (const run of quoted.match(JA_RUN) ?? []) if (!containsJa(hay, run)) return true;
    }
  }
  return false;
}
