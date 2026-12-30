import type { ModelSpec } from "../config";

/** A provider-neutral prompt. */
export interface Prompt {
  /** Instructions (sent as systemInstruction when supported, else prepended to the user turn). */
  system: string;
  /** The task + data. */
  user: string;
  /** Gemini responseSchema (OpenAPI subset). Omitted for models without JSON mode. */
  schema?: Record<string, unknown>;
  /** Inline media sent with the user turn (spoken input for /v1/converse). Gemma models are skipped. */
  inline?: { mimeType: string; data: string }[];
}

export interface CallOpts {
  timeoutMs: number;
  maxOutputTokens?: number;
  /** Ask for plain text (health check) instead of JSON. */
  plainText?: boolean;
}

export interface ProviderResult {
  text: string;
  usage: { input_tokens: number; output_tokens: number };
  finish_reason: string;
  latency_ms: number;
  /** Which capability fallbacks were applied (for diagnostics). */
  degraded: string[];
}

export interface Provider {
  /** Throws ProviderError (classified) on failure. */
  translate(prompt: Prompt, model: ModelSpec, opts: CallOpts): Promise<ProviderResult>;
  /**
   * Streams plain text (no JSON mode): [onText] gets each new piece as it arrives; resolves with the whole text.
   * Optional (providers without streaming are called through [translate] and deliver the text in one piece).
   */
  stream?(prompt: Prompt, model: ModelSpec, opts: CallOpts & { firstTokenTimeoutMs?: number }, onText: (piece: string) => void): Promise<ProviderResult>;
}

export type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;
