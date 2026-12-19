// Robust JSON extraction from model output (Gemma may ignore JSON mode / wrap in fences / add prose).

function tryParse(s: string): unknown {
  try {
    return JSON.parse(s);
  } catch {
    return undefined;
  }
}

/** Remove trailing commas and fix raw newlines inside strings. */
function repair(s: string): string {
  let out = "";
  let inStr = false;
  let esc = false;
  for (const ch of s) {
    if (inStr) {
      if (esc) { esc = false; out += ch; continue; }
      if (ch === "\\") { esc = true; out += ch; continue; }
      if (ch === '"') { inStr = false; out += ch; continue; }
      if (ch === "\n") { out += "\\n"; continue; }
      if (ch === "\r") continue;
      if (ch === "\t") { out += "\\t"; continue; }
      out += ch;
    } else {
      if (ch === '"') inStr = true;
      out += ch;
    }
  }
  return out.replace(/,\s*([}\]])/g, "$1");
}

/** Find the outermost balanced {...} starting at the first "{". */
function balancedObject(s: string): string | undefined {
  const start = s.indexOf("{");
  if (start < 0) return undefined;
  let depth = 0;
  let inStr = false;
  let esc = false;
  for (let i = start; i < s.length; i++) {
    const ch = s[i];
    if (inStr) {
      if (esc) esc = false;
      else if (ch === "\\") esc = true;
      else if (ch === '"') inStr = false;
      continue;
    }
    if (ch === '"') inStr = true;
    else if (ch === "{") depth++;
    else if (ch === "}") {
      depth--;
      if (depth === 0) return s.slice(start, i + 1);
    }
  }
  return undefined;
}

/** Returns the parsed object or undefined. Never throws. */
export function parseModelJson(text: string): Record<string, unknown> | undefined {
  if (!text) return undefined;
  let t = text.trim().replace(/^\uFEFF/, "");
  const candidates: string[] = [t];
  const fence = t.match(/```(?:json|JSON)?\s*([\s\S]*?)```/);
  if (fence) candidates.push(fence[1].trim());
  const bal = balancedObject(t);
  if (bal) candidates.push(bal);
  if (fence) {
    const b2 = balancedObject(fence[1]);
    if (b2) candidates.push(b2);
  }
  for (const c of candidates) {
    for (const v of [tryParse(c), tryParse(repair(c))]) {
      if (v && typeof v === "object" && !Array.isArray(v)) return v as Record<string, unknown>;
    }
  }
  return undefined;
}

export function asString(v: unknown): string {
  if (typeof v === "string") return v;
  if (v == null) return "";
  return String(v);
}

export function asStringArray(v: unknown): string[] {
  if (Array.isArray(v)) return v.map((x) => (typeof x === "string" ? x : JSON.stringify(x))).filter((x) => x.trim().length > 0);
  if (typeof v === "string" && v.trim()) return [v];
  return [];
}

export function asArray(v: unknown): unknown[] {
  return Array.isArray(v) ? v : [];
}
