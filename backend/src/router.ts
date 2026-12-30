// Model router: tries models in order with per-kind policies.
//  • 429 per-day quota  → model marked exhausted until next midnight Pacific (KV, shared)
//  • 429 per-minute     → wait and retry when Google's retryDelay ≤ 15 s, else short cooldown, next model
//  • own RPM tracking   → model at its RPM limit: wait when a slot frees within 15 s, else next model
//  • scarce models (≈20 RPD) → skipped once today's tracked usage reaches est_limit; translate only
//  • 503 / timeout / 5xx / unparseable output → backoff, 2 tries, then next model
//  • safety block       → next model (never alter the text)
//  • invalid key / region blocked / no key → stop immediately (no model can succeed)
//  • truncated output   → stop; caller splits the chunk

import { DEFAULT_MODELS, KV_KEYS, LIMITS, MODEL_CATALOG, RPM_WAIT_MAX_MS, type ModelSpec } from "./config";
import type { KVLike } from "./env";
import { KINDS, makeError, mostRelevant, ProviderError, type ClassifiedError, type ErrorKind } from "./errors";
import type { CallOpts, Prompt, Provider, ProviderResult } from "./providers/types";
import { recordCall, recordKvWrite } from "./stats";
import { loadUsage, noteCall, rpmWaitMs, usedToday, type UsageDoc } from "./usage";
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
  /** Fidelity issues still present (every model softened; the least-softened answer was used). Empty/undefined = clean. */
  issues?: string[];
}

/**
 * Fidelity check on a parsed answer (SPEC §3 softening detector). Return null when clean, else the issue ids and a
 * hint. A flagged answer is NOT retried on the same model: the router moves to the next model with `hint` appended
 * to the prompt, and falls back to the answer with the fewest issues when every model softens (never an error).
 */
export type FidelityCheck<T> = (value: T) => { issues: string[]; hint: string } | null;

interface Softened<T> {
  best: RouterSuccess<T> | null;
  hint: string | null;
}

function customSpec(model: string): ModelSpec {
  return { id: model, provider: "gemini", model, est_limit: 500, json_schema: !model.startsWith("gemma"), system_instruction: !model.startsWith("gemma"), max_output_tokens: 8192 };
}

/** Resolve one stored router entry ("model-id" or {model, ...overrides}) against the catalog. */
function resolveEntry(item: unknown): ModelSpec | null {
  if (typeof item === "string" && item.trim()) {
    return MODEL_CATALOG.find((m) => m.id === item || m.model === item) ?? customSpec(item.trim());
  }
  if (item && typeof item === "object" && typeof (item as any).model === "string") {
    const it = item as Partial<ModelSpec> & { model: string };
    const known = MODEL_CATALOG.find((m) => m.model === it.model || m.id === it.id);
    return { ...(known ?? customSpec(it.model)), ...it, provider: "gemini" } as ModelSpec;
  }
  return null;
}

/** Router order from KV `cfg:router`: ["model-id", ...], [{model, ...overrides}] or {order: [...]}; else defaults. */
export async function loadModels(kv: KVLike): Promise<ModelSpec[]> {
  try {
    const raw = await kv.get(KV_KEYS.router);
    if (!raw) return DEFAULT_MODELS;
    const j = JSON.parse(raw);
    const arr = Array.isArray(j) ? j : Array.isArray(j?.order) ? j.order : null;
    if (!arr || !arr.length) return DEFAULT_MODELS;
    const out: ModelSpec[] = [];
    for (const item of arr) {
      const m = resolveEntry(item);
      if (m && !out.some((x) => x.id === m.id)) out.push(m);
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
  private state: Promise<RouterState> | null = null;
  private usage: Promise<UsageDoc> | null = null;
  constructor(private d: RouterDeps) {
    this.sleep = d.sleep ?? realSleep;
  }

  /**
   * Start reading the router state and the usage doc from KV now, side by side (and alongside the caller's own
   * reads such as the translation cache), instead of one after the other on the first model call. Both loaders
   * never throw (they fall back to empty docs), so an unawaited prefetch cannot become an unhandled rejection.
   */
  prefetch(): this {
    void this.exhaustedNow();
    void this.usageDoc();
    return this;
  }

  exhaustedNow(): Promise<RouterState> {
    return (this.state ??= loadRouterState(this.d.kv));
  }

  private usageDoc(): Promise<UsageDoc> {
    return (this.usage ??= loadUsage(this.d.kv));
  }

  /** Models allowed on this router's endpoint (scarce models serve only "translate" by default). */
  modelsForEndpoint(): ModelSpec[] {
    return this.d.models.filter((m) => !m.endpoints || m.endpoints.includes(this.d.endpoint));
  }

  /**
   * Run a prompt through the router. `parse` turns model text into T or returns undefined
   * (→ bad_output, retried). Throws RouterError when every model failed.
   */
  async run<T>(prompt: Prompt, parse: (text: string) => T | undefined, opts: CallOpts, onlyModel?: string, check?: FidelityCheck<T>): Promise<RouterSuccess<T>> {
    const errors: ClassifiedError[] = [];
    const soft: Softened<T> = { best: null, hint: null };
    const promptNow = (): Prompt => (soft.hint ? { ...prompt, user: `${prompt.user}\n\nIMPORTANT: ${soft.hint}` } : prompt);
    const state = await this.exhaustedNow();
    const tries = this.d.triesPerModel ?? LIMITS.triesPerModel;
    const base = this.d.backoffBaseMs ?? LIMITS.backoffBaseMs;
    const usage = await this.usageDoc();
    const pool = this.modelsForEndpoint();
    const models = onlyModel ? pool.filter((m) => m.id === onlyModel) : pool;
    let skipped = 0;
    const cooledOnly: ModelSpec[] = [];

    for (const model of models) {
      if (prompt.inline?.length && model.model.startsWith("gemma")) {
        errors.push(makeError("bad_request", `${model.id} skipped (no audio input)`, null, "skipped"));
        continue;
      }
      if ((state.exhausted[model.id] ?? 0) > Date.now()) {
        skipped++;
        errors.push(makeError("quota_exhausted", `${model.id} skipped (daily quota exhausted)`, null, "skipped"));
        continue;
      }
      if (model.scarce && usedToday(usage, model.id) >= model.est_limit) {
        skipped++;
        errors.push(makeError("quota_exhausted", `${model.id} skipped (${usedToday(usage, model.id)}/${model.est_limit} used today)`, null, "skipped"));
        continue;
      }
      if (isCooling(model.id)) {
        skipped++;
        cooledOnly.push(model);
        errors.push(makeError(cooldownKind.get(model.id) ?? "model_overloaded", `${model.id} skipped (cooling down)`, null, "skipped"));
        continue;
      }
      const wait = rpmWaitMs(usage, model);
      if (wait > RPM_WAIT_MAX_MS) {
        errors.push(makeError("quota_exhausted", `${model.id} skipped (per-minute limit, next slot in ${Math.round(wait / 1000)} s)`, null, "skipped"));
        this.events.push({ model: model.id, kind: "rpm_skip", http_status: null, detail: `wait ${wait} ms` });
        continue;
      }
      if (wait > 0) {
        this.events.push({ model: model.id, kind: "rpm_wait", http_status: null, detail: `${wait} ms` });
        await this.sleep(wait);
      }
      const r = await this.tryModel(model, promptNow(), parse, opts, tries, base, state, errors, check, soft);
      if (r) return r;
    }
    // Everything usable was only cooling down (e.g. a burst of 503s on an earlier chunk):
    // give each such model one more chance rather than failing the whole chunk outright.
    if (skipped === models.length && cooledOnly.length) {
      for (const model of cooledOnly) {
        const r = await this.tryModel(model, promptNow(), parse, opts, 1, base, state, errors, check, soft);
        if (r) return r;
      }
      skipped = 0;
    }
    // Every model that answered softened something: use the least-softened answer rather than failing.
    if (soft.best) return { ...soft.best, errors };
    const real = errors.filter((e) => e.detail !== "skipped");
    const final = skipped === models.length
      ? makeError("quota_exhausted", "all models exhausted for today", 429, "all_skipped")
      : mostRelevant(real.length ? real : errors);
    throw new RouterError(final, errors);
  }

  /**
   * Streaming run (POST /v1/assistant with stream): models in the same order and with the same skips as [run], ONE
   * try each (a retry would only add waiting before the first word). [onText] gets the model's text as it arrives.
   * Until the first piece has gone out, any failure moves on to the next model; after that the answer cannot be
   * taken back, so a failure throws a RouterError with `streamed` set. [parse] checks the whole text at the end.
   */
  async runStream<T>(prompt: Prompt, parse: (text: string) => T | undefined, opts: CallOpts & { firstTokenTimeoutMs?: number }, onText: (piece: string) => void): Promise<RouterSuccess<T>> {
    const errors: ClassifiedError[] = [];
    const state = await this.exhaustedNow();
    const usage = await this.usageDoc();
    const models = this.modelsForEndpoint();
    let skipped = 0;
    let streamed = false;
    const fail = (e: ClassifiedError): never => {
      const err = new RouterError(e, errors);
      (err as RouterError & { streamed?: boolean }).streamed = streamed;
      throw err;
    };
    for (const model of models) {
      if ((state.exhausted[model.id] ?? 0) > Date.now() || (model.scarce && usedToday(usage, model.id) >= model.est_limit)) {
        skipped++;
        errors.push(makeError("quota_exhausted", `${model.id} skipped (daily quota)`, null, "skipped"));
        continue;
      }
      if (isCooling(model.id)) {
        skipped++;
        errors.push(makeError(cooldownKind.get(model.id) ?? "model_overloaded", `${model.id} skipped (cooling down)`, null, "skipped"));
        continue;
      }
      const wait = rpmWaitMs(usage, model);
      if (wait > RPM_WAIT_MAX_MS) {
        errors.push(makeError("quota_exhausted", `${model.id} skipped (per-minute limit)`, null, "skipped"));
        continue;
      }
      if (wait > 0) await this.sleep(wait);
      if (this.d.budget.remaining <= 0) break;
      this.d.budget.remaining--;
      let err: ClassifiedError;
      try {
        await noteCall(this.d.kv, usage, model);
        const callOpts = model.timeout_ms ? { ...opts, timeoutMs: Math.min(opts.timeoutMs, model.timeout_ms) } : opts;
        const emit = (piece: string) => {
          streamed = true;
          onText(piece);
        };
        const result = this.d.provider.stream
          ? await this.d.provider.stream(prompt, model, callOpts, emit)
          : await this.d.provider.translate(prompt, model, { ...callOpts, plainText: true }).then((r) => (emit(r.text), r));
        const value = parse(result.text);
        if (value !== undefined) {
          recordCall(model.id, this.d.endpoint, true, undefined, result.usage, result.latency_ms);
          return { value, model, result, errors };
        }
        err = makeError("bad_output", `unparseable/invalid streamed output (${result.text.length} chars)`, 200, "unparseable");
        recordCall(model.id, this.d.endpoint, false, err, result.usage, result.latency_ms);
      } catch (e) {
        err = e instanceof ProviderError ? e.info : makeError("unknown", String((e as Error)?.message ?? e));
        recordCall(model.id, this.d.endpoint, false, err);
      }
      errors.push({ ...err, message_raw: `[${model.id}] ${err.message_raw}` });
      this.events.push({ model: model.id, kind: err.kind, http_status: err.http_status, detail: err.detail ?? null });
      if (streamed) fail(err);
      if (!KINDS[err.kind].try_next && !KINDS[err.kind].retry_same) fail(err);
      if (err.kind === "quota_exhausted") {
        if (err.detail === "per_day") {
          await markExhausted(this.d.kv, model.id);
          state.exhausted[model.id] = nextPacificMidnight();
        } else coolDown(model.id, Date.now() + (err.retry_after_ms ?? 60000), "quota_exhausted");
      } else if (err.kind === "model_overloaded") coolDown(model.id, Date.now() + 120000, "model_overloaded");
    }
    const real = errors.filter((e) => e.detail !== "skipped");
    return fail(skipped === models.length ? makeError("quota_exhausted", "all models exhausted for today", 429, "all_skipped") : mostRelevant(real.length ? real : errors));
  }

  private async tryModel<T>(
    model: ModelSpec, prompt: Prompt, parse: (text: string) => T | undefined, opts: CallOpts,
    tries: number, base: number, state: RouterState, errors: ClassifiedError[],
    check?: FidelityCheck<T>, soft?: Softened<T>,
  ): Promise<RouterSuccess<T> | null> {
    {
      for (let t = 0; t < tries; t++) {
        if (this.d.budget.remaining <= 0) {
          if (soft?.best) return { ...soft.best, errors };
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
          await noteCall(this.d.kv, await this.usageDoc(), model);
          const callOpts = model.timeout_ms ? { ...opts, timeoutMs: Math.min(opts.timeoutMs, model.timeout_ms) } : opts;
          const result = await this.d.provider.translate(prompt, model, callOpts);
          const value = parse(result.text);
          if (value !== undefined) {
            recordCall(model.id, this.d.endpoint, true, undefined, result.usage, result.latency_ms);
            const flagged = check ? check(value) : null;
            if (!flagged || !soft) return { value, model, result, errors };
            // Softened/dropped terms: remember the least-softened answer, go to the next model with a hint.
            this.events.push({ model: model.id, kind: "softened", http_status: 200, detail: flagged.issues.join(",") });
            if (!soft.best || flagged.issues.length < (soft.best.issues?.length ?? Infinity)) {
              soft.best = { value, model, result, errors, issues: flagged.issues };
            }
            soft.hint = flagged.hint;
            return null;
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
            break;
          }
          const ra = err.retry_after_ms ?? 60000;
          if (ra <= RPM_WAIT_MAX_MS && t + 1 < tries) {
            this.events.push({ model: model.id, kind: "rpm_wait", http_status: 429, detail: `${ra} ms` });
            await this.sleep(ra);
            continue;
          }
          coolDown(model.id, Date.now() + ra, "quota_exhausted");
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
