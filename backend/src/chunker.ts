// Splits long texts into chunks (≤ maxChars) on paragraph → line → sentence → clause boundaries,
// remembering the exact separator before each chunk so the translation can be reassembled
// with the original paragraph structure. Concatenating sep_before+source of all chunks
// reproduces the input exactly (minus leading/trailing whitespace of the whole text).

export interface Chunk {
  index: number;
  source: string;
  /** Exact whitespace between the previous chunk and this one ("" for the first). */
  sep_before: string;
}

interface Piece {
  text: string;
  sep: string; // separator before this piece
}

const TERMINATORS = new Set(["。", "！", "？", "!", "?", "…", "؟", "‥", "."]);
const CLOSERS = new Set(["」", "』", "）", ")", '"', "”", "’", "»", "]", "】", "〉", "》", "〕", "\u200f"]);
const CLAUSE_BREAKS = new Set(["、", "，", ",", "،", ";", "؛", "：", ":"]);

function splitByNewlines(text: string): Piece[] {
  const out: Piece[] = [];
  const re = /\r?\n(?:[ \t\u3000]*\r?\n)*/g;
  let last = 0;
  let sep = "";
  let m: RegExpExecArray | null;
  while ((m = re.exec(text))) {
    const line = text.slice(last, m.index);
    if (line.length) {
      out.push({ text: line, sep });
      sep = m[0];
    } else {
      sep += m[0];
    }
    last = m.index + m[0].length;
  }
  const tail = text.slice(last);
  if (tail.length) out.push({ text: tail, sep });
  return out;
}

/** Split one line into sentences, keeping inter-sentence spaces as separators. */
function splitSentences(line: string, sep: string): Piece[] {
  const out: Piece[] = [];
  let cur = "";
  let curSep = sep;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    cur += ch;
    if (TERMINATORS.has(ch)) {
      // "." only ends a sentence if followed by whitespace/end (not 3.14, not URLs)
      if (ch === "." && i + 1 < line.length && !/\s/.test(line[i + 1])) continue;
      while (i + 1 < line.length && (TERMINATORS.has(line[i + 1]) || CLOSERS.has(line[i + 1]))) cur += line[++i];
      let ws = "";
      while (i + 1 < line.length && /[ \t\u3000]/.test(line[i + 1])) ws += line[++i];
      out.push({ text: cur, sep: curSep });
      cur = "";
      curSep = ws;
    }
  }
  if (cur.length) out.push({ text: cur, sep: curSep });
  return out;
}

/** Last resort for a sentence longer than max: cut at clause marks, then hard cut. */
function splitHard(p: Piece, max: number): Piece[] {
  const out: Piece[] = [];
  let rest = p.text;
  let sep = p.sep;
  while (rest.length > max) {
    let cut = -1;
    for (let i = Math.min(max, rest.length) - 1; i >= Math.floor(max * 0.4); i--) {
      if (CLAUSE_BREAKS.has(rest[i]) || rest[i] === " ") {
        cut = i + 1;
        break;
      }
    }
    if (cut < 0) cut = max;
    out.push({ text: rest.slice(0, cut), sep });
    sep = "";
    rest = rest.slice(cut);
  }
  if (rest.length) out.push({ text: rest, sep });
  return out;
}

export function chunkText(text: string, maxChars: number): Chunk[] {
  const trimmed = text.replace(/^\s+|\s+$/g, "");
  if (!trimmed) return [];
  if (trimmed.length <= maxChars) return [{ index: 0, source: trimmed, sep_before: "" }];

  const pieces: Piece[] = [];
  for (const line of splitByNewlines(trimmed)) {
    if (line.text.length <= maxChars) {
      pieces.push(line);
      continue;
    }
    for (const s of splitSentences(line.text, line.sep)) {
      if (s.text.length <= maxChars) pieces.push(s);
      else pieces.push(...splitHard(s, maxChars));
    }
  }

  const chunks: Chunk[] = [];
  let cur = "";
  let curSep = "";
  for (const p of pieces) {
    if (!cur) {
      cur = p.text;
      curSep = p.sep;
      continue;
    }
    // Prefer to close a chunk at a paragraph break once it's reasonably full.
    const paragraphBreak = /\n[ \t\u3000]*\n/.test(p.sep);
    const fits = cur.length + p.sep.length + p.text.length <= maxChars;
    if (fits && !(paragraphBreak && cur.length >= maxChars * 0.75)) {
      cur += p.sep + p.text;
    } else {
      chunks.push({ index: chunks.length, source: cur, sep_before: curSep });
      cur = p.text;
      curSep = p.sep;
    }
  }
  if (cur) chunks.push({ index: chunks.length, source: cur, sep_before: curSep });
  if (chunks.length) chunks[0].sep_before = "";
  return chunks;
}

/** Separator to use between translated chunks, derived from the source separator. */
export function joinSeparator(sep: string, target: "fa" | "ja"): string {
  if (!sep) return target === "fa" ? " " : "";
  if (sep.includes("\n")) return sep.replace(/[ \t\u3000]/g, "").replace(/\r/g, "");
  return target === "fa" ? " " : "";
}

export function countNonEmptyLines(s: string): number {
  return s.split(/\r?\n/).filter((l) => l.trim().length > 0).length;
}

/**
 * Models sometimes drop blank lines (paragraph breaks) while keeping every text line.
 * When the non-empty line counts match exactly, re-impose the source's blank-line layout.
 * Otherwise the translation is returned unchanged (QA flags the mismatch separately).
 */
export function alignLineStructure(source: string, translation: string): string {
  const srcLines = source.split(/\r?\n/);
  const trLines = translation.split(/\r?\n/).filter((l) => l.trim().length > 0);
  const srcNonEmpty = srcLines.filter((l) => l.trim().length > 0).length;
  if (srcNonEmpty !== trLines.length || srcNonEmpty === 0) return translation;
  let k = 0;
  return srcLines.map((l) => (l.trim().length > 0 ? trLines[k++] : "")).join("\n");
}
