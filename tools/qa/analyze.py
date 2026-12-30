#!/usr/bin/env python3
"""QA sweep report (app/test/qa_sweep_test.dart → <dir>/qa_report.jsonl + PNG photos).

Adds a contrast check: for every visible paragraph of every photo, the background is the most common colour inside
the paragraph's box and the text colour is the pixel colour farthest from it (the glyph cores); the WCAG contrast
ratio of the two is compared with 4.5 (text under 18 px, not bold) or 3.0 (large / bold). Very small boxes and
text over photos (many colours) are skipped.

Writes <dir>/findings.json (deduplicated by kind + route + detail) and <dir>/summary.md.
  python3 tools/qa/analyze.py app/build/qa
"""
import collections
import json
import os
import sys

from PIL import Image


def lum(c):
    def ch(v):
        v /= 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = c[:3]
    return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)


def ratio(a, b):
    la, lb = lum(a), lum(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def dist(a, b):
    return sum((x - y) ** 2 for x, y in zip(a[:3], b[:3]))


def contrast(img, box, scale):
    l, t, r, b = [int(round(v * scale)) for v in box]
    l, t = max(l, 0), max(t, 0)
    r, b = min(r, img.width), min(b, img.height)
    if r - l < 6 or b - t < 6:
        return None
    crop = img.crop((l, t, r, b))
    if crop.width * crop.height > 400_000:
        crop = crop.resize((crop.width // 2, crop.height // 2))
    px = list(crop.get_flattened_data()) if hasattr(crop, 'get_flattened_data') else list(crop.getdata())
    cnt = collections.Counter(px)
    bg, n = cnt.most_common(1)[0]
    if n < 0.35 * len(px):
        return None  # busy background (photo, gradient): not judged here
    far = sorted(cnt.items(), key=lambda kv: -dist(kv[0], bg))
    # the farthest colour that covers a few pixels (ignores single anti-aliasing specks)
    need = max(3, len(px) // 400)
    acc = 0
    fg = far[0][0]
    for c, k in far:
        acc += k
        if acc >= need:
            fg = c
            break
    return ratio(fg, bg), bg, fg


def main(d):
    path = os.path.join(d, 'qa_report.jsonl')
    rows = []
    if os.path.exists(path):
        for line in open(path, encoding='utf-8'):
            line = line.strip()
            if line:
                rows.append(json.loads(line))
    findings = collections.OrderedDict()

    def add(kind, cfg, route, step, detail):
        key = (kind, route, str(detail))
        if key in findings:
            findings[key]['count'] += 1
            return
        findings[key] = {'kind': kind, 'cfg': cfg, 'route': route, 'step': step, 'detail': detail, 'count': 1}

    shots = 0
    for j in rows:
        if j['kind'] != 'shot':
            add(j['kind'], j['cfg'], j['route'], j['step'], j['detail'])
            continue
        shots += 1
        f = os.path.join(d, j['detail']['file'])
        if not os.path.exists(f):
            continue
        img = Image.open(f).convert('RGB')
        texts = j['detail'].get('texts') or []
        # logical → pixels: the photo is the whole view
        scale = img.width / (360.0 if img.width <= 720 else 1080 / 2.625)
        for tx in texts:
            if tx['b'] - tx['t'] < 6 or tx['r'] - tx['l'] < 8:
                continue
            res = contrast(img, (tx['l'], tx['t'], tx['r'], tx['b']), scale)
            if res is None:
                continue
            cr, bg, fg = res
            if cr < 1.15:
                continue  # nothing drawn there (glyph missing in the test fonts, emoji, clipped away): not a colour question
            if not any(ch.isalnum() for ch in tx['text']):
                continue  # emoji / symbols only
            large = tx.get('fs', 14) >= 18 or (tx.get('bold') and tx.get('fs', 14) >= 14)
            need = 3.0 if large else 4.5
            if tx.get('op', 1.0) < 0.6:
                continue  # deliberately faded (disabled / locked / behind a dialog barrier)
            if cr < need - 0.05:
                sev = 'contrast-bad' if cr < 3.0 else 'contrast-low'
                add(sev, j['cfg'], j['route'], j['detail']['file'], f"{cr:.2f} fg#{fg[0]:02x}{fg[1]:02x}{fg[2]:02x} bg#{bg[0]:02x}{bg[1]:02x}{bg[2]:02x} fs{tx.get('fs')}: {tx['text'][:60]}")
    out = list(findings.values())
    json.dump(out, open(os.path.join(d, 'findings.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    by = collections.Counter(f['kind'] for f in out)
    order = ['exception', 'dead', 'placeholder', 'chrome-lang', 'rtl-ja', 'ltr-fa', 'offscreen', 'spinner', 'contrast-bad', 'contrast-low', 'duplicate', 'truncated', 'redirect', 'dead-selected']
    with open(os.path.join(d, 'summary.md'), 'w', encoding='utf-8') as s:
        cfg = rows[0]['cfg'] if rows else '?'
        s.write(f'## QA sweep {cfg}: {shots} photos\n\n')
        s.write(' · '.join(f'{k} {by[k]}' for k in order if by[k]) + '\n\n')
        for k in order[:9]:
            for f in out:
                if f['kind'] == k:
                    s.write(f"- **{k}** `{f['route']}` {f['step'][:80]} — {str(f['detail'])[:160]}\n")
    print(open(os.path.join(d, 'summary.md'), encoding='utf-8').read()[:4000])


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'app/build/qa')
