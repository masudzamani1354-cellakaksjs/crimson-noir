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
import { handleDictBatch } from "./dict_batch";
import { verifyGithubOidc } from "./gh_oidc";
import { handleHealth } from "./health";
import { handleRouterConfig } from "./routercfg";
import { handleReadings } from "./readings";
import { handleLearn } from "./learn";
import { handleExplainIdiom } from "./explain_idiom";
import { handleAssistant, handleAssistantStream } from "./assistant";
import { handlePronFeedback } from "./pron_feedback";
import { handleAppUpdate } from "./app_update";
import { handleAsrModel } from "./asr_models";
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

    // Downloadable packs («بسته‌های دانلودی»: the Irodori-TTS clips of the dialogues; the «اصطلاحات» slang packs
    // slang-ja / slang-fa): public, read-only. Stored base64 in KV under pack:<name>; optional packmeta:<name> =
    // {"version", "sha256", "bytes", "content_type"} (written with the pack by tools/slang/upload_packs.sh) lets the
    // app check for a newer version without downloading the pack (GET /v1/packs/<name>/meta). The app checks the
    // SHA-256 it gets from the meta (slang) or ships with (Irodori).
    const pm = /^\/v1\/packs\/([a-z0-9][a-z0-9-]{0,39})(\/meta)?$/.exec(path);
    if (pm && req.method === "GET") {
      const name = pm[1];
      type PackMeta = { version?: number; sha256?: string; bytes?: number; content_type?: string };
      const readMeta = async (): Promise<PackMeta | null> => {
        try {
          const m = await kv.get(`packmeta:${name}`);
          return m ? (JSON.parse(m) as PackMeta) : null;
        } catch {
          return null;
        }
      };
      const meta = await readMeta();
      if (pm[2]) {
        if (!meta || typeof meta.version !== "number" || typeof meta.sha256 !== "string") {
          const e = makeError("not_found", `no meta for pack ${name}`);
          e.message_fa = "اطلاعات نسخه‌ی این بسته روی سرور نیست.";
          return json(errorBody(e, requestId), 404);
        }
        return new Response(JSON.stringify({ name, version: meta.version, sha256: meta.sha256, bytes: meta.bytes ?? null }), {
          status: 200,
          headers: { "content-type": "application/json; charset=utf-8", "cache-control": "public, max-age=300" },
        });
      }
      const b64 = await kv.get(`pack:${name}`);
      if (!b64) {
        const e = makeError("not_found", `no pack ${name}`);
        e.message_fa = "این بسته روی سرور نیست.";
        return json(errorBody(e, requestId), 404);
      }
      const bin = atob(b64);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      const headers: Record<string, string> = {
        "content-type": meta?.content_type || "application/x-tar",
        "cache-control": meta ? "public, max-age=300" : "public, max-age=86400",
      };
      if (meta?.version != null) headers["x-pack-version"] = String(meta.version);
      if (meta?.sha256) headers["x-pack-sha256"] = meta.sha256;
      return new Response(bytes, { status: 200, headers });
    }

    // In-app updater (app_update.ts): Release `latest` info + APK / desktop files streamed with Range. Public.
    if (path.startsWith("/v1/app/")) {
      const r = await handleAppUpdate(req, path, kv, o.fetchFn ?? ((u, i) => fetch(u, i)));
      if (r) return r;
    }
    // Offline speech-recognition model files (asr_models.ts), streamed with Range. Public.
    if (path.startsWith("/v1/asr/model/")) {
      const r = await handleAsrModel(req, path, o.fetchFn ?? ((u, i) => fetch(u, i)));
      if (r) return r;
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

    const known = ["/v1/health", "/v1/translate", "/v1/analyze", "/v1/dictionary/explain", "/v1/dictionary/batch", "/v1/router", "/v1/readings", "/v1/tts", "/v1/converse", "/v1/tts-neural", "/v1/learn", "/v1/explain_idiom", "/v1/assistant", "/v1/pron_feedback"];
    if (!known.includes(path)) {
      const e = makeError("not_found", `unknown route ${path}`);
      return json({ ...errorBody(e, requestId), server_version: VERSION }, 404);
    }

    // ---- auth, with the request's other KV reads and the body read side by side ----
    // Workers KV reads cost tens of ms each at the edge; done one after another (token → Gemini key → router
    // order → translation cache → router state → usage) they were most of a cached answer's latency. The Gemini
    // key and router order are only read early when the request carries a token at all (no extra reads for
    // anonymous probes), and are used only after the token checks out.
    const token = req.headers.get("x-cn-token");
    const settle = <T>(p: Promise<T>): Promise<T> => {
      p.catch(() => {}); // awaited later only on the authorised path; never an unhandled rejection meanwhile
      return p;
    };
    const keyP = token && path !== "/v1/router" && path !== "/v1/tts-neural" ? settle(kv.get(KV_KEYS.geminiKey)) : null;
    const modelsP = keyP ? settle(loadModels(kv)) : null;
    const bodyP = req.method === "POST" ? settle(readBody()) : null;
    // The offline pre-translation workflow (dict-fa.yml) authenticates with a GitHub Actions OIDC token instead of
    // the app token; it is accepted on /v1/dictionary/batch only (src/gh_oidc.ts).
    const bearer = path === "/v1/dictionary/batch" ? (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "").trim() : "";
    let authErr;
    if (bearer && !token) {
      const why = await verifyGithubOidc(bearer, o.fetchFn ?? ((u, i) => fetch(u, i)));
      authErr = why ? makeError("unauthorized", `github oidc: ${why}`) : null;
    } else {
      authErr = await checkToken(kv, token, ip);
    }
    if (authErr) return json(errorBody(authErr, requestId), authErr.kind === "no_key" ? 503 : 401);
    if (rateLimited()) {
      const e = makeError("bad_request", "rate limited");
      e.message_fa = "درخواست‌ها بیش از حد سریع است؛ یک دقیقه صبر کنید.";
      return json(errorBody(e, requestId), 429);
    }

    if (path === "/v1/router") {
      recordRequest("router");
      const body = req.method === "GET" ? null : await (bodyP ?? readBody());
      const r = await handleRouterConfig(kv, req.method, body, requestId);
      return finish(json(r.body, r.status));
    }

    if (path === "/v1/tts-neural" && req.method === "POST") {
      recordRequest("tts-neural");
      const body = await bodyP!;
      if (!body) return badJson();
      const r = await handleTtsNeural(body, kv, requestId);
      return finish(json(r.body, r.status));
    }

    const [apiKey, models] = await Promise.all([keyP ?? kv.get(KV_KEYS.geminiKey), modelsP ?? loadModels(kv)]);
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
    const body = await bodyP!;
    if (!body) return badJson();

    const endpoint = path.split("/").pop()!;
    recordRequest(endpoint);
    if (path === "/v1/tts") {
      const r = await handleTts(body, apiKey!, requestId, o.fetchFn, undefined, kv);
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
    }).prefetch(); // router state + usage load while the handler reads its cache

    let r;
    if (path === "/v1/translate") {
      r = await handleTranslate(body, { kv, router, requestId, kvWriteBudget: num(env.KV_WRITE_BUDGET, LIMITS.kvWriteBudget) });
    } else if (path === "/v1/converse") {
      r = await handleConverse(body, router, requestId, { kv, kvWriteBudget: num(env.KV_WRITE_BUDGET, LIMITS.kvWriteBudget) });
    } else if (path === "/v1/readings") {
      r = await handleReadings(body, router, requestId);
    } else if (path === "/v1/learn") {
      r = await handleLearn(body, router, requestId, kv);
    } else if (path === "/v1/assistant" && body.stream === true) {
      const s = await handleAssistantStream(body, router, requestId, { kv, kvWriteBudget: num(env.KV_WRITE_BUDGET, LIMITS.kvWriteBudget), waitUntil: (p) => ctx.waitUntil(p) });
      if (s instanceof Response) return finish(s);
      r = s;
    } else if (path === "/v1/assistant") {
      r = await handleAssistant(body, router, requestId, { kv, kvWriteBudget: num(env.KV_WRITE_BUDGET, LIMITS.kvWriteBudget) });
    } else if (path === "/v1/pron_feedback") {
      r = await handlePronFeedback(body, router, requestId);
    } else if (path === "/v1/explain_idiom") {
      r = await handleExplainIdiom(body, router, requestId, kv);
    } else if (path === "/v1/analyze") {
      r = await handleAnalyze(body, router, requestId);
    } else if (path === "/v1/dictionary/batch") {
      r = await handleDictBatch(body, router, requestId);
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
