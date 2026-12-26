#!/usr/bin/env python3
"""Precomputes Google Mecari readings (furigana) and pitch accent for the app's bundled Japanese content.

    python3 tools/mecari/precompute.py            # writes app/assets/db/mecari_content.json.gz
    python3 tools/mecari/precompute.py --check    # rebuilds in memory, fails if the committed file differs

Inputs:  app/assets/content/{grammar,dialogues,phrasebook}.json (every "ja" string: grammar examples,
         register lines and exercise answers, dialogue lines, phrasebook items).
Engine:  pymecari 0.4.0 (unofficial Python binding of the official Mecari C++ core; pip install pymecari==0.4.0)
Models:  the official google/mecari release models-20261223 (Apache-2.0), downloaded into tools/mecari/.models
         (or $MECARI_MODELS_DIR) and checked against the pinned SHA-256 below:
           mecari_readings.bin        -> furigana (traditional readings: 東京 とうきょう, は stays は)
           mecari_readings_pitch.bin  -> accent phrases and downstep (same reading style)
Output (v1, gzip JSON, deterministic):
  {"v":1, "engine":{...}, "items":{ "<ja>": [tokens, phrases] }}
    tokens  = [[surface, reading|null, start, end], ...]   from the readings model
              reading: hiragana, null for punctuation / special tokens; start/end: UTF-16 offsets in <ja>
    phrases = [[start, end, kana, nucleus], ...]           from the readings_pitch model
              kana: the phrase's reading (hiragana); nucleus: 0 = flat (heiban), n = pitch falls after mora n,
              -1 = the model gave no accent for part of the phrase (the app then draws no pitch for it)
Nothing is invented: a token without a reading stays null, and the app shows nothing for it.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import os
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONTENT = ROOT / "app" / "assets" / "content"
OUT = ROOT / "app" / "assets" / "db" / "mecari_content.json.gz"

PYMECARI_VERSION = "0.4.0"
RELEASE = "models-20261223"
MODELS = {
    "readings": ("mecari_readings.bin", 17814192, "136fd0e0f759f86e44c90d97f07d3d6694405985ef401460b34ff13cc86068b3"),
    "readings_pitch": ("mecari_readings_pitch.bin", 29896240, "dd09fba8916d40eff1c0690c7c7e76ed352d993841f28f48bd176e2d527f61ea"),
}


def model_path(key: str) -> Path:
    name, size, sha = MODELS[key]
    d = Path(os.environ.get("MECARI_MODELS_DIR", Path(__file__).resolve().parent / ".models"))
    d.mkdir(parents=True, exist_ok=True)
    p = d / name
    if not p.exists() or p.stat().st_size != size:
        url = f"https://github.com/google/mecari/releases/download/{RELEASE}/{name}"
        print(f"downloading {url}", file=sys.stderr)
        tmp = p.with_suffix(".part")
        with urllib.request.urlopen(url, timeout=120) as r, open(tmp, "wb") as f:
            while chunk := r.read(1 << 20):
                f.write(chunk)
        tmp.replace(p)
    h = hashlib.sha256(p.read_bytes()).hexdigest()
    if h != sha:
        p.unlink()
        raise SystemExit(f"{name}: SHA-256 {h} != {sha}")
    return p


def texts() -> list[str]:
    out: set[str] = set()

    def add(s):
        if isinstance(s, str) and s.strip():
            out.add(s)

    g = json.loads((CONTENT / "grammar.json").read_text("utf-8"))
    for pt in g.get("points", []):
        for e in pt.get("examples", []):
            add(e.get("ja"))
        for r in (pt.get("registers") or {}).values():
            if isinstance(r, dict):
                add(r.get("ja"))
        ex = pt.get("exercise") or {}
        add(ex.get("answer_ja"))
    d = json.loads((CONTENT / "dialogues.json").read_text("utf-8"))
    for dl in d.get("dialogues", []):
        for line in dl.get("lines", []):
            add(line.get("ja"))
    pb = json.loads((CONTENT / "phrasebook.json").read_text("utf-8"))
    for sc in pb.get("scenarios", []):
        for it in sc.get("items", []):
            add(it.get("ja"))
    return sorted(out)


def utf16_offsets(s: str) -> list[int]:
    """Code point index -> UTF-16 index (len(s)+1 entries)."""
    o = [0]
    for ch in s:
        o.append(o[-1] + (2 if ord(ch) > 0xFFFF else 1))
    return o


def encode_tokens(text: str, res) -> list:
    u = utf16_offsets(text)
    toks = []
    for t in res.tokens:
        parts = [p for p in t.pron_parts if not p.is_special and p.pron]
        reading = "".join(p.pron for p in parts) if parts else None
        toks.append([t.surface, reading, u[t.start], u[t.end]])
    return toks


def encode_phrases(text: str, res) -> list:
    u = utf16_offsets(text)
    phrases = []
    cur = None
    for t in res.tokens:
        for p in t.pron_parts:
            if p.is_special or not p.pron:
                continue
            if cur is None or p.phrase_start:
                if cur is not None:
                    phrases.append(cur)
                cur = {"s": u[t.start], "e": u[t.end], "kana": "", "moras": 0, "nucleus": 0, "known": True}
            n = len(p.moras)
            if not p.has_accent or p.accent_type is None:
                cur["known"] = False
            elif p.accent_type > 0 and cur["nucleus"] == 0:
                cur["nucleus"] = cur["moras"] + p.accent_type
            cur["kana"] += p.pron
            cur["moras"] += n
            cur["e"] = u[t.end]
    if cur is not None:
        phrases.append(cur)
    return [[c["s"], c["e"], c["kana"], c["nucleus"] if c["known"] else -1] for c in phrases]


def build() -> tuple[bytes, dict]:
    import pymecari

    if pymecari.__version__ != PYMECARI_VERSION:
        raise SystemExit(f"pymecari {PYMECARI_VERSION} required (found {pymecari.__version__})")
    items = texts()
    ar = pymecari.Analyzer(model_path=str(model_path("readings")))
    ap = pymecari.Analyzer(model_path=str(model_path("readings_pitch")))
    rr = ar.analyze_batch(items)
    rp = ap.analyze_batch(items)
    out = {}
    stats = {"texts": len(items), "tokens": 0, "no_reading": 0, "phrases": 0, "phrases_no_accent": 0,
             "reading_agree": 0}
    for text, a, b in zip(items, rr, rp):
        toks = encode_tokens(text, a)
        phr = encode_phrases(text, b)
        out[text] = [toks, phr]
        stats["tokens"] += len(toks)
        stats["no_reading"] += sum(1 for t in toks if t[1] is None and t[0].strip())
        stats["phrases"] += len(phr)
        stats["phrases_no_accent"] += sum(1 for p in phr if p[3] < 0)
        if "".join(t[1] or "" for t in toks) == "".join(p[2] for p in phr):
            stats["reading_agree"] += 1
    doc = {
        "v": 1,
        "engine": {
            "name": "Google Mecari (Apache-2.0)",
            "binding": f"pymecari {PYMECARI_VERSION}",
            "release": RELEASE,
            "models": {k: {"file": v[0], "sha256": v[2]} for k, v in MODELS.items()},
        },
        "items": out,
    }
    raw = json.dumps(doc, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode("utf-8")
    return gzip.compress(raw, compresslevel=9, mtime=0), stats


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="fail if the committed output is out of date")
    ap.add_argument("--out", type=Path, default=OUT)
    a = ap.parse_args()
    data, stats = build()
    print(json.dumps(stats), file=sys.stderr)
    if a.check:
        old = gzip.decompress(a.out.read_bytes()) if a.out.exists() else b""
        if old != gzip.decompress(data):
            raise SystemExit(f"{a.out} is out of date: run python3 tools/mecari/precompute.py")
        print("up to date", file=sys.stderr)
        return
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_bytes(data)
    print(f"wrote {a.out} ({len(data)} bytes)", file=sys.stderr)


if __name__ == "__main__":
    main()
