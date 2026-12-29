import { beforeEach, describe, expect, it } from "vitest";
import { handleRequest } from "../src/index";
import { APP_KV_FRESH, APP_KV_LAST, buildFromBody, parseSums } from "../src/app_update";
import { ctx, makeEnv, resetAll } from "./helpers";

const BASE = "https://api.test";
const SHA_ARM = "a".repeat(64);
const SHA_WIN = "b".repeat(64);
const DL = "https://github.com/masudzamani1354-cellakaksjs/crimson-noir/releases/download/latest/";
const STORE = "https://objects.example/apk";
const APK = new Uint8Array(Array.from({ length: 100 }, (_, i) => i));

function release(withManifest = true) {
  const assets = [
    { name: "crimson-noir-arm64-v8a.apk", size: 100, browser_download_url: DL + "crimson-noir-arm64-v8a.apk" },
    { name: "crimson-noir-windows-x64-setup.exe", size: 7, browser_download_url: DL + "crimson-noir-windows-x64-setup.exe" },
    { name: "SHA256SUMS.txt", size: 1, browser_download_url: DL + "SHA256SUMS.txt" },
  ];
  if (withManifest) assets.push({ name: "app-version.json", size: 1, browser_download_url: DL + "app-version.json" });
  return { body: "Automatic build of `" + "c".repeat(40) + "` (run 41).", published_at: "2026-12-30T00:00:00Z", assets };
}

function fakeGithub(opts: { down?: boolean; manifest?: boolean; apiDown?: boolean } = {}) {
  const calls: { url: string; range?: string; redirect?: string }[] = [];
  const fn = async (url: string, init?: RequestInit) => {
    const h = new Headers(init?.headers);
    calls.push({ url, range: h.get("range") ?? undefined, redirect: init?.redirect });
    if (opts.down) return new Response("no", { status: 503 });
    if (url.endsWith("/releases/tags/latest") && opts.apiDown) return new Response("rate limited", { status: 403 });
    if (url.endsWith("/releases/tags/latest")) return new Response(JSON.stringify(release(opts.manifest !== false)), { status: 200 });
    if (url === DL + "SHA256SUMS.txt") return new Response(`${SHA_ARM}  crimson-noir-arm64-v8a.apk\n${SHA_WIN} *crimson-noir-windows-x64-setup.exe\n`);
    if (url === DL + "app-version.json" && opts.manifest !== false)
      return new Response(JSON.stringify({ sizes: { "crimson-noir-arm64-v8a.apk": 100 }, build: 42, version: "1.1.0", commit: "d".repeat(40), changelog_fa: ["به‌روزرسانی درون برنامه"], changelog_ja: ["アプリ内アップデート"] }));
    if (url === DL + "crimson-noir-arm64-v8a.apk") return new Response(null, { status: 302, headers: { location: STORE } });
    if (url === STORE) {
      const r = h.get("range");
      if (r) {
        const start = Number(/bytes=(\d+)-/.exec(r)![1]);
        return new Response(APK.slice(start), { status: 206, headers: { "content-length": String(100 - start), "content-range": `bytes ${start}-99/100` } });
      }
      return new Response(APK, { status: 200, headers: { "content-length": "100" } });
    }
    return new Response("nf", { status: 404 });
  };
  return { fn, calls };
}

async function get(env: any, fetchFn: any, path: string, headers: Record<string, string> = {}) {
  const res = await handleRequest(new Request(BASE + path, { headers }), env, ctx, { fetchFn });
  await Promise.all(ctx.pending.splice(0));
  return res;
}

describe("app updater", () => {
  beforeEach(() => resetAll());

  it("parses SHA256SUMS and the run number", () => {
    expect(parseSums(`${SHA_ARM}  x.apk\n\njunk\n${SHA_WIN} *y.exe`)).toEqual({ "x.apk": SHA_ARM, "y.exe": SHA_WIN });
    expect(buildFromBody("Automatic build of `abc` (run 32).")).toBe(32);
    expect(buildFromBody("nothing")).toBeNull();
  });

  it("/v1/app/latest: build, changelog, sizes, sha, Worker paths; cached in KV (not cfg:*)", async () => {
    const env = makeEnv();
    const g = fakeGithub();
    const r = await get(env, g.fn, "/v1/app/latest");
    expect(r.status).toBe(200);
    const b = (await r.json()) as any;
    expect(b.build).toBe(42);
    expect(b.version).toBe("1.1.0");
    expect(b.changelog_fa).toEqual(["به‌روزرسانی درون برنامه"]);
    expect(b.changelog_ja).toEqual(["アプリ内アップデート"]);
    expect(b.apks["arm64-v8a"]).toEqual({ name: "crimson-noir-arm64-v8a.apk", size: 100, sha256: SHA_ARM, path: "/v1/app/apk/arm64-v8a" });
    expect(b.desktop["crimson-noir-windows-x64-setup.exe"].path).toBe("/v1/app/file/crimson-noir-windows-x64-setup.exe");
    expect(JSON.stringify(b)).not.toContain("github.com");
    expect(await env.CN_KV.get(APP_KV_FRESH)).toBeTruthy();
    expect(await env.CN_KV.get(APP_KV_LAST)).toBeTruthy();
    const n = g.calls.length;
    await get(env, g.fn, "/v1/app/latest");
    expect(g.calls.length).toBe(n); // served from KV
  });

  it("REST API rate-limited: download URLs alone give build, sha, sizes and the fixed desktop names", async () => {
    const env = makeEnv();
    const b = (await (await get(env, fakeGithub({ apiDown: true }).fn, "/v1/app/latest")).json()) as any;
    expect(b.build).toBe(42);
    expect(b.apks["arm64-v8a"]).toMatchObject({ size: 100, sha256: SHA_ARM });
    expect(b.desktop["crimson-noir-linux-x64.AppImage"].path).toBe("/v1/app/file/crimson-noir-linux-x64.AppImage");
  });

  it("falls back to the run number in the Release body without app-version.json", async () => {
    const env = makeEnv();
    const b = (await (await get(env, fakeGithub({ manifest: false }).fn, "/v1/app/latest")).json()) as any;
    expect(b.build).toBe(41);
    expect(b.changelog_fa).toEqual([]);
  });

  it("GitHub down: last good copy, else 503", async () => {
    const env = makeEnv();
    expect((await get(env, fakeGithub({ down: true }).fn, "/v1/app/latest")).status).toBe(503);
    await get(env, fakeGithub().fn, "/v1/app/latest");
    await env.CN_KV.delete?.(APP_KV_FRESH);
    if (env.CN_KV.delete === undefined) await env.CN_KV.put(APP_KV_FRESH, "");
    const r = await get(env, fakeGithub({ down: true }).fn, "/v1/app/latest");
    expect(r.status).toBe(200);
    expect(((await r.json()) as any).build).toBe(42);
  });

  it("streams the APK through the Worker, following the redirect, with Range resume", async () => {
    const env = makeEnv();
    const g = fakeGithub();
    const full = await get(env, g.fn, "/v1/app/apk/arm64-v8a");
    expect(full.status).toBe(200);
    expect(full.headers.get("content-type")).toBe("application/vnd.android.package-archive");
    expect(full.headers.get("accept-ranges")).toBe("bytes");
    expect(full.headers.get("x-file-sha256")).toBe(SHA_ARM);
    expect(new Uint8Array(await full.arrayBuffer()).length).toBe(100);
    const part = await get(env, g.fn, "/v1/app/apk/arm64-v8a", { range: "bytes=60-" });
    expect(part.status).toBe(206);
    expect(part.headers.get("content-range")).toBe("bytes 60-99/100");
    const bytes = new Uint8Array(await part.arrayBuffer());
    expect(bytes[0]).toBe(60);
    expect(bytes.length).toBe(40);
    expect(g.calls.find((c) => c.url === STORE && c.range === "bytes=60-")).toBeTruthy();
    expect(g.calls.filter((c) => c.url.endsWith(".apk")).every((c) => c.redirect === "manual")).toBe(true);
  });

  it("unknown ABI / file → 404; other routes unaffected", async () => {
    const env = makeEnv();
    expect((await get(env, fakeGithub().fn, "/v1/app/apk/mips")).status).toBe(404);
    expect((await get(env, fakeGithub().fn, "/v1/app/file/evil.sh")).status).toBe(404);
    expect((await get(env, fakeGithub().fn, "/v1/app/nothing")).status).toBe(404);
  });
});
