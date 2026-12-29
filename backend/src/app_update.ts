// In-app updater («به‌روزرسانی برنامه» / 「アプリの更新」).
// GET /v1/app/latest       → what the GitHub Release `latest` holds: build number, version name, commit, changelog
//                            (fa + ja, written by hand in app/release_notes.json and published by build-apk.yml as
//                            app-version.json), and for every APK / desktop file its size and SHA-256 (SHA256SUMS.txt).
// GET /v1/app/apk/<abi>    → the APK streamed through this Worker (GitHub does not open from Iran), with Range
//                            (resume) support. abi: arm64-v8a | armeabi-v7a | x86_64 | universal.
// GET /v1/app/file/<name>  → a desktop file of the same Release (Windows setup/zip, Linux AppImage/tar.gz).
// The Release read is cached in KV under appupd:latest (10 min) and appupd:last (no expiry, served when GitHub
// cannot be reached). Never touches cfg:*. Public like /v1/packs (no access token): the APK itself is public.
import type { FetchLike } from "./providers/types";

export const APP_REPO = "masudzamani1354-cellakaksjs/crimson-noir";
export const APP_KV_FRESH = "appupd:latest";
export const APP_KV_LAST = "appupd:last";
const FRESH_TTL = 600;

export const APK_ABIS = ["arm64-v8a", "armeabi-v7a", "x86_64", "universal"] as const;

export interface AppFile {
  name: string;
  size: number;
  sha256: string | null;
  url: string; // GitHub download URL (the Worker streams it; the app uses the /v1/app/... path)
}

export interface AppLatest {
  build: number | null;
  version: string | null;
  commit: string | null;
  published_at: string | null;
  changelog_fa: string[];
  changelog_ja: string[];
  apks: Record<string, AppFile>;
  desktop: Record<string, AppFile>;
  fetched_at: string;
}

interface KvLike {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, opts?: { expirationTtl?: number }): Promise<void>;
}

const GH_HEADERS = { "user-agent": "crimson-noir-worker", accept: "application/vnd.github+json" };

/** Parses SHA256SUMS.txt ("<sha>  <name>" or "<sha> *<name>" per line). */
export function parseSums(text: string): Record<string, string> {
  const out: Record<string, string> = {};
  for (const line of text.split(/\r?\n/)) {
    const m = /^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$/.exec(line.trim());
    if (m) out[m[2]] = m[1].toLowerCase();
  }
  return out;
}

/** Build number from the Release body ("… (run 32).") when app-version.json is missing (older Releases). */
export function buildFromBody(body: string | null | undefined): number | null {
  const m = /\(run (\d+)\)/.exec(body ?? "");
  return m ? Number(m[1]) : null;
}

export function commitFromBody(body: string | null | undefined): string | null {
  const m = /`([0-9a-f]{40})`/.exec(body ?? "");
  return m ? m[1] : null;
}

const strList = (v: unknown): string[] => (Array.isArray(v) ? v.filter((x): x is string => typeof x === "string" && x.trim() !== "") : []);

export const DESKTOP_FILES = [
  "crimson-noir-windows-x64-setup.exe",
  "crimson-noir-windows-x64.zip",
  "crimson-noir-windows-arm64-setup.exe",
  "crimson-noir-windows-arm64.zip",
  "crimson-noir-linux-x64.AppImage",
  "crimson-noir-linux-x64.tar.gz",
  "crimson-noir-linux-arm64.AppImage",
  "crimson-noir-linux-arm64.tar.gz",
];

/**
 * Reads the Release (no cache). The plain download URLs (github.com/<repo>/releases/download/latest/<file>) are the
 * main source: SHA256SUMS.txt and app-version.json (build, version, commit, changelog, APK sizes) are published by
 * build-apk.yml. The REST API (api.github.com, often rate-limited for Cloudflare's shared addresses) only adds the
 * desktop files' sizes and the build number of older Releases without app-version.json. Throws when neither works.
 */
export async function readRelease(fetchFn: FetchLike, repo = APP_REPO): Promise<AppLatest> {
  const dl = `https://github.com/${repo}/releases/download/latest/`;
  const text = async (name: string): Promise<string | null> => {
    try {
      const x = await fetchFn(dl + name, { headers: { "user-agent": GH_HEADERS["user-agent"] } });
      return x.ok ? await x.text() : null;
    } catch {
      return null;
    }
  };
  type Rel = { body?: string; published_at?: string; assets?: { name: string; size: number; browser_download_url: string }[] };
  const api = async (): Promise<Rel | null> => {
    try {
      const r = await fetchFn(`https://api.github.com/repos/${repo}/releases/tags/latest`, { headers: GH_HEADERS });
      return r.ok ? ((await r.json()) as Rel) : null;
    } catch {
      return null;
    }
  };
  const [sumsText, manifestText, rel] = await Promise.all([text("SHA256SUMS.txt"), text("app-version.json"), api()]);
  if (!sumsText && !rel) throw new Error("release not readable");
  const sums = sumsText ? parseSums(sumsText) : {};
  let manifest: Record<string, unknown> = {};
  try {
    manifest = manifestText ? (JSON.parse(manifestText) as Record<string, unknown>) : {};
  } catch {
    manifest = {};
  }
  const mSizes = (manifest.sizes && typeof manifest.sizes === "object" ? manifest.sizes : {}) as Record<string, unknown>;
  const apiAssets = new Map((rel?.assets ?? []).map((a) => [a.name, a]));
  const sizeOf = (name: string): number => {
    const a = apiAssets.get(name);
    if (a) return a.size;
    const m = mSizes[name];
    return typeof m === "number" ? m : 0;
  };
  const apks: Record<string, AppFile> = {};
  const desktop: Record<string, AppFile> = {};
  const names = new Set([...Object.keys(sums), ...apiAssets.keys()]);
  for (const name of names) {
    const am = /^crimson-noir-(.+)\.apk$/.exec(name);
    if (am && (APK_ABIS as readonly string[]).includes(am[1])) apks[am[1]] = { name, size: sizeOf(name), sha256: sums[name] ?? null, url: dl + name };
  }
  // desktop: the API's list when readable; otherwise the fixed file names build-desktop*.yml publish
  for (const name of rel ? [...apiAssets.keys()] : DESKTOP_FILES) {
    if (DESKTOP_FILES.includes(name)) desktop[name] = { name, size: sizeOf(name), sha256: sums[name] ?? null, url: dl + name };
  }
  const build = typeof manifest.build === "number" ? manifest.build : buildFromBody(rel?.body);
  return {
    build,
    version: typeof manifest.version === "string" ? manifest.version : null,
    commit: typeof manifest.commit === "string" ? manifest.commit : commitFromBody(rel?.body),
    published_at: rel?.published_at ?? (typeof manifest.published_at === "string" ? manifest.published_at : null),
    changelog_fa: strList(manifest.changelog_fa),
    changelog_ja: strList(manifest.changelog_ja),
    apks,
    desktop,
    fetched_at: new Date().toISOString(),
  };
}

/** The Release, from KV when fresh; from GitHub otherwise; the last good copy when GitHub fails. */
export async function getLatest(kv: KvLike, fetchFn: FetchLike, opts: { fresh?: boolean } = {}): Promise<AppLatest | null> {
  if (!opts.fresh) {
    try {
      const c = await kv.get(APP_KV_FRESH);
      if (c) return JSON.parse(c) as AppLatest;
    } catch {
      /* read again below */
    }
  }
  try {
    const l = await readRelease(fetchFn);
    const s = JSON.stringify(l);
    await Promise.all([kv.put(APP_KV_FRESH, s, { expirationTtl: FRESH_TTL }), kv.put(APP_KV_LAST, s)]);
    return l;
  } catch {
    try {
      const last = await kv.get(APP_KV_LAST);
      return last ? (JSON.parse(last) as AppLatest) : null;
    } catch {
      return null;
    }
  }
}

/** Public view (/v1/app/latest): download paths point at this Worker. */
export function publicLatest(l: AppLatest) {
  const view = (prefix: string, files: Record<string, AppFile>) =>
    Object.fromEntries(Object.entries(files).map(([k, f]) => [k, { name: f.name, size: f.size, sha256: f.sha256, path: `${prefix}${encodeURIComponent(k)}` }]));
  return {
    build: l.build,
    version: l.version,
    commit: l.commit,
    published_at: l.published_at,
    changelog_fa: l.changelog_fa,
    changelog_ja: l.changelog_ja,
    apks: view("/v1/app/apk/", l.apks),
    desktop: view("/v1/app/file/", l.desktop),
  };
}

/** Streams [file] from GitHub, forwarding Range / If-Range so an interrupted download resumes. */
export async function streamFile(req: Request, f: AppFile, fetchFn: FetchLike, contentType: string): Promise<Response> {
  const fwd: Record<string, string> = { "user-agent": GH_HEADERS["user-agent"] };
  const range = req.headers.get("range");
  if (range) fwd["range"] = range;
  // GitHub answers the download URL with a redirect to its storage host; follow it ourselves so Range reaches it
  let url = f.url;
  let r: Response | null = null;
  for (let hop = 0; hop < 4; hop++) {
    r = await fetchFn(url, { headers: fwd, redirect: "manual" });
    const loc = r.status >= 300 && r.status < 400 ? r.headers.get("location") : null;
    if (!loc) break;
    url = new URL(loc, url).toString();
  }
  if (!r || (r.status !== 200 && r.status !== 206)) {
    return new Response(JSON.stringify({ error: { code: "upstream", message: `download failed (${r?.status ?? 0})`, message_fa: "دریافت فایل از سرور انتشار نشد؛ کمی بعد دوباره امتحان کنید." } }), {
      status: r?.status === 416 ? 416 : 502,
      headers: { "content-type": "application/json; charset=utf-8" },
    });
  }
  const h = new Headers({
    "content-type": contentType,
    "accept-ranges": "bytes",
    "content-disposition": `attachment; filename="${f.name}"`,
    "cache-control": "no-store",
  });
  const len = r.headers.get("content-length");
  if (len) h.set("content-length", len);
  const cr = r.headers.get("content-range");
  if (cr) h.set("content-range", cr);
  if (f.sha256) h.set("x-file-sha256", f.sha256);
  h.set("x-file-size", String(f.size));
  return new Response(r.body, { status: r.status, headers: h });
}

const notFound = (msg: string, fa: string) =>
  new Response(JSON.stringify({ error: { code: "not_found", message: msg, message_fa: fa } }), { status: 404, headers: { "content-type": "application/json; charset=utf-8" } });

/** Routes /v1/app/*; null when [path] is not one of them. */
export async function handleAppUpdate(req: Request, path: string, kv: KvLike, fetchFn: FetchLike): Promise<Response | null> {
  if (req.method !== "GET" && req.method !== "HEAD") return null;
  if (path === "/v1/app/latest") {
    const l = await getLatest(kv, fetchFn);
    if (!l) return new Response(JSON.stringify({ error: { code: "unavailable", message: "release not readable", message_fa: "اطلاعات نسخه‌ی تازه در دسترس نیست." } }), { status: 503, headers: { "content-type": "application/json; charset=utf-8" } });
    return new Response(JSON.stringify(publicLatest(l)), { status: 200, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" } });
  }
  const am = /^\/v1\/app\/apk\/([a-z0-9_-]{1,20})$/.exec(path);
  const fm = /^\/v1\/app\/file\/([A-Za-z0-9._-]{1,80})$/.exec(path);
  if (!am && !fm) return null;
  const l = await getLatest(kv, fetchFn);
  if (!l) return notFound("release not readable", "اطلاعات نسخه‌ی تازه در دسترس نیست.");
  if (am) {
    const f = l.apks[am[1]];
    if (!f) return notFound(`no apk for ${am[1]}`, "برای این نوع گوشی فایل نصبی نیست.");
    return streamFile(req, f, fetchFn, "application/vnd.android.package-archive");
  }
  const f = l.desktop[fm![1]];
  if (!f) return notFound(`no file ${fm![1]}`, "این فایل در نسخه‌ی تازه نیست.");
  return streamFile(req, f, fetchFn, "application/octet-stream");
}
