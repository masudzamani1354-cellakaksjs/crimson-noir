#!/usr/bin/env python3
"""Perf budget gate (CI): fails when the emulator's build-time p90 of a screen regresses badly against the
committed budget (tools/perf/budget_android.json, written from a good run with --write).

A screen fails when its build p90 is above   max(budget * 1.75, budget + 6 ms)   AND above 16.7 ms (the 60 fps frame
budget): emulator noise alone does not trip it, a real regression does. Raster time is not gated (no GPU on CI).
Segments that errored or have fewer than 10 frames are skipped.

  budget.py <android.json> <budget.json>            check
  budget.py <android.json> <budget.json> --write    (re)write the budget from this run
"""
import json, sys

rep, bud = sys.argv[1], sys.argv[2]
r = json.load(open(rep))
segs = {s["name"]: s for s in r.get("segments", []) if s.get("frames", 0) >= 10 and not s.get("note", "").startswith("error")}
if "--write" in sys.argv:
    json.dump({n: s["build_p90"] for n, s in sorted(segs.items())}, open(bud, "w"), indent=1, ensure_ascii=False)
    print(f"budget written for {len(segs)} screens")
    sys.exit(0)
try:
    budget = json.load(open(bud))
except FileNotFoundError:
    print("::notice::no perf budget committed yet; nothing to check")
    sys.exit(0)
bad = []
for name, limit in budget.items():
    s = segs.get(name)
    if not s:
        continue
    p90 = s["build_p90"]
    cap = max(limit * 1.75, limit + 6.0)
    status = "OK"
    if p90 > cap and p90 > 16.7:
        status = "REGRESSED"
        bad.append(f"{name}: build p90 {p90} ms > {cap:.1f} ms (budget {limit} ms)")
    print(f"{status:9} {name:40} p90 {p90:7.2f} ms  budget {limit:7.2f}  cap {cap:7.2f}")
if bad:
    for b in bad:
        print(f"::error::perf budget: {b}")
    sys.exit(1)
print("perf budget OK")
