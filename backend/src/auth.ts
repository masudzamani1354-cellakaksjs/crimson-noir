// Access-token auth (X-CN-Token, stored only as SHA-256 in KV) and one-time setup.

import { KV_KEYS } from "./config";
import type { KVLike } from "./env";
import { errorBody, makeError, type ClassifiedError } from "./errors";
import { validateGeminiKey } from "./providers/gemini";
import type { FetchLike } from "./providers/types";
import { recordKvWrite } from "./stats";
import { randomToken, safeEqual, sha256Hex } from "./util";
import type { Result } from "./translate";

// Per-isolate brute-force throttle (by client IP).
const fails = new Map<string, { n: number; until: number }>();
export function resetAuthThrottle() {
  fails.clear();
}
const MAX_FAILS = 10;
const LOCK_MS = 10 * 60 * 1000;

function locked(ip: string): boolean {
  const f = fails.get(ip);
  return !!f && f.n >= MAX_FAILS && f.until > Date.now();
}
function fail(ip: string) {
  const f = fails.get(ip);
  const now = Date.now();
  if (!f || f.until < now) fails.set(ip, { n: 1, until: now + LOCK_MS });
  else f.n++;
}

export async function checkToken(kv: KVLike, token: string | null, ip: string): Promise<ClassifiedError | null> {
  if (locked(ip)) {
    const e = makeError("unauthorized", "too many failed attempts");
    e.message_fa = "تلاش‌های ناموفق زیاد بود؛ ۱۰ دقیقه صبر کنید.";
    return e;
  }
  const stored = await kv.get(KV_KEYS.tokenHash);
  if (!stored) return makeError("no_key", "server not set up");
  if (!token) {
    fail(ip);
    return makeError("unauthorized", "missing X-CN-Token");
  }
  const ok = await safeEqual(await sha256Hex(token), stored);
  if (!ok) {
    fail(ip);
    return makeError("unauthorized", "bad X-CN-Token");
  }
  return null;
}

export async function handleSetup(
  kv: KVLike,
  body: { setup_code?: unknown; gemini_key?: unknown },
  headerToken: string | null,
  setupCode: string | undefined,
  ip: string,
  requestId: string,
  fetchFn?: FetchLike,
): Promise<Result> {
  const deny = (e: ClassifiedError, status: number): Result => ({ status, body: errorBody(e, requestId) });
  if (locked(ip)) return deny(makeError("unauthorized", "too many failed attempts"), 429);
  const key = typeof body.gemini_key === "string" ? body.gemini_key.trim() : "";
  if (!key || key.length < 20 || /\s/.test(key)) {
    const e = makeError("bad_request", "gemini_key missing or malformed");
    e.message_fa = "کلید جمینای ارسال نشده یا شکلش درست نیست.";
    return deny(e, 400);
  }
  const existingKey = await kv.get(KV_KEYS.geminiKey);
  if (existingKey) {
    // Rotation: only with a valid access token.
    const authErr = await checkToken(kv, headerToken, ip);
    if (authErr) {
      const e = authErr.kind === "unauthorized" ? authErr : makeError("unauthorized", "already set up");
      e.message_fa = "سرور قبلاً راه‌اندازی شده است. برای عوض کردن کلید، توکن دسترسی فعلی لازم است.";
      return deny(e, 409);
    }
  } else {
    if (!setupCode || setupCode.length < 8) {
      const e = makeError("bad_request", "SETUP_CODE not configured on the server");
      e.message_fa = "کد راه‌اندازی روی سرور تنظیم نشده است (SETUP_CODE). راهنمای استقرار را ببینید.";
      return deny(e, 503);
    }
    const code = typeof body.setup_code === "string" ? body.setup_code : "";
    if (!(await safeEqual(code, setupCode))) {
      fail(ip);
      const e = makeError("unauthorized", "bad setup_code");
      e.message_fa = "کد راه‌اندازی اشتباه است.";
      return deny(e, 401);
    }
  }
  const keyErr = await validateGeminiKey(key, fetchFn);
  if (keyErr && keyErr.kind === "invalid_key") return deny(keyErr, 400);
  // Other errors (region, network) don't prove the key is bad: store it and report via /health.

  const token = randomToken(32);
  await kv.put(KV_KEYS.geminiKey, key);
  await kv.put(KV_KEYS.tokenHash, await sha256Hex(token));
  recordKvWrite(2);
  return {
    status: 200,
    body: {
      access_token: token,
      rotated: !!existingKey,
      key_check: keyErr ? { kind: keyErr.kind, message_fa: keyErr.message_fa } : { kind: "ok" },
      request_id: requestId,
    },
  };
}
