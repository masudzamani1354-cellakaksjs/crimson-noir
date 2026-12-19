// Minimal runtime types so the code compiles without @cloudflare/workers-types
// and runs unchanged in Node (tests, live QA) with MemoryKV.

export interface KVLike {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, opts?: { expirationTtl?: number; expiration?: number }): Promise<void>;
  delete(key: string): Promise<void>;
}

export interface ExecCtx {
  waitUntil(p: Promise<unknown>): void;
}

export interface Env {
  CN_KV: KVLike;
  /** One-time setup code (wrangler var or secret). */
  SETUP_CODE?: string;
  MAX_UPSTREAM_CALLS?: string;
  STATS_FLUSH_MS?: string;
  KV_WRITE_BUDGET?: string;
}

/** In-memory KV used by unit tests and the Node live-QA script. */
export class MemoryKV implements KVLike {
  store = new Map<string, { v: string; exp?: number }>();
  writes = 0;
  async get(key: string): Promise<string | null> {
    const e = this.store.get(key);
    if (!e) return null;
    if (e.exp && e.exp < Date.now()) {
      this.store.delete(key);
      return null;
    }
    return e.v;
  }
  async put(key: string, value: string, opts?: { expirationTtl?: number; expiration?: number }): Promise<void> {
    this.writes++;
    let exp: number | undefined;
    if (opts?.expirationTtl) exp = Date.now() + opts.expirationTtl * 1000;
    if (opts?.expiration) exp = opts.expiration * 1000;
    this.store.set(key, { v: value, exp });
  }
  async delete(key: string): Promise<void> {
    this.store.delete(key);
  }
}
