// Daily per-model counters + last classified errors, stored in ONE KV key and written in
// coalesced batches. Reason: Workers Free allows only 1,000 KV writes/day, and the user runs
// ~800 translations/day. Counters are estimates (KV is eventually consistent; a few increments
// can be lost if two isolates flush at once or an isolate is evicted before flushing).
// Privacy: never stores user text — only model, kind, status, latency, sizes.

import { KV_KEYS, LIMITS } from "./config";
import type { KVLike } from "./env";
import type { ClassifiedError } from "./errors";
import { pacificDate } from "./util";

export interface ModelDay {
  ok: number;
  errors: number;
  by_kind: Record<string, number>;
  input_tokens: number;
  output_tokens: number;
  latency_ms_sum: number;
  /** Successful calls per endpoint (translate / analyze / explain / health). */
  by_endpoint_ok?: Record<string, number>;
}

export interface ErrorEntry {
  time: string;
  model: string | null;
  endpoint: string;
  kind: string;
  http_status: number | null;
  message_raw: string;
}

export interface StatsDoc {
  date: string; // Pacific date (quota day)
  models: Record<string, ModelDay>;
  requests: Record<string, number>;
  cache_hits: number;
  kv_writes: number;
  last_errors: ErrorEntry[];
}

function emptyDoc(date: string): StatsDoc {
  return { date, models: {}, requests: {}, cache_hits: 0, kv_writes: 0, last_errors: [] };
}

function emptyModel(): ModelDay {
  return { ok: 0, errors: 0, by_kind: {}, input_tokens: 0, output_tokens: 0, latency_ms_sum: 0 };
}

// ---- per-isolate buffer ----
let pending: StatsDoc = emptyDoc(pacificDate());
let lastFlush = 0;
let dirty = false;

export function resetStatsBuffer() {
  pending = emptyDoc(pacificDate());
  lastFlush = 0;
  dirty = false;
}

function rollPending() {
  const today = pacificDate();
  if (pending.date !== today) {
    // keep un-flushed errors, drop yesterday's counters
    pending = { ...emptyDoc(today), last_errors: pending.last_errors };
  }
}

export function recordCall(model: string, endpoint: string, ok: boolean, err?: ClassifiedError, usage?: { input_tokens: number; output_tokens: number }, latency = 0) {
  rollPending();
  const m = (pending.models[model] ??= emptyModel());
  if (ok) {
    m.ok++;
    const be = (m.by_endpoint_ok ??= {});
    be[endpoint] = (be[endpoint] ?? 0) + 1;
  } else m.errors++;
  if (err) {
    m.by_kind[err.kind] = (m.by_kind[err.kind] ?? 0) + 1;
    recordError(model, endpoint, err);
  }
  if (usage) {
    m.input_tokens += usage.input_tokens;
    m.output_tokens += usage.output_tokens;
  }
  m.latency_ms_sum += latency;
  dirty = true;
}

export function recordError(model: string | null, endpoint: string, err: ClassifiedError) {
  pending.last_errors.push({
    time: new Date().toISOString(),
    model,
    endpoint,
    kind: err.kind,
    http_status: err.http_status,
    message_raw: err.message_raw.slice(0, 200),
  });
  if (pending.last_errors.length > LIMITS.lastErrorsKept) pending.last_errors.splice(0, pending.last_errors.length - LIMITS.lastErrorsKept);
  dirty = true;
}

export function recordRequest(endpoint: string) {
  rollPending();
  pending.requests[endpoint] = (pending.requests[endpoint] ?? 0) + 1;
  dirty = true;
}

export function recordCacheHit() {
  rollPending();
  pending.cache_hits++;
  dirty = true;
}

/** Count a KV write we made (for the free-plan write budget). */
export function recordKvWrite(n = 1) {
  rollPending();
  pending.kv_writes += n;
  dirty = true;
}

function merge(base: StatsDoc, add: StatsDoc): StatsDoc {
  const out: StatsDoc = JSON.parse(JSON.stringify(base));
  if (add.date === out.date) {
    for (const [id, m] of Object.entries(add.models)) {
      const t = (out.models[id] ??= emptyModel());
      t.ok += m.ok;
      t.errors += m.errors;
      t.input_tokens += m.input_tokens;
      t.output_tokens += m.output_tokens;
      t.latency_ms_sum += m.latency_ms_sum;
      if (m.by_endpoint_ok) {
        const be = (t.by_endpoint_ok ??= {});
        for (const [k, v] of Object.entries(m.by_endpoint_ok)) be[k] = (be[k] ?? 0) + v;
      }
      for (const [k, v] of Object.entries(m.by_kind)) t.by_kind[k] = (t.by_kind[k] ?? 0) + v;
    }
    for (const [k, v] of Object.entries(add.requests)) out.requests[k] = (out.requests[k] ?? 0) + v;
    out.cache_hits += add.cache_hits;
    out.kv_writes += add.kv_writes;
  }
  out.last_errors = [...out.last_errors, ...add.last_errors]
    .sort((a, b) => a.time.localeCompare(b.time))
    .slice(-LIMITS.lastErrorsKept);
  return out;
}

async function readDoc(kv: KVLike): Promise<StatsDoc> {
  const today = pacificDate();
  try {
    const raw = await kv.get(KV_KEYS.stats);
    if (raw) {
      const d = JSON.parse(raw) as StatsDoc;
      if (d.date === today) return d;
      return { ...emptyDoc(today), last_errors: d.last_errors ?? [] };
    }
  } catch {
    /* ignore */
  }
  return emptyDoc(today);
}

/** Stored stats + this isolate's un-flushed deltas. */
export async function readStats(kv: KVLike): Promise<StatsDoc> {
  rollPending();
  return merge(await readDoc(kv), pending);
}

/** Flush if forced or the coalescing window elapsed. Never throws. */
export async function flushStats(kv: KVLike, flushMs: number, force = false): Promise<boolean> {
  if (!dirty) return false;
  const now = Date.now();
  if (!force && now - lastFlush < flushMs) return false;
  const snapshot = pending;
  pending = emptyDoc(pacificDate());
  dirty = false;
  lastFlush = now;
  try {
    snapshot.kv_writes += 1; // this write
    const doc = merge(await readDoc(kv), snapshot);
    await kv.put(KV_KEYS.stats, JSON.stringify(doc));
    return true;
  } catch {
    // put back so nothing is lost (e.g. KV daily write limit hit)
    pending = merge(snapshot, pending);
    dirty = true;
    return false;
  }
}

export async function kvWritesToday(kv: KVLike): Promise<number> {
  return (await readStats(kv)).kv_writes;
}
