// Per-model usage tracking for the quality cascade: calls today (quota day = America/Los_Angeles)
// and calls in the last 60 s (RPM).
//
// KV budget (Workers Free: 1,000 writes/day, ~800 translations/day): only SCARCE models
// (low daily quota, e.g. 20 RPD) are persisted to KV on every call — at most ~est_limit writes per
// scarce model per day. High-quota models are tracked in this isolate's memory only; their daily
// totals come from the coalesced stats document (stats.ts) and their real limit is enforced by
// Google's 429 (per-day 429 → exhausted until Pacific midnight, see router.ts).

import { KV_KEYS, type ModelSpec } from "./config";
import type { KVLike } from "./env";
import { recordKvWrite } from "./stats";
import { pacificDate } from "./util";

export interface UsageDoc {
  date: string; // Pacific quota day
  used: Record<string, number>; // calls sent today (scarce models)
  recent: Record<string, number[]>; // epoch ms of calls in the last 60 s (scarce models)
}

const WINDOW_MS = 60000;

/** In-isolate sliding windows for every model (RPM). */
const memRecent = new Map<string, number[]>();
/** In-isolate daily counts for every model (only a floor; other isolates also call). */
let memDay = { date: pacificDate(), used: {} as Record<string, number> };

export function resetUsageMemory() {
  memRecent.clear();
  memDay = { date: pacificDate(), used: {} };
}

function emptyDoc(): UsageDoc {
  return { date: pacificDate(), used: {}, recent: {} };
}

export async function loadUsage(kv: KVLike): Promise<UsageDoc> {
  try {
    const raw = await kv.get(KV_KEYS.usage);
    if (raw) {
      const d = JSON.parse(raw) as UsageDoc;
      if (d && d.date === pacificDate()) return { date: d.date, used: d.used ?? {}, recent: d.recent ?? {} };
    }
  } catch {
    /* ignore */
  }
  return emptyDoc();
}

function rollMem() {
  const today = pacificDate();
  if (memDay.date !== today) memDay = { date: today, used: {} };
}

/** Calls made to this model today as far as we know (max of KV doc and this isolate). */
export function usedToday(doc: UsageDoc, id: string): number {
  rollMem();
  return Math.max(doc.used[id] ?? 0, memDay.used[id] ?? 0);
}

/**
 * Timestamps of calls in the last minute. Scarce models: the KV doc (this isolate's own calls are
 * written into it too). Others: this isolate's memory (single-user app; one isolate serves most calls).
 */
export function recentCalls(doc: UsageDoc, m: ModelSpec, now = Date.now()): number[] {
  const src = m.scarce ? doc.recent[m.id] ?? [] : memRecent.get(m.id) ?? [];
  return src.filter((t) => now - t < WINDOW_MS).sort((a, b) => a - b);
}

/**
 * How long to wait before this model has a free RPM slot: 0 = go now.
 * Returns Infinity when the model has no known RPM (never blocks).
 */
export function rpmWaitMs(doc: UsageDoc, m: ModelSpec, now = Date.now()): number {
  if (!m.rpm || m.rpm <= 0) return 0;
  const r = recentCalls(doc, m, now);
  if (r.length < m.rpm) return 0;
  // the call that must leave the 60-s window before a slot frees up
  return Math.max(0, r[r.length - m.rpm] + WINDOW_MS - now + 50);
}

/** Multiset union: a timestamp present n times in either list is kept max(n_a, n_b) times. */
function mergeTimes(a: number[], b: number[]): number[] {
  const count = (xs: number[]) => xs.reduce((m, x) => m.set(x, (m.get(x) ?? 0) + 1), new Map<number, number>());
  const ca = count(a);
  const cb = count(b);
  const out: number[] = [];
  for (const k of new Set([...ca.keys(), ...cb.keys()])) for (let i = 0; i < Math.max(ca.get(k) ?? 0, cb.get(k) ?? 0); i++) out.push(k);
  return out.sort((x, y) => x - y);
}

/** Record one call that is about to be sent. Persists to KV only for scarce models. */
export async function noteCall(kv: KVLike, doc: UsageDoc, m: ModelSpec, now = Date.now()): Promise<void> {
  rollMem();
  memDay.used[m.id] = (memDay.used[m.id] ?? 0) + 1;
  const mr = (memRecent.get(m.id) ?? []).filter((t) => now - t < WINDOW_MS);
  mr.push(now);
  memRecent.set(m.id, mr);
  if (!m.scarce) return;
  // Fresh read-merge-write narrows the race with another isolate (KV is eventually consistent).
  const cur = await loadUsage(kv);
  if (doc.date !== cur.date) Object.assign(doc, emptyDoc());
  const ids = new Set([...Object.keys(doc.used), ...Object.keys(cur.used), ...Object.keys(doc.recent), ...Object.keys(cur.recent)]);
  for (const k of ids) {
    doc.used[k] = Math.max(doc.used[k] ?? 0, cur.used[k] ?? 0);
    doc.recent[k] = mergeTimes(doc.recent[k] ?? [], cur.recent[k] ?? []).filter((t) => now - t < WINDOW_MS).sort((a, b) => a - b);
  }
  doc.used[m.id] = (doc.used[m.id] ?? 0) + 1;
  doc.recent[m.id] = [...(doc.recent[m.id] ?? []), now];
  try {
    await kv.put(KV_KEYS.usage, JSON.stringify(doc), { expirationTtl: 2 * 24 * 3600 });
    recordKvWrite();
  } catch {
    /* KV write limit: memory still counts */
  }
}

/** Per-model usage for Reports: used today and the estimated daily limit. */
export async function usageSummary(kv: KVLike, models: ModelSpec[], statsUsed: (id: string) => number) {
  const doc = await loadUsage(kv);
  return models.map((m) => ({
    id: m.id,
    used_today: Math.max(usedToday(doc, m.id), statsUsed(m.id)),
    est_limit: m.est_limit,
    rpm: m.rpm ?? null,
    scarce: !!m.scarce,
  }));
}
