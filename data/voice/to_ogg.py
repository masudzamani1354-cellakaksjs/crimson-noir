#!/usr/bin/env python3
"""Remux every bundled clip from WebM to Ogg (same Opus stream, no re-encode) and point the indexes at .ogg.
Android lists Ogg as an Opus extractor container (developer.android.com/media/platform/supported-formats);
WebM is listed only as a muxer there. Usage: python3 to_ogg.py [extra index.json ...]"""
import glob, json, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
A = os.path.join(ROOT, "app", "assets")


def remux(w):
    o = w[:-5] + ".ogg"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", w, "-c:a", "copy", "-map_metadata", "-1", o], check=True)
    os.unlink(w)
    return o


files = glob.glob(os.path.join(A, "audio", "*", "*.webm")) + glob.glob(os.path.join(A, "brand", "*.webm"))
with ThreadPoolExecutor(4) as ex:
    n = sum(1 for _ in ex.map(remux, files))
for ip in glob.glob(os.path.join(A, "audio", "index_*.json")) + sys.argv[1:]:
    idx = json.load(open(ip))
    for v in idx.values():
        if v.get("file", "").endswith(".webm"):
            v["file"] = v["file"][:-5] + ".ogg"
    json.dump(idx, open(ip, "w"), ensure_ascii=False)
print(n, "clips remuxed to .ogg")
