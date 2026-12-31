#!/usr/bin/env python3
"""Markdown report of the performance tour (integration_test/perf_tour_test.dart).

  report.py <dir>                       one run: a table per platform (android.json, linux.json, windows.json in <dir>)
  report.py --before <dir> --after <dir> before/after table per platform and screen

<dir> may also hold <platform>_startup.json (android: am start -W; desktop: startup_probe.py). When a platform's
JSON is missing, its CN-PERF lines are read from <platform>_tour.log / android_logcat_perf.txt instead.
Raster numbers come from CI machines without a GPU (SwiftShader / llvmpipe / WARP): compare them only with each other.
"""
import argparse, json, os, re, sys

PLATFORMS = ["android", "linux", "windows"]


def load(d, plat):
    p = os.path.join(d, f"{plat}.json")
    if os.path.exists(p):
        try:
            j = json.load(open(p))
            if j.get("segments"):
                return j
        except Exception:
            pass
    segs, meta = [], {}
    for name in (f"{plat}_tour.log", "android_logcat_perf.txt" if plat == "android" else ""):
        f = os.path.join(d, name) if name else ""
        if not f or not os.path.exists(f):
            continue
        for line in open(f, errors="replace"):
            m = re.search(r"CN-PERF (\{.*\})", line)
            if m:
                try:
                    segs.append(json.loads(m.group(1)))
                except Exception:
                    pass
            m = re.search(r"CN-PERF-META (\{.*\})", line)
            if m:
                try:
                    meta.update(json.loads(m.group(1)))
                except Exception:
                    pass
        if segs:
            break
    # a log can hold the same segment twice (stdout + logcat): keep the last
    uniq = {}
    for s in segs:
        uniq[s["name"]] = s
    return {"meta": meta, "segments": list(uniq.values())} if uniq else None


def startup(d, plat):
    p = os.path.join(d, f"{plat}_startup.json")
    return json.load(open(p)) if os.path.exists(p) else None


def fmt(v):
    if v is None:
        return "–"
    if isinstance(v, float):
        return f"{v:.1f}"
    return str(v)


def startup_line(st, meta):
    bits = []
    if st:
        if st.get("cold_start_median_ms") is not None:
            bits.append(f"cold start (am start -W, median of {len(st.get('cold_start_ms', []))}) **{st['cold_start_median_ms']} ms**")
        if st.get("pss_after_start_kb"):
            bits.append(f"PSS after start {st['pss_after_start_kb'] // 1024} MB")
        if st.get("window_shown_ms") is not None or st.get("first_content_ms") is not None:
            bits.append(f"window shown {fmt(st.get('window_shown_ms'))} ms, first drawn content {fmt(st.get('first_content_ms'))} ms")
        if st.get("rss_mb_at_end"):
            bits.append(f"RSS {st['rss_mb_at_end']} MB")
    if meta:
        if meta.get("first_frame_ms") is not None:
            bits.append(f"main() → intro on screen {meta['first_frame_ms']} ms, intro done {meta.get('intro_done_ms')} ms")
        if meta.get("max_rss_mb"):
            bits.append(f"tour max RSS {meta['max_rss_mb']} MB")
        if meta.get("skipped"):
            bits.append(f"time budget {meta.get('budget_min')} min reached: {len(meta['skipped'])} screens skipped")
    return "; ".join(bits)


def one(d):
    out = []
    for plat in PLATFORMS:
        r = load(d, plat)
        st = startup(d, plat)
        if not r and not st:
            continue
        meta = (r or {}).get("meta", {})
        out.append(f"### {plat} ({meta.get('mode', '?')}, {meta.get('os_version', '')[:60]}, attribution {meta.get('attribution', '?')})\n")
        sl = startup_line(st, meta)
        if sl:
            out.append(sl + "\n")
        if r:
            out.append("| screen | frames | app frames | build avg | build p90 | build p99 | build worst | raster avg | raster p90 | raster p99 | raster worst | janky % | RSS MB |")
            out.append("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
            for s in r["segments"]:
                s = {"app_frames": None, **s}
                out.append("| {name} | {frames} | {app_frames} | {build_avg} | {build_p90} | {build_p99} | {build_max} | {raster_avg} | {raster_p90} | {raster_p99} | {raster_max} | {janky_pct} | {rss_end_mb} |".format(**{k: fmt(v) for k, v in s.items()})
                           + (f" {s['note']}" if s.get("note", "").startswith("error") else ""))
        out.append("")
    return "\n".join(out)


def compare(b, a):
    out = []
    for plat in PLATFORMS:
        rb, ra = load(b, plat), load(a, plat)
        if not rb and not ra:
            continue
        out.append(f"### {plat}\n")
        sb, sa = startup(b, plat), startup(a, plat)
        out.append(f"- before: {startup_line(sb, (rb or {}).get('meta'))}")
        out.append(f"- after: {startup_line(sa, (ra or {}).get('meta'))}\n")
        out.append("| screen | build p90 before → after | build p99 | build worst | raster p90 | janky % | RSS MB |")
        out.append("|---|---:|---:|---:|---:|---:|---:|")
        bm = {s["name"]: s for s in (rb or {}).get("segments", [])}
        am = {s["name"]: s for s in (ra or {}).get("segments", [])}
        for name in list(dict.fromkeys(list(bm) + list(am))):
            x, y = bm.get(name, {}), am.get(name, {})
            def c(k):
                return f"{fmt(x.get(k))} → {fmt(y.get(k))}"
            out.append(f"| {name} | {c('build_p90')} | {c('build_p99')} | {c('build_max')} | {c('raster_p90')} | {c('janky_pct')} | {c('rss_end_mb')} |")
        out.append("")
    return "\n".join(out)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("dir", nargs="?")
    ap.add_argument("--before")
    ap.add_argument("--after")
    a = ap.parse_args()
    if a.before and a.after:
        print(compare(a.before, a.after))
    elif a.dir:
        print(one(a.dir))
    else:
        ap.error("give <dir> or --before/--after")
