// GET /v1/health — live per-model probe (one tiny call per model), cached ~60s per isolate
// and in KV, so opening the Reports screen repeatedly does not burn quota.
// Models already known to be out of daily quota are NOT probed.

import { KV_KEYS, LIMITS, type ModelSpec } from "./config";
import type { KVLike } from "./env";
import { makeError, ProviderError, type ClassifiedError } from "./errors";
import { buildHealthPrompt } from "./prompts";
import type { Provider } from "./providers/types";
import { isCooling, loadRouterState } from "./router";
import { readStats, recordCall, recordKvWrite } from "./stats";
import { TTS_MODELS, ttsModelFallbacks } from "./tts";
import { loadUsage, usedToday } from "./usage";

export interface ProviderHealth {
  id: string;
  model: string;
  status: "ok" | "error";
  latency_ms: number | null;
  error: { kind: string; http_status: number | null; message_fa: string; fix_fa: string; message_raw: string } | null;
  quota: { used_today: number; est_limit: number; translations_today: number };
  probed: boolean;
  label_fa: string;
  scarce: boolean;
}

let memo: { at: number; body: any } | null = null;
export function resetHealthCache() {
  memo = null;
}

function errOut(e: ClassifiedError) {
  return { kind: e.kind, http_status: e.http_status, message_fa: e.message_fa, fix_fa: e.fix_fa, message_raw: e.message_raw };
}

export async function handleHealth(kv: KVLike, provider: Provider | null, models: ModelSpec[], opts: { force?: boolean; live?: boolean } = {}) {
  const now = Date.now();
  if (!opts.force && memo && now - memo.at < LIMITS.healthCacheMs) return { ...memo.body, cached: true };
  if (!opts.force) {
    try {
      const raw = await kv.get(KV_KEYS.healthLast);
      if (raw) {
        const b = JSON.parse(raw);
        if (now - Date.parse(b.checked_at) < LIMITS.healthCacheMs) {
          memo = { at: Date.parse(b.checked_at), body: b };
          return { ...b, cached: true };
        }
      }
    } catch {
      /* ignore */
    }
  }

  const state = await loadRouterState(kv);
  const usageNow = await loadUsage(kv);
  const live = opts.live !== false;
  const results: ProviderHealth[] = await Promise.all(
    models.map(async (m): Promise<ProviderHealth> => {
      const base = { id: m.id, model: m.model, label_fa: m.label_fa ?? m.id, scarce: !!m.scarce, quota: { used_today: 0, est_limit: m.est_limit, translations_today: 0 } };
      if (!provider) return { ...base, status: "error", latency_ms: null, error: errOut(makeError("no_key", "no Gemini key stored")), probed: false };
      if ((state.exhausted[m.id] ?? 0) > now || isCooling(m.id)) {
        return { ...base, status: "error", latency_ms: null, error: errOut(makeError("quota_exhausted", "known exhausted / cooling down; not probed", 429)), probed: false };
      }
      if (m.scarce && usedToday(usageNow, m.id) >= m.est_limit) {
        return { ...base, status: "error", latency_ms: null, error: errOut(makeError("quota_exhausted", `${usedToday(usageNow, m.id)}/${m.est_limit} used today; not probed`, 429)), probed: false };
      }
      // Scarce models (≈20 requests/day) are never probed live: a probe would burn real quota.
      if (!live || m.scarce) return { ...base, status: "ok", latency_ms: null, error: null, probed: false };
      const t0 = Date.now();
      try {
        const r = await provider.translate(buildHealthPrompt(), m, { timeoutMs: LIMITS.healthTimeoutMs, maxOutputTokens: 64, plainText: true });
        recordCall(m.id, "health", true, undefined, r.usage, r.latency_ms);
        return { ...base, status: "ok", latency_ms: r.latency_ms, error: null, probed: true };
      } catch (e) {
        const err = e instanceof ProviderError ? e.info : makeError("unknown", String(e));
        // A 200 with empty/truncated text still proves the model is up and answering.
        if (err.kind === "bad_output") {
          recordCall(m.id, "health", true);
          return { ...base, status: "ok", latency_ms: Date.now() - t0, error: null, probed: true };
        }
        recordCall(m.id, "health", false, err);
        return { ...base, status: "error", latency_ms: Date.now() - t0, error: errOut(err), probed: true };
      }
    }),
  );

  const stats = await readStats(kv);
  const usage = await loadUsage(kv);
  for (const r of results) {
    const s = stats.models[r.id];
    // Calls that reached Google (rejected 429s are not billed, but count them as an upper bound).
    r.quota.used_today = Math.max(s ? s.ok + s.errors : 0, usedToday(usage, r.id));
    r.quota.translations_today = s?.by_endpoint_ok?.translate ?? 0;
  }
  const okCount = results.filter((r) => r.status === "ok").length;
  const overall = okCount === results.length ? "ok" : okCount > 0 ? "degraded" : "down";
  const body = {
    overall,
    checked_at: new Date().toISOString(),
    providers: results,
    last_errors: stats.last_errors.slice().reverse(),
    stats_today: { date_pacific: stats.date, requests: stats.requests, cache_hits: stats.cache_hits, kv_writes_est: stats.kv_writes },
    voice: voiceSection(stats),
    cached: false,
  };
  memo = { at: now, body };
  try {
    await kv.put(KV_KEYS.healthLast, JSON.stringify(body), { expirationTtl: 300 });
    recordKvWrite();
  } catch {
    /* ignore */
  }
  return body;
}

/** Reports → voice: online TTS engines with today's calls, errors by kind, quota state and model fallbacks. */
export function voiceSection(stats: Awaited<ReturnType<typeof readStats>>) {
  const engines = TTS_MODELS.map((m) => {
    const s = stats.models[m];
    return { model: m, ok_today: s?.ok ?? 0, errors_today: s?.errors ?? 0, by_kind: s?.by_kind ?? {}, quota_exhausted: (s?.by_kind?.quota_exhausted ?? 0) > 0 };
  });
  return {
    engines,
    tts_requests_today: stats.requests?.tts ?? 0,
    converse_requests_today: stats.requests?.converse ?? 0,
    // speech input: the phone's recognizer (free) vs the optional Gemini audio fallback; typed text
    stt_today: { device: stats.requests?.converse_device ?? 0, gemini: stats.requests?.converse_gemini ?? 0, typed: stats.requests?.converse_typed ?? 0 },
    model_fallbacks_isolate: ttsModelFallbacks(),
    note_fa: "صداهای آفلاین (VOICEVOX داخل برنامه و صدای گوشی) و تشخیص گفتار گوشی سهمیه ندارند؛ هر مکالمه فقط یک درخواست ترجمه حساب می‌شود.",
  };
}
