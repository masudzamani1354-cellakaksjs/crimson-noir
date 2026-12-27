"""Writing-animation outlines for the Persian letters, from the app's own font (Vazirmatn, OFL).
For each letter's isolated glyph: every contour as an SVG-like path in a 0..1000 box (y down), the letter body
first (right to left, by the contour's right edge) and the dots after (small separate contours, right to left).
This is a drawing aid made from the font's outlines, NOT an official stroke order; the app says so."""
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import DecomposingRecordingPen

FONT = __import__('pathlib').Path(__file__).resolve().parents[2] / 'app/assets/fonts/Vazirmatn-Regular.ttf'


def contours(font, ch):
    gs = font.getGlyphSet()
    name = font.getBestCmap()[ord(ch)]
    pen = DecomposingRecordingPen(gs)
    gs[name].draw(pen)
    out, cur = [], []
    for op, args in pen.value:
        cur.append((op, args))
        if op in ('closePath', 'endPath'):
            out.append(cur)
            cur = []
    if cur:
        out.append(cur)
    return out


def bbox(c):
    pts = [p for _, a in c for p in a]
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    return min(xs), min(ys), max(xs), max(ys)


def glyph(ch, font):
    cs = contours(font, ch)
    bbs = [bbox(c) for c in cs]
    X0 = min(b[0] for b in bbs); Y0 = min(b[1] for b in bbs); X1 = max(b[2] for b in bbs); Y1 = max(b[3] for b in bbs)
    size = max(X1 - X0, Y1 - Y0) or 1
    sc = 860 / size
    ox = (1000 - (X1 - X0) * sc) / 2
    oy = (1000 - (Y1 - Y0) * sc) / 2
    area = (X1 - X0) * (Y1 - Y0)

    def tx(p):
        return round(ox + (p[0] - X0) * sc), round(oy + (Y1 - p[1]) * sc)

    # a contour inside another (a hole) belongs to it; a small free-standing one is a dot
    def inside(a, b):
        return a[0] >= b[0] and a[1] >= b[1] and a[2] <= b[2] and a[3] <= b[3] and a != b

    def signed(c):
        pts = [a[-1] for _, a in c if a]
        return sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
    outer_sign = max(((abs(signed(c)), signed(c) > 0) for c in cs))[1]
    is_hole = [(signed(c) > 0) != outer_sign for c in cs]
    parts = []
    for k, (c, b) in enumerate(zip(cs, bbs)):
        if is_hole[k]:
            continue  # holes are drawn with their outer contour
        holes = [c2 for j, (c2, b2) in enumerate(zip(cs, bbs)) if is_hole[j] and inside(b2, b)]
        w, h = b[2] - b[0], b[3] - b[1]
        dot = w * h < area * 0.06 and max(w, h) < size * 0.3
        d = []
        for cc in [c] + holes:
            for op, args in cc:
                pts = [tx(p) for p in args]
                if op == 'moveTo':
                    d.append('M%d %d' % pts[0])
                elif op == 'lineTo':
                    d.append('L%d %d' % pts[0])
                elif op == 'qCurveTo':
                    # TrueType implied on-curve points between consecutive off-curve points
                    offs, end = pts[:-1], pts[-1]
                    for i, o in enumerate(offs):
                        nxt = end if i == len(offs) - 1 else ((o[0] + offs[i + 1][0]) // 2, (o[1] + offs[i + 1][1]) // 2)
                        d.append('Q%d %d %d %d' % (o + nxt))
                elif op == 'curveTo':
                    d.append('C%d %d %d %d %d %d' % (pts[0] + pts[1] + pts[2]))
                elif op == 'closePath':
                    d.append('Z')
        parts.append({'dot': dot, 'right': tx((b[2], b[3]))[0], 'd': ' '.join(d)})
    parts.sort(key=lambda p: (p['dot'], -p['right']))
    return [{'dot': p['dot'], 'd': p['d']} for p in parts]


if __name__ == '__main__':
    f = TTFont(str(FONT))
    for ch in 'بپجشکگهی':
        g = glyph(ch, f)
        print(ch, len(g), [p['dot'] for p in g], len(' '.join(p['d'] for p in g)))
