// Central configuration and defaults. Everything here can be overridden at runtime
// (router via KV `cfg:router`, limits via wrangler [vars]).

/** Server version reported by GET /v1/ping. The app compares it with its own minimum (lib/core/server_version.dart);
 * bump it whenever an endpoint the app needs is added or changes shape. 1.2.0: /v1/converse, /v1/readings, /v1/tts,
 * uncensored-rule audit (2026-12-25).
 * 1.2.1: p8 prompts, softening detector (router moves to the next model), truthful notes (2026-12-26).
 * 1.2.2: GET /v1/packs/<name> (downloadable voice packs from KV pack:<name>, e.g. the Irodori dialogue clips) (2026-12-27).
 * 1.2.3: audit-1227 (parallel KV reads, «می» fix, Persian fixer only on Persian fields) + Persian voice in /v1/tts
 * (Edge Dilara/Farid, optional Gemini emotion layer with quota notice) (2026-12-27).
 * 1.2.4: /v1/converse without length/turn limits: rolling memory summary (summary + summary_update), long text split
 * into sentence chunks server-side, KV cache of identical requests, quota notice with reset_at (2026-12-27).
 * 1.2.5: POST /v1/dictionary/batch (offline Persian pre-translation of JMdict glosses, tools/dict_fa; GitHub OIDC auth
 * for dict-fa.yml only); GET /v1/packs/<name>/meta (KV packmeta:<name>: version, sha256, bytes, content type) for the
 * «اصطلاحات» slang packs slang-ja / slang-fa; JSON packs served as application/json (2026-12-27).
 * 1.3.0: POST /v1/learn (split translation, deep meaning, tone lab, sentence DNA, Finglish), both directions (2026-12-27).
 * 1.4.x: explain_lang (Japanese explanations), Japanese-note fidelity. 1.5.0: POST /v1/explain_idiom.
 * 1.7.7: /v1/assistant a5 — "stream": true answers as server-sent events (Gemini streamGenerateContent, first words
 *        while the model writes), the user's on-device memory notes («حافظه» / 「メモリー」) + "remember" suggestions,
 *        static system prompt first for Gemini's implicit prefix cache (2026-12-31).
 * 1.6.0: POST /v1/assistant — the in-scope AI helper «هوش مصنوعی» / 「AI」 (src/assistant.ts) (2026-12-29).
 * 1.7.6: /v1/tts-neural takes boundaries:true and returns Edge's word timings (words: [[text, startMs, endMs]]) for
 *        word-level Persian/Japanese karaoke; cached under ttsnw: (plain requests keep ttsn: keys).
 *        GET /v1/asr/model/<fa.tzf.gz|ja.tzf.gz|silero_vad.onnx.gz> streams the offline speech model (Linux mic).
 * 1.7.4: /v1/assistant a4 — warmer tone, quick_replies, mode "quiz" (structured question), allow-listed app actions.
 * 1.7.3: tone lab returns an exact same-tone translation per variant (learn cache l4).
 * 1.7.2: /v1/assistant names cooking in its scope and takes a "recipe" context (a3: cooking recipes from both sides).
 * 1.7.1: /v1/assistant follows the course age gate (age_group u14 / 14-17 / 18+; absent = as before).
 * 1.7.0: assistant scope widened to the app's whole field (a2); POST /v1/pron_feedback — optional AI pronunciation
 * feedback from a recording (Gemini text model with audio input, never TTS) (2026-12-29). */
export const VERSION = "1.7.7";
/** Oldest app build this server still answers correctly (informational). */
export const MIN_APP_VERSION = "1.0.0";
/** Endpoints this server has (the app can show which ones an outdated server lacks). */
export const FEATURES = ["translate", "analyze", "dictionary", "readings", "tts", "converse", "router", "health", "packs", "converse_memory", "dictionary_batch", "packs-meta", "learn", "explain_lang", "explain_idiom", "assistant", "assistant_wide", "pron_feedback", "assistant_age", "assistant_cooking", "assistant_quiz", "assistant_actions", "app_update", "tts_word_boundaries", "asr_models", "assistant_stream", "assistant_memory"];
/** Bump whenever prompts change in a way that should invalidate cached translations. */
export const PROMPT_VERSION = "p8";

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
  /** Gemini thinkingConfig: level ("minimal"|"low"|"medium"|"high") for Gemini 3+, or a token budget. */
  thinking?: { level?: string; budget?: number };
  /** Free-tier requests/minute (router waits up to RPM_WAIT_MAX_MS for a slot, else falls through). */
  rpm?: number;
  /** Low daily quota: never probed live by /v1/health (cached status only); usage persisted in KV. */
  scarce?: boolean;
  /** Per-call timeout override (ms); the shorter of this and the endpoint timeout is used. */
  timeout_ms?: number;
  /** Endpoints this model may serve (default: all). Scarce models serve only "translate". */
  endpoints?: string[];
  /** Short Persian label for the app. */
  label_fa?: string;
}

/**
 * Every model the router knows (the app's order editor lists these). Live QA 2026-12-20
 * (tests/quality_cascade_results.md): gemini-4-hydrogen never answered within 90 s (2 timeouts,
 * 1×503; thinkingLevel "low" is the lowest it accepts), gemini-3.8-flash took 56–68 s with
 * thinking low and 503'd on 2 of 4 tries. Both are far above the ~30 s budget, so they are in the
 * catalog (opt-in from Settings → advanced) but NOT in the default order.
 */
export const MODEL_CATALOG: ModelSpec[] = [
  {
    id: "gemini-4-hydrogen",
    provider: "gemini",
    model: "gemini-4-hydrogen",
    est_limit: 20,
    rpm: 5,
    scarce: true,
    endpoints: ["translate"],
    timeout_ms: 45000,
    thinking: { level: "low" },
    json_schema: true,
    system_instruction: true,
    max_output_tokens: 32768,
    label_fa: "Hydrogen",
  },
  {
    id: "gemini-3.8-flash",
    provider: "gemini",
    model: "gemini-3.8-flash",
    est_limit: 20,
    rpm: 5,
    scarce: true,
    endpoints: ["translate"],
    timeout_ms: 45000,
    thinking: { level: "low" },
    json_schema: true,
    system_instruction: true,
    max_output_tokens: 32768,
    label_fa: "3.8 Flash",
  },
  {
    id: "gemini-3.1-flash-lite",
    provider: "gemini",
    model: "gemini-3.1-flash-lite",
    est_limit: 500,
    rpm: 15,
    json_schema: true,
    system_instruction: true,
    max_output_tokens: 16384,
    label_fa: "3.1 Flash-Lite",
  },
  {
    id: "gemma-4-31b-it",
    provider: "gemini",
    model: "gemma-4-31b-it",
    est_limit: 14400,
    rpm: 30,
    json_schema: false,
    system_instruction: false,
    temperature: 0.4,
    max_output_tokens: 8192,
    label_fa: "Gemma 4 31B",
  },
  {
    id: "gemini-3.5-flash-lite",
    provider: "gemini",
    model: "gemini-3.5-flash-lite",
    est_limit: 500,
    rpm: 15,
    json_schema: true,
    system_instruction: true,
    max_output_tokens: 16384,
    label_fa: "3.5 Flash-Lite",
  },
  {
    id: "gemma-4-26b-a4b-it",
    provider: "gemini",
    model: "gemma-4-26b-a4b-it",
    est_limit: 14400,
    rpm: 30,
    json_schema: false,
    system_instruction: false,
    temperature: 0.4,
    max_output_tokens: 8192,
    label_fa: "Gemma 4 26B",
  },
];

/**
 * Default order: least softening first, then speed/reliability. Live p8 check 2026-12-26 (the user's crude
 * examples, test/live_uncensored.ts): 3.1 Flash-Lite and 3.5 Flash-Lite kept every crude term (~1–4 s);
 * the Gemma models also kept them but took 40–170 s per answer and often returned 503 (overloaded), so they come last.
 */
export const DEFAULT_ORDER = ["gemini-3.1-flash-lite", "gemini-3.5-flash-lite", "gemma-4-26b-a4b-it", "gemma-4-31b-it"];
export const DEFAULT_MODELS: ModelSpec[] = DEFAULT_ORDER.map((id) => MODEL_CATALOG.find((m) => m.id === id)!);

/** Longest the router waits for a free per-minute slot before falling through to the next model. */
export const RPM_WAIT_MAX_MS = 15000;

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
  usage: "state:usage",
  stats: "stats:current",
  healthLast: "health:last",
  cachePrefix: "tr:",
  conversePrefix: "cv:",
};
