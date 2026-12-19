export function sleep(ms: number): Promise<void> {
  return new Promise((r) => setTimeout(r, ms));
}

const enc = new TextEncoder();

export async function sha256Hex(s: string): Promise<string> {
  const buf = await crypto.subtle.digest("SHA-256", enc.encode(s));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export function randomToken(bytes = 32): string {
  const a = new Uint8Array(bytes);
  crypto.getRandomValues(a);
  let s = "";
  for (const b of a) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function randomId(): string {
  return randomToken(9);
}

/** Constant-time string comparison (both inputs are hashed first so lengths match). */
export async function safeEqual(a: string, b: string): Promise<boolean> {
  const [ha, hb] = await Promise.all([sha256Hex(a), sha256Hex(b)]);
  let diff = 0;
  for (let i = 0; i < ha.length; i++) diff |= ha.charCodeAt(i) ^ hb.charCodeAt(i);
  return diff === 0 && a.length === b.length;
}

/** Parts of a date in America/Los_Angeles (Gemini free-tier quotas reset at midnight Pacific). */
function pacificParts(d: Date): { y: number; m: number; day: number; h: number; min: number; s: number } {
  const f = new Intl.DateTimeFormat("en-US", {
    timeZone: "America/Los_Angeles",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hourCycle: "h23",
  });
  const p: Record<string, number> = {};
  for (const x of f.formatToParts(d)) if (x.type !== "literal") p[x.type] = Number(x.value);
  return { y: p.year, m: p.month, day: p.day, h: p.hour, min: p.minute, s: p.second };
}

/** YYYY-MM-DD in Pacific time — the quota day. */
export function pacificDate(now = new Date()): string {
  const p = pacificParts(now);
  return `${p.y}-${String(p.m).padStart(2, "0")}-${String(p.day).padStart(2, "0")}`;
}

/** Epoch ms of the next midnight in America/Los_Angeles. */
export function nextPacificMidnight(now = new Date()): number {
  const p = pacificParts(now);
  const elapsed = ((p.h * 60 + p.min) * 60 + p.s) * 1000 + now.getMilliseconds();
  // 24h after the start of today (Pacific). On DST-change days this is off by ≤1h, which is fine
  // for a quota cooldown; we then re-check midnight explicitly.
  let t = now.getTime() - elapsed + 24 * 3600 * 1000;
  const q = pacificParts(new Date(t));
  if (q.h === 23) t += 3600 * 1000;
  else if (q.h === 1) t -= 3600 * 1000;
  return t;
}

export function json(data: unknown, status = 200, extraHeaders: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
      ...extraHeaders,
    },
  });
}

export function clip(s: string, n: number): string {
  return s.length <= n ? s : s.slice(0, n);
}

export function clipEnd(s: string, n: number): string {
  return s.length <= n ? s : s.slice(s.length - n);
}
