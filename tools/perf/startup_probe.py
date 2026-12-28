#!/usr/bin/env python3
"""Desktop start-up probe: launches the app binary and samples the screen every ~100 ms for N seconds.

Records when the screen first changes (the window appears) and when it first shows drawn content (the window is no
longer one flat colour), plus the process RSS. Writes <out>.json and a few PNGs at fixed times (<out>_<ms>.png).
Works on Linux (X11 / Xvfb, $DISPLAY) and Windows (the runner's desktop) through Pillow's ImageGrab.

  python3 startup_probe.py <exe> <out-prefix> [seconds]
"""
import json, os, subprocess, sys, time

from PIL import ImageGrab, ImageStat

exe, out = sys.argv[1], sys.argv[2]
secs = float(sys.argv[3]) if len(sys.argv) > 3 else 12

def grab():
    return ImageGrab.grab().convert("RGB")

def rss_mb(pid):
    try:
        if os.name == "nt":
            r = subprocess.run(["powershell", "-NoProfile", "-Command", f"(Get-Process -Id {pid}).WorkingSet64"], capture_output=True, text=True)
            return round(int(r.stdout.strip()) / 1048576, 1)
        with open(f"/proc/{pid}/status") as f:
            for line in f:
                if line.startswith("VmRSS:"):
                    return round(int(line.split()[1]) / 1024, 1)
    except Exception:
        return None

base = grab()
base_small = base.resize((160, 100))
t0 = time.monotonic()
proc = subprocess.Popen([exe], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
samples, first_change, first_content = [], None, None
keep = {500, 1000, 2000, 3000, 4000, 6000, 8000}
saved = set()
while time.monotonic() - t0 < secs:
    ms = int((time.monotonic() - t0) * 1000)
    img = grab()
    small = img.resize((160, 100))
    diff = sum(abs(a - b) for a, b in zip(small.tobytes(), base_small.tobytes())) / (160 * 100 * 3)
    st = ImageStat.Stat(small)
    sd = sum(st.stddev) / 3
    samples.append({"ms": ms, "diff": round(diff, 2), "stddev": round(sd, 2)})
    if first_change is None and diff > 2:
        first_change = ms
    if first_change is not None and first_content is None and sd > 12:
        first_content = ms
    for k in sorted(keep - saved):
        if ms >= k:
            img.save(f"{out}_{k:05d}.png")
            saved.add(k)
            break
    time.sleep(0.05)
rss = rss_mb(proc.pid)
proc.kill()
try:
    log = proc.communicate(timeout=10)[0].decode("utf-8", "replace")[-4000:]
except Exception:
    log = ""
res = {"window_shown_ms": first_change, "first_content_ms": first_content, "rss_mb_at_end": rss, "samples": samples, "log_tail": log}
json.dump(res, open(f"{out}.json", "w"), indent=1)
print(json.dumps({k: v for k, v in res.items() if k != "samples"}, indent=1))
