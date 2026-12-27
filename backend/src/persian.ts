// Conservative Persian orthography fixes applied to model output (Persian fields only).
// The prompts already demand correct orthography; this only repairs safe, unambiguous slips.

const ZWNJ = "\u200c";
const FA_LETTER = "[\\u0621-\\u063A\\u0641-\\u064A\\u067E\\u0686\\u0698\\u06A9\\u06AF\\u06CC\\u0622]";

const NOT_A_VERB = new Set(["است", "هست", "نیست", "ناب", "کهنه", "سرخ", "لعل", "گلگون", "خوشگوار", "مست"]);

/** Heuristic: a word after «می» that is a conjugated verb (personal ending or past stem), not a noun/adjective. */
function looksLikeVerb(w: string): boolean {
  if (w.length < 2 || NOT_A_VERB.has(w)) return false;
  return /[مدتی]$/u.test(w);
}

export function normalizePersian(s: string): string {
  if (!s) return s;
  let t = s
    // Arabic Yeh / Alef Maksura / Kaf → Persian Yeh / Keheh
    .replace(/\u064A/g, "\u06CC")
    .replace(/\u0649/g, "\u06CC")
    .replace(/\u0643/g, "\u06A9");
  // Verb prefixes written with a space: "می روم" → "می‌روم", "نمی دانم" → "نمی‌دانم".
  // «نمی» is always the prefix. A bare «می» is also the noun "wine" («می ناب», «می کهنه», «جام می و»), so it is
  // joined only when the next word looks like a conjugated verb: it ends in a personal ending or a past stem
  // (…م / …ی / …د / …ت, so «می روم», «می گویی», «می خورد», «می گفت», «می رفتیم», «می کنند») and is not a copula.
  t = t.replace(new RegExp(`(^|[\\s«(\\[“"'…\\-—])نمی +(?=${FA_LETTER})`, "gu"), `$1نمی${ZWNJ}`);
  t = t.replace(
    new RegExp(`(^|[\\s«(\\[“"'…\\-—])می +(${FA_LETTER}+)`, "gu"),
    (m, pre: string, w: string) => (looksLikeVerb(w) ? `${pre}می${ZWNJ}${w}` : m),
  );
  // Plural/ezafe forms of "های" written with a space: "کتاب های" → "کتاب‌های".
  // (A bare "ها" is left alone: in colloquial dialogue it is often the emphatic particle.)
  t = t.replace(new RegExp(`(${FA_LETTER}) +(های(?:ی|م|ت|ش|مان|تان|شان)?)(?=[\\s،.؛:!؟»)\\]…]|$)`, "gu"), `$1${ZWNJ}$2`);
  // Clean ZWNJ next to spaces / duplicates.
  t = t.replace(/\u200c{2,}/g, ZWNJ).replace(/ \u200c|\u200c /g, " ");
  // No space before Persian punctuation.
  t = t.replace(/ +([،؛؟!.:»)])/g, "$1");
  return t;
}

export function normalizePersianDeep<T>(v: T): T {
  if (typeof v === "string") return normalizePersian(v) as unknown as T;
  if (Array.isArray(v)) return v.map((x) => normalizePersianDeep(x)) as unknown as T;
  if (v && typeof v === "object") {
    const o: Record<string, unknown> = {};
    for (const [k, x] of Object.entries(v as Record<string, unknown>)) o[k] = normalizePersianDeep(x);
    return o as T;
  }
  return v;
}
