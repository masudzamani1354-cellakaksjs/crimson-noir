// Error classification shared by the router, /v1/health and the app's Reports screen.
// Every kind carries a plain-Persian explanation and a fix hint.

export type ErrorKind =
  | "offline" // app-side only
  | "server_unreachable" // app-side only
  | "unauthorized"
  | "no_key"
  | "invalid_key"
  | "quota_exhausted"
  | "model_overloaded"
  | "region_blocked"
  | "safety_block"
  | "timeout"
  | "bad_output"
  | "upstream_unreachable"
  | "bad_request" // request validation (not an AI failure)
  | "not_found" // unknown route: usually an app newer than the deployed server
  | "unknown";

export interface KindInfo {
  message_fa: string;
  fix_fa: string;
  /** Worth retrying the same model after a backoff. */
  retry_same: boolean;
  /** Worth trying the next model in the router. */
  try_next: boolean;
  /** HTTP status the Worker answers with when this is the final error. */
  http: number;
}

export const KINDS: Record<ErrorKind, KindInfo> = {
  offline: {
    message_fa: "گوشی به اینترنت وصل نیست.",
    fix_fa: "وای‌فای یا دادهٔ همراه را روشن کنید. متن شما ذخیره شده و بعد از وصل شدن خودکار ترجمه می‌شود.",
    retry_same: false, try_next: false, http: 0,
  },
  server_unreachable: {
    message_fa: "سرور Crimson Noir در دسترس نیست (احتمالاً فیلترینگ، قطع VPN یا خطای DNS/TLS).",
    fix_fa: "VPN را روشن یا عوض کنید، یا سرور/لوکیشن VPN را تغییر دهید. اگر با VPN هم وصل نشد، آدرس سرور را در تنظیمات بررسی کنید.",
    retry_same: false, try_next: false, http: 0,
  },
  unauthorized: {
    message_fa: "توکن دسترسی برنامه نامعتبر است.",
    fix_fa: "در تنظیمات، توکن دسترسی را دوباره وارد کنید (همان توکنی که هنگام راه‌اندازی اولیه دریافت شد).",
    retry_same: false, try_next: false, http: 401,
  },
  no_key: {
    message_fa: "هنوز کلید API جمینای روی سرور ثبت نشده است.",
    fix_fa: "در تنظیمات، بخش «راه‌اندازی یک‌باره» را با کد راه‌اندازی و کلید جمینای انجام دهید.",
    retry_same: false, try_next: false, http: 503,
  },
  invalid_key: {
    message_fa: "کلید API جمینای نامعتبر، غیرفعال یا بدون دسترسی است.",
    fix_fa: "در Google AI Studio یک کلید تازه بسازید و از تنظیمات آن را جایگزین کنید.",
    retry_same: false, try_next: false, http: 502,
  },
  quota_exhausted: {
    message_fa: "سهمیهٔ رایگان این مدل تمام شده است (خطای ۴۲۹).",
    fix_fa: "برنامه خودکار سراغ مدل بعدی می‌رود. سهمیهٔ روزانه نیمه‌شب به وقت آمریکا (حدود ۱۰:۳۰ یا ۱۱:۳۰ صبح به وقت تهران) تازه می‌شود. اگر خطا دقیقه‌ای است، یک دقیقه صبر کنید.",
    retry_same: false, try_next: true, http: 429,
  },
  model_overloaded: {
    message_fa: "سرورهای گوگل برای این مدل شلوغ هستند (خطای ۵۰۳).",
    fix_fa: "مشکل از طرف گوگل و معمولاً موقتی است. برنامه خودکار مدل دیگری را امتحان می‌کند؛ چند دقیقه بعد دوباره بزنید.",
    retry_same: true, try_next: true, http: 503,
  },
  region_blocked: {
    message_fa: "گوگل درخواست را به‌خاطر موقعیت جغرافیایی سرور رد کرد (User location is not supported).",
    fix_fa: "این مربوط به منطقهٔ سرور Cloudflare است، نه گوشی شما. باید سرور در منطقه‌ای پشتیبانی‌شده اجرا شود (راهنمای استقرار را ببینید).",
    retry_same: false, try_next: false, http: 502,
  },
  safety_block: {
    message_fa: "مدل این متن را به‌خاطر فیلتر محتوایی خودش ترجمه نکرد.",
    fix_fa: "برنامه هیچ سانسوری اعمال نمی‌کند و مدل دیگری را امتحان می‌کند. اگر همه رد کردند، متن را کوتاه‌تر یا تکه‌تکه بفرستید.",
    retry_same: false, try_next: true, http: 502,
  },
  timeout: {
    message_fa: "پاسخ مدل بیش از حد طول کشید.",
    fix_fa: "دوباره امتحان کنید؛ برای متن‌های خیلی بلند، متن را در چند بخش بفرستید.",
    retry_same: true, try_next: true, http: 504,
  },
  bad_output: {
    message_fa: "پاسخ مدل خالی، ناقص (بریده‌شده) یا غیرقابل‌خواندن بود.",
    fix_fa: "برنامه خودکار دوباره تلاش می‌کند؛ اگر تکرار شد، متن را کوتاه‌تر کنید.",
    retry_same: true, try_next: true, http: 502,
  },
  upstream_unreachable: {
    message_fa: "سرور Crimson Noir به گوگل دسترسی ندارد.",
    fix_fa: "مشکل از سمت سرور یا شبکهٔ گوگل است، نه VPN شما. چند دقیقه بعد دوباره امتحان کنید.",
    retry_same: true, try_next: true, http: 502,
  },
  bad_request: {
    message_fa: "درخواست نامعتبر است.",
    fix_fa: "ورودی را بررسی کنید.",
    retry_same: false, try_next: false, http: 400,
  },
  not_found: {
    message_fa: "این نسخه‌ی سرور چنین قابلیتی ندارد (سرور قدیمی است).",
    fix_fa: "سرور (Cloudflare Worker) را به آخرین نسخه به‌روز کنید.",
    retry_same: false, try_next: false, http: 404,
  },
  unknown: {
    message_fa: "خطای ناشناخته از سمت سرویس هوش مصنوعی.",
    fix_fa: "دوباره امتحان کنید؛ اگر ادامه داشت، جزئیات را در صفحهٔ گزارش‌ها ببینید.",
    retry_same: true, try_next: true, http: 502,
  },
};

export interface ClassifiedError {
  kind: ErrorKind;
  http_status: number | null;
  message_fa: string;
  fix_fa: string;
  /** Short, privacy-safe raw message (never contains user text). */
  message_raw: string;
  /** Extra detail: "per_day" | "per_minute" for quota, "truncated" for bad_output, etc. */
  detail?: string;
  /** For per-minute quota: suggested wait. */
  retry_after_ms?: number;
}

export function makeError(kind: ErrorKind, raw = "", http_status: number | null = null, detail?: string): ClassifiedError {
  const k = KINDS[kind];
  return { kind, http_status, message_fa: k.message_fa, fix_fa: k.fix_fa, message_raw: raw.slice(0, 300), detail };
}

export class ProviderError extends Error {
  constructor(public info: ClassifiedError) {
    super(`${info.kind}: ${info.message_raw}`);
  }
}

/** Parse "37s" / "1.5s" from Google RetryInfo. */
function parseRetryDelay(body: string): number | undefined {
  const m = body.match(/"retryDelay"\s*:\s*"([\d.]+)s"/);
  if (m) return Math.round(parseFloat(m[1]) * 1000);
  // newer quota messages: "Please retry in 42s" / "retry in 4h1m58s"
  const t = body.match(/retry in (?:(\d+)h)?(?:(\d+)m)?(?:([\d.]+)s)?/i);
  if (!t || (!t[1] && !t[2] && !t[3])) return undefined;
  return Math.round(((+(t[1] ?? 0)) * 3600 + (+(t[2] ?? 0)) * 60 + parseFloat(t[3] ?? "0")) * 1000);
}

/** Classify a non-2xx HTTP answer from Google. */
export function classifyHttp(status: number, body: string): ClassifiedError {
  let msg = "";
  let gstatus = "";
  try {
    const j = JSON.parse(body);
    msg = String(j?.error?.message ?? "");
    gstatus = String(j?.error?.status ?? "");
  } catch {
    msg = body.slice(0, 200);
  }
  const raw = `${status} ${gstatus} ${msg}`.trim();
  const lower = (msg + " " + body).toLowerCase();

  if (/user location is not supported|not available in your country|location is not supported/.test(lower)) {
    return makeError("region_blocked", raw, status);
  }
  if (/api_key_invalid|api key not valid|api key expired|api_key_service_blocked|permission_denied|consumer_suspended/.test(lower) || status === 401 || status === 403) {
    return makeError("invalid_key", raw, status);
  }
  if (status === 429) {
    const perDay = /perday|per_day|per day|requestsperday/i.test(body);
    const e = makeError("quota_exhausted", raw, status, perDay ? "per_day" : "per_minute");
    e.retry_after_ms = parseRetryDelay(body) ?? (perDay ? undefined : 60000);
    return e;
  }
  if (status === 503 || /overloaded|high demand|unavailable/.test(lower)) {
    return makeError("model_overloaded", raw, status);
  }
  if (status === 504 || /deadline/.test(lower)) return makeError("timeout", raw, status);
  if (status === 404) return makeError("unknown", raw, status, "model_not_found");
  if (status === 400 && /safety|blocked/.test(lower)) return makeError("safety_block", raw, status);
  return makeError("unknown", raw, status);
}

/** Classify a thrown fetch error (network / abort). */
export function classifyThrown(e: unknown, timedOut: boolean): ClassifiedError {
  if (e instanceof ProviderError) return e.info;
  const name = (e as { name?: string })?.name ?? "";
  const m = (e as { message?: string })?.message ?? String(e);
  if (timedOut || name === "AbortError" || name === "TimeoutError") return makeError("timeout", `${name} ${m}`);
  return makeError("upstream_unreachable", `${name} ${m}`);
}

/** Pick the most informative error among several (for the final answer after all models failed). */
const PRIORITY: ErrorKind[] = [
  "invalid_key", "region_blocked", "no_key", "safety_block", "quota_exhausted",
  "model_overloaded", "timeout", "upstream_unreachable", "bad_output", "unknown",
];
export function mostRelevant(errors: ClassifiedError[]): ClassifiedError {
  if (!errors.length) return makeError("unknown", "no attempts");
  // Quota: only "the" reason if every attempt hit quota; otherwise the transient reason is more useful.
  const allQuota = errors.every((e) => e.kind === "quota_exhausted");
  const pool = allQuota ? errors : errors.filter((e) => e.kind !== "quota_exhausted").length ? errors.filter((e) => e.kind !== "quota_exhausted") : errors;
  let best = pool[0];
  for (const e of pool) if (PRIORITY.indexOf(e.kind) < PRIORITY.indexOf(best.kind)) best = e;
  return best;
}

export function errorBody(e: ClassifiedError, request_id?: string) {
  return {
    error: {
      kind: e.kind,
      http_status: e.http_status,
      message_fa: e.message_fa,
      fix_fa: e.fix_fa,
      message_raw: e.message_raw,
      detail: e.detail ?? null,
    },
    request_id: request_id ?? null,
  };
}
