// Crimson Noir API — Cloudflare Worker entry point.

import { FEATURES, KV_KEYS, LIMITS, MIN_APP_VERSION, VERSION } from "./config";
import type { Env, ExecCtx } from "./env";
import { errorBody, makeError } from "./errors";
import { handleAnalyze } from "./analyze";
import { handleConverse } from "./converse";
import { handleTts } from "./tts";
import { handleTtsNeural } from "./tts_neural";
import { checkToken, handleSetup } from "./auth";
import { handleDictionaryExplain } from "./dictionary";
import { handleHealth } from "./health";
import { handleRouterConfig } from "./routercfg";
import { handleReadings } from "./readings";
import { GeminiProvider } from "./providers/gemini";
import type { FetchLike } from "./providers/types";
import { loadModels, Router } from "./router";
import { flushStats, recordRequest } from "./stats";
import { handleTranslate } from "./translate";
import { json, randomId } from "./util";

// Simple per-isolate rate limit (single-user app; protects quota from a stuck client loop).
let windowStart = 0;
let windowCount = 0;
function rateLimited(): boolean {
  const now = Date.now();
  if (now - windowStart > 60000) {
    windowStart = now;
    windowCount = 0;
  }
  return ++windowCount > LIMITS.rateLimitPerMin;
}

const num = (v: string | undefined, d: number) => (v && !isNaN(Number(v)) ? Number(v) : d);

export interface AppOptions {
  fetchFn?: FetchLike;
  sleep?: (ms: number) => Promise<void>;
  backoffBaseMs?: number;
}

export async function handleRequest(req: Request, env: Env, ctx: ExecCtx, o: AppOptions = {}): Promise<Response> {
  const url = new URL(req.url);
  const path = url.pathname.replace(/\/+$/, "") || "/";
  const requestId = randomId();
  const ip = req.headers.get("cf-connecting-ip") ?? "local";
  const kv = env.CN_KV;
  const flushMs = num(env.STATS_FLUSH_MS, LIMITS.statsFlushMs);
  const finish = (r: Response) => {
    ctx.waitUntil(flushStats(kv, flushMs));
    return r;
  };

  try {
    if (req.method === "OPTIONS") return new Response(null, { status: 204 });

    if (path === "/v1/ping" && req.method === "GET") {
      return json({ ok: true, version: VERSION, min_app: MIN_APP_VERSION, features: FEATURES, time: new Date().toISOString() });
    }

    // Downloadable voice packs («بسته‌های دانلودی», e.g. the Irodori-TTS pack of the dialogues): public, read-only.
    // Stored base64 in KV under pack:<name> (uploaded with wrangler after tools/irodori/gen_pack.py); the app checks
    // the SHA-256 it ships with.
    const pm = /^\/v1\/packs\/([a-z0-9][a-z0-9-]{0,39})$/.exec(path);
    if (pm && req.method === "GET") {
      const b64 = await kv.get(`pack:${pm[1]}`);
      if (!b64) {
        const e = makeError("not_found", `no pack ${pm[1]}`);
        e.message_fa = "این بسته روی سرور نیست.";
        return json(errorBody(e, requestId), 404);
      }
      const bin = atob(b64);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      return new Response(bytes, { status: 200, headers: { "content-type": "application/x-tar", "cache-control": "public, max-age=86400" } });
    }

    const readBody = async (): Promise<Record<string, unknown> | null> => {
      try {
        const b = await req.json();
        return b && typeof b === "object" ? (b as Record<string, unknown>) : null;
      } catch {
        return null;
      }
    };
    const badJson = () => {
      const e = makeError("bad_request", "invalid JSON body");
      e.message_fa = "بدنهٔ درخواست JSON معتبر نیست.";
      return json(errorBody(e, requestId), 400);
    };

    if (path === "/v1/setup" && req.method === "POST") {
      const body = await readBody();
      if (!body) return badJson();
      const r = await handleSetup(kv, body, req.headers.get("x-cn-token"), env.SETUP_CODE, ip, requestId, o.fetchFn);
      return finish(json(r.body, r.status));
    }

    const known = ["/v1/health", "/v1/translate", "/v1/analyze", "/v1/dictionary/explain", "/v1/router", "/v1/readings", "/v1/tts", "/v1/converse", "/v1/tts-neural"];
    if (!known.includes(path)) {
      const e = makeError("not_found", `unknown route ${path}`);
      return json({ ...errorBody(e, requestId), server_version: VERSION }, 404);
    }

    // ---- auth ----
    const authErr = await checkToken(kv, req.headers.get("x-cn-token"), ip);
    if (authErr) return json(errorBody(authErr, requestId), authErr.kind === "no_key" ? 503 : 401);
    if (rateLimited()) {
      const e = makeError("bad_request", "rate limited");
      e.message_fa = "درخواست‌ها بیش از حد سریع است؛ یک دقیقه صبر کنید.";
      return json(errorBody(e, requestId), 429);
    }

    if (path === "/v1/router") {
      recordRequest("router");
      const body = req.method === "GET" ? null : await readBody();
      const r = await handleRouterConfig(kv, req.method, body, requestId);
      return finish(json(r.body, r.status));
    }

    if (path === "/v1/tts-neural" && req.method === "POST") {
      recordRequest("tts-neural");
      const body = await readBody();
      if (!body) return badJson();
      const r = await handleTtsNeural(body, kv, requestId);
      return finish(json(r.body, r.status));
    }

    const apiKey = await kv.get(KV_KEYS.geminiKey);
    const models = await loadModels(kv);
    const provider = apiKey ? new GeminiProvider(apiKey, o.fetchFn) : null;

    if (path === "/v1/health" && req.method === "GET") {
      recordRequest("health");
      const body = await handleHealth(kv, provider, models, { force: url.searchParams.get("force") === "1", live: url.searchParams.get("live") !== "0" });
      return finish(json(body));
    }

    if (req.method !== "POST") {
      const e = makeError("bad_request", "method not allowed");
      e.message_fa = "متد درخواست مجاز نیست.";
      return json(errorBody(e, requestId), 405);
    }
    if (!provider) return json(errorBody(makeError("no_key", "no Gemini key stored"), requestId), 503);
    const body = await readBody();
    if (!body) return badJson();

    const endpoint = path.split("/").pop()!;
    recordRequest(endpoint);
    if (path === "/v1/tts") {
      const r = await handleTts(body, apiKey!, requestId, o.fetchFn);
      return finish(json(r.body, r.status));
    }
    const router = new Router({
      kv,
      provider,
      models,
      budget: { remaining: num(env.MAX_UPSTREAM_CALLS, LIMITS.maxUpstreamCalls) },
      endpoint,
      sleep: o.sleep,
      backoffBaseMs: o.backoffBaseMs,
    });

    let r;
    if (path === "/v1/translate") {
      r = await handleTranslate(body, { kv, router, requestId, kvWriteBudget: num(env.KV_WRITE_BUDGET, LIMITS.kvWriteBudget) });
    } else if (path === "/v1/converse") {
      r = await handleConverse(body, router, requestId);
    } else if (path === "/v1/readings") {
      r = await handleReadings(body, router, requestId);
    } else if (path === "/v1/analyze") {
      r = await handleAnalyze(body, router, requestId);
    } else {
      r = await handleDictionaryExplain(body, router, requestId);
    }
    return finish(json(r.body, r.status));
  } catch (e) {
    // Privacy: no user text in logs — only the error class.
    console.log(JSON.stringify({ evt: "unhandled", path, err: String((e as Error)?.name ?? "Error") }));
    return finish(json(errorBody(makeError("unknown", "internal error"), requestId), 500));
  }
}

export default {
  fetch(req: Request, env: Env, ctx: ExecCtx): Promise<Response> {
    return handleRequest(req, env, ctx);
  },
};
