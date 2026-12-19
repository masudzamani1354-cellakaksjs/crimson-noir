export type Lang = "ja" | "fa";

const KANA = /[\u3040-\u30ff\u31f0-\u31ff\uff66-\uff9f]/g;
const KANJI = /[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]/g;
const ARABIC_SCRIPT = /[\u0600-\u06ff\u0750-\u077f\ufb50-\ufdff\ufe70-\ufeff]/g;

export function detectLanguage(text: string): Lang | null {
  const kana = (text.match(KANA) ?? []).length;
  const kanji = (text.match(KANJI) ?? []).length;
  const fa = (text.match(ARABIC_SCRIPT) ?? []).length;
  const ja = kana + kanji;
  if (ja === 0 && fa === 0) return null;
  // Japanese is far denser per character, so weight it up.
  return ja * 2 >= fa ? "ja" : "fa";
}
