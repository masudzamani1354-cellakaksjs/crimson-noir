// Model router: tries models in order with per-kind policies.
//  • 429 per-day quota  → model marked exhausted until next midnight Pacific (KV, shared)
//  • 429 per-minute     → short in-memory cooldown, next model
//  • 503 / timeout / 5xx / unparseable output → backoff, 2 tries, then next model
//  • safety block       → next model (never alter the text)
//  • invalid key / region blocked / no key → stop immediately (no model can succeed)
//  • truncated output   → stop; caller splits the chunk

import { DEFAULT_MODELS, KV_KEYS, LIMITS, type ModelSpec } from "./config";
import type { KVLike } from "./env";
import { KINDS, makeError, mostRelevant, ProviderError, type ClassifiedError, type ErrorKind } from "./errors";
import type { CallOpts, Prompt, Provider, ProviderResult } from "./providers/types";
import { recordCall, recordKvWrite } from "./stats";
import { nextPacificMidnight, sleep as realSleep } from "./util";

export interface RouterState {
  exhausted: Record<string, number>; // model id → epoch ms until which it is skipped
}

/** Per-isolate short cooldowns (per-minute 429, repeated 503) with the reason. */
const cooldowns = new Map<string, number>();
const cooldownKind = new Map<string, ErrorKind>();
export function resetCooldowns() {
  cooldowns.clear();
  cooldownKind.clear();
}
function coolDown(modelId: string, until: number, kind: ErrorKind) {
  cooldowns.set(modelId, until);
  cooldownKind.set(modelId, kind);
}

export class RouterError extends Error {
  constructor(public final: ClassifiedError, public errors: ClassifiedError[]) {
    super(`${final.kind}: ${final.message_raw}`);
  }
}

export interface Budget {
  remaining: number;
}

export interface RouterDeps {
  kv: KVLike;
  provider: Provider;
  models: ModelSpec[];
  budget: Budget;
  endpoint: string;
  sleep?: (ms: number) => Promise<void>;
  backoffBaseMs?: number;
  triesPerModel?: number;
}

export interface RouterSuccess<T> {
  value: T;
  model: ModelSpec;
  result: ProviderResult;
  errors: ClassifiedError[];
}

/** Router order from KV `cfg:router`: ["model-id", ...] or [{id, model, ...overrides}], else defaults. */
export async function loadModels(kv: KVLike): Promise<ModelSpec[]> {
  try {
    const raw = await kv.get(KV_KEYS.router);
    if (!raw) return DEFAULT_MODELS;
    const arr = JSON.parse(raw);
    if (!Array.isArray(arr) || !arr.length) return DEFAULT_MODELS;
    const out: ModelSpec[] = [];
    for (const item of arr) {
      if (typeof item === "string") {
        const known = DEFAULT_MODELS.find((m) => m.id === item || m.model === item);
        out.push(known ?? { id: item, provider: "gemini", model: item, est_limit: 500, json_schema: true, system_instruction: !item.startsWith("gemma"), max_output_tokens: 8192 });
      } else if (item && typeof item === "object" && typeof item.model === "string") {
        const known = DEFAULT_MODELS.find((m) => m.model === item.model);
        out.push({ ...(known ?? { id: item.model, provider: "gemini", model: item.model, est_limit: 500, json_schema: true, system_instruction: true, max_output_tokens: 8192 }), ...item, provider: "gemini" });
      }
    }
    return out.length ? out : DEFAULT_MODELS;
  } catch {
    return DEFAULT_MODELS;
  }
}

export async function loadRouterState(kv: KVLike): Promise<RouterState> {
  try {
    const raw = await kv.get(KV_KEYS.routerState);
    if (raw) {
      const s = JSON.parse(raw) as RouterState;
      const now = Date.now();
      for (const [k, v] of Object.entries(s.exhausted ?? {})) if (v <= now) delete s.exhausted[k];
      return { exhausted: s.exhausted ?? {} };
    }
  } catch {
    /* ignore */
  }
  return { exhausted: {} };
}

async function markExhausted(kv: KVLike, modelId: string) {
  try {
    const s = await loadRouterState(kv);
    const until = nextPacificMidnight();
    s.exhausted[modelId] = until;
    const ttl = Math.max(60, Math.ceil((until - Date.now()) / 1000) + 60);
    await kv.put(KV_KEYS.routerState, JSON.stringify(s), { expirationTtl: ttl });
    recordKvWrite();
  } catch {
    /* KV write limit hit: in-memory cooldown still applies */
  }
  coolDown(modelId, nextPacificMidnight(), "quota_exhausted");
}

export function isCooling(modelId: string): boolean {
  const until = cooldowns.get(modelId);
  return !!until && until > Date.now();
}

export interface RouterEvent {
  model: string;
  kind: string;
  http_status: number | null;
  detail: string | null;
}

export class Router {
  /** Failed attempts during this request (privacy-safe; returned to the app as `router_events`). */
  events: RouterEvent[] = [];
  private sleep: (ms: number) => Promise<void>;
  private state: RouterState | null = null;
  constructor(private d: RouterDeps) {
    this.sleep = d.sleep ?? realSleep;
  }

  async exhaustedNow(): Promise<RouterState> {
    if (!this.state) this.state = await loadRouterState(this.d.kv);
    return this.state;
  }

  /**
   * Run a prompt through the router. `parse` turns model text into T or returns undefined
   * (→ bad_output, retried). Throws RouterError when every model failed.
   */
  async run<T>(prompt: Prompt, parse: (text: string) => T | undefined, opts: CallOpts, onlyModel?: string): Promise<RouterSuccess<T>> {
    const errors: ClassifiedError[] = [];
    const state = await this.exhaustedNow();
    const tries = this.d.triesPerModel ?? LIMITS.triesPerModel;
    const base = this.d.backoffBaseMs ?? LIMITS.backoffBaseMs;
    const models = onlyModel ? this.d.models.filter((m) => m.id === onlyModel) : this.d.models;
    let skipped = 0;
    const cooledOnly: ModelSpec[] = [];

    for (const model of models) {
      if ((state.exhausted[model.id] ?? 0) > Date.now()) {
        skipped++;
        errors.push(makeError("quota_exhausted", `${model.id} skipped (daily quota exhausted)`, null, "skipped"));
        continue;
      }
      if (isCooling(model.id)) {
        skipped++;
        cooledOnly.push(model);
        errors.push(makeError(cooldownKind.get(model.id) ?? "model_overloaded", `${model.id} skipped (cooling down)`, null, "skipped"));
        continue;
      }
      const r = await this.tryModel(model, prompt, parse, opts, tries, base, state, errors);
      if (r) return r;
    }
    // Everything usable was only cooling down (e.g. a burst of 503s on an earlier chunk):
    // give each such model one more chance rather than failing the whole chunk outright.
    if (skipped === models.length && cooledOnly.length) {
      for (const model of cooledOnly) {
        const r = await this.tryModel(model, prompt, parse, opts, 1, base, state, errors);
        if (r) return r;
      }
      skipped = 0;
    }
    const real = errors.filter((e) => e.detail !== "skipped");
    const final = skipped === models.length
      ? makeError("quota_exhausted", "all models exhausted for today", 429, "all_skipped")
      : mostRelevant(real.length ? real : errors);
    throw new RouterError(final, errors);
  }

  private async tryModel<T>(
    model: ModelSpec, prompt: Prompt, parse: (text: string) => T | undefined, opts: CallOpts,
    tries: number, base: number, state: RouterState, errors: ClassifiedError[],
  ): Promise<RouterSuccess<T> | null> {
    {
      for (let t = 0; t < tries; t++) {
        if (this.d.budget.remaining <= 0) {
          const e = makeError("unknown", "per-request upstream call budget exhausted", null, "budget");
          e.message_fa = "تعداد تلاش‌های ناموفق این درخواست از سقف مجاز سرور گذشت.";
          e.fix_fa = "چند دقیقه بعد دوباره امتحان کنید یا متن را کوتاه‌تر بفرستید.";
          errors.push(e);
          throw new RouterError(e, errors);
        }
        let err: ClassifiedError;
        const tCall = Date.now();
        try {
          this.d.budget.remaining--;
          const result = await this.d.provider.translate(prompt, model, opts);
          const value = parse(result.text);
          if (value !== undefined) {
            recordCall(model.id, this.d.endpoint, true, undefined, result.usage, result.latency_ms);
            return { value, model, result, errors };
          }
          err = makeError("bad_output", `unparseable/invalid output (${result.text.length} chars)`, 200, "unparseable");
          recordCall(model.id, this.d.endpoint, false, err, result.usage, result.latency_ms);
        } catch (e) {
          err = e instanceof ProviderError ? e.info : makeError("unknown", String((e as Error)?.message ?? e));
          recordCall(model.id, this.d.endpoint, false, err);
        }
        errors.push({ ...err, message_raw: `[${model.id}] ${err.message_raw}` });
        this.events.push({ model: model.id, kind: err.kind, http_status: err.http_status, detail: err.detail ?? null });

        if (err.kind === "bad_output" && err.detail === "truncated") throw new RouterError(err, errors);
        if (!KINDS[err.kind].try_next && !KINDS[err.kind].retry_same) throw new RouterError(err, errors);
        if (err.kind === "quota_exhausted") {
          if (err.detail === "per_day") {
            await markExhausted(this.d.kv, model.id);
            state.exhausted[model.id] = nextPacificMidnight();
          } else coolDown(model.id, Date.now() + (err.retry_after_ms ?? 60000), "quota_exhausted");
          break;
        }
        if (err.kind === "safety_block") break;
        // Same-model retry only when the failure came back fast. Live observation (2026-12-19): Gemma's
        // 503 "high demand" answers take 15–27 s, and a timeout already cost the full timeout, so
        // retrying those would double the wait — go to the next model instead.
        const slow = Date.now() - tCall > 5000;
        const retryable = KINDS[err.kind].retry_same && err.kind !== "timeout" && !(err.kind === "model_overloaded" && slow);
        if (retryable && t + 1 < tries) {
          await this.sleep(base * 2 ** t);
          continue;
        }
        // Skip an overloaded model for 2 minutes in this isolate (later chunks/requests don't re-wait).
        if (err.kind === "model_overloaded") coolDown(model.id, Date.now() + 120000, "model_overloaded");
        break;
      }
    }
    return null;
  }
}
