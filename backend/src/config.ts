// Central configuration and defaults. Everything here can be overridden at runtime
// (router via KV `cfg:router`, limits via wrangler [vars]).

export const VERSION = "1.0.0";
/** Bump whenever prompts change in a way that should invalidate cached translations. */
export const PROMPT_VERSION = "p4";

export const GEMINI_BASE = "https://generativelanguage.googleapis.com/v1beta";

export interface ModelSpec {
  /** Stable id used in stats/health ("gemini-3.1-flash-lite"). */
  id: string;
  provider: "gemini";
  /** Model name used in the API path. */
  model: string;
  /** Rough free-tier requests/day, for the Reports screen. */
  est_limit: number;
  /** Supports responseMimeType=application/json + responseSchema. Auto-downgraded on a 400. */
  json_schema: boolean;
  /** Supports systemInstruction. Auto-downgraded on a 400. */
  system_instruction: boolean;
  /** Sampling temperature; undefined = model default (recommended for Gemini 3.x). */
  temperature?: number;
  /** Max output tokens for big jobs. */
  max_output_tokens: number;
}

export const DEFAULT_MODELS: ModelSpec[] = [
  {
    id: "gemini-3.1-flash-lite",
    provider: "gemini",
    model: "gemini-3.1-flash-lite",
    est_limit: 500,
    json_schema: true,
    system_instruction: true,
    max_output_tokens: 16384,
  },
  {
    id: "gemma-4-31b-it",
    provider: "gemini",
    model: "gemma-4-31b-it",
    est_limit: 14400,
    json_schema: false,
    system_instruction: false,
    temperature: 0.4,
    max_output_tokens: 8192,
  },
  {
    id: "gemma-4-26b-a4b-it",
    provider: "gemini",
    model: "gemma-4-26b-a4b-it",
    est_limit: 14400,
    json_schema: false,
    system_instruction: false,
    temperature: 0.4,
    max_output_tokens: 8192,
  },
  {
    id: "gemini-3.5-flash-lite",
    provider: "gemini",
    model: "gemini-3.5-flash-lite",
    est_limit: 500,
    json_schema: true,
    system_instruction: true,
    max_output_tokens: 16384,
  },
];

export const LIMITS = {
  /** Max chars of a single translate request. */
  maxTextChars: 20000,
  /** Target max chars per chunk (ARCHITECTURE: ≤ ~1800). */
  chunkChars: 4000, // raised from 1800 to fit ~800 long texts/day into free quota (≈1 call per text)
  /** Smaller chunks when a literal translation is also requested (output roughly doubles). */
  chunkCharsWithLiteral: 2000,
  /** Context carried from the previous chunk (each side). */
  contextChars: 600,
  maxSentenceChars: 600,
  maxAnalyzeChars: 400,
  /** Tries per model on retryable errors (503 / timeout / 5xx / bad output). */
  triesPerModel: 2,
  backoffBaseMs: 700,
  translateTimeoutMs: 90000,
  smallTimeoutMs: 30000,
  healthTimeoutMs: 12000,
  healthCacheMs: 60000,
  /** Fetch subrequests to Google per incoming request (Workers Free hard limit: 50). */
  maxUpstreamCalls: 45,
  cacheTtlSec: 30 * 24 * 3600,
  statsFlushMs: 60000,
  kvWriteBudget: 900,
  lastErrorsKept: 30,
  /** Authenticated requests per minute per isolate. */
  rateLimitPerMin: 90,
};

export const KV_KEYS = {
  geminiKey: "cfg:gemini_key",
  tokenHash: "cfg:token_hash",
  router: "cfg:router",
  routerState: "state:router",
  stats: "stats:current",
  healthLast: "health:last",
  cachePrefix: "tr:",
};
