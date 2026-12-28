#!/usr/bin/env python3
"""Builds the Academy lesson packs from tools/academy/src/*.py into app/assets/content/*.json:
renders every example (display text, kana, exact romaji, tokens; jatok.py) and checks every kanji reading against
JmdictFurigana. Usage: build_lessons.py <JmdictFurigana.json> [pack ...]   (CI: data/.cache)"""
import importlib, json, pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from jatok import render, ReadingCheck  # noqa
ROOT = pathlib.Path(__file__).resolve().parents[2]
OUTDIR = ROOT / 'app/assets/content'
DATE = '2026-12-27'
DATE2 = '2026-12-28'  # fa_course v2: prepositions/را/که, grammar points, taarof drill


def ex(chk, pair, where):
    j, fa = pair[0], pair[1]
    r = render(j)
    chk.check(r, where)
    out = {k: r[k] for k in ('ja', 'kana', 'romaji', 'tok')}
    out['fa'] = fa
    return out


def particles(chk):
    m = importlib.import_module('src.particles')
    items = []
    for p in m.P:
        items.append({
            'id': p['id'], 'p': p['p'], 'r': p['r'], 'kind': p['kind'], 'level': p['level'], 'title': p['title'],
            'summary': p['summary'], 'tips': p.get('tips', []), 'updated': p.get('updated', DATE),
            'uses': [{'fa': u[0], 'ex': [ex(chk, e, p['id']) for e in u[1]]} for u in p['uses']],
        })
    return {'version': 1, 'updated': DATE, 'sources': m.SOURCES, 'items': items,
            'contrasts': [dict(c, ex=[ex(chk, e, c['title']) for e in c['ex']], updated=DATE) for c in m.CONTRASTS],
            'mistakes': [{'title': a, 'text': b} for a, b in m.MISTAKES]}


def verbs(chk):
    m = importlib.import_module('src.verbs')
    return {'version': 1, 'updated': DATE, 'sources': m.SOURCES,
            'items': [{'id': l['id'], 'title': l['title'], 'glyph': l['glyph'], 'text': l['text'], 'updated': l.get('updated', DATE),
                       'ex': [ex(chk, e, l['id']) for e in l['ex']]} for l in m.L]}


def keigo(chk):
    from jatok import kana_to_hepburn
    m = importlib.import_module('src.keigo')

    def rom(k):
        if k in ('—', ''):
            return ''
        return ' / '.join(kana_to_hepburn(x.strip(), x.strip().endswith('う')) or '' for x in k.split('/'))
    verbs = []
    for i, (pl, plk, so, sok, ke, kek, te, fa) in enumerate(m.VERBS):
        verbs.append({'id': f'v{i}', 'plain': pl, 'plain_kana': plk, 'plain_r': rom(plk), 'son': so, 'son_kana': sok, 'son_r': rom(sok),
                      'ken': ke, 'ken_kana': kek, 'ken_r': rom(kek), 'tei': te, 'fa': fa, 'updated': DATE})
    return {'version': 1, 'updated': DATE, 'sources': m.SOURCES,
            'types': [dict({k: t[k] for k in ('id', 'ja', 'r', 'title', 'text')}, ex=[ex(chk, e, t['id']) for e in t['ex']], updated=DATE) for t in m.TYPES],
            'items': verbs,
            'phrases': [dict(id=f'p{i}', cat=c, when=w, updated=DATE, **ex(chk, (j, fa), 'phrase')) for i, (c, j, fa, w) in enumerate(m.PHRASES)],
            'levels': [dict({k: l[k] for k in ('id', 'title', 'text')}, ex=ex(chk, l['ex'], l['id']), updated=DATE) for l in m.LEVELS],
            'mistakes': [{'title': a, 'text': b} for a, b in m.MISTAKES]}


RUBY = re.compile(r'([\u3400-\u9fff\uf900-\ufaff々〆ヵヶ]+)\{([^}]*)\}')


def jtext(chk, s, where):
    """Japanese UI text with hand-written readings 漢字{かんじ}: every pair checked against JmdictFurigana, then
    written as ruby markup 漢字《かんじ》 (core/mode/app_side.dart, RubyText)."""
    if s is None:
        return None
    if isinstance(s, list):
        return [jtext(chk, x, where) for x in s]
    for run, reading in RUBY.findall(s):
        if not chk.ok(run, reading):
            chk.bad.append(f'{where}: {run}{{{reading}}}')
    return RUBY.sub(lambda m: f'{m[1]}《{m[2]}》', s)


def culture(chk):
    m = importlib.import_module('src.culture')
    topics = []
    for t in m.TOPICS:
        w = t['id']
        topics.append({
            'id': w, 'glyph': t['glyph'], 'icon': t['icon'], 'updated': t.get('updated', DATE),
            'title_fa': t['title_fa'], 'iran_fa': t['iran_fa'], 'japan_fa': t['japan_fa'], 'compare_fa': t['compare_fa'], 'tips_fa': t['tips_fa'],
            'title_ja': jtext(chk, t['title_ja'], w), 'iran_ja': jtext(chk, t['iran_ja'], w), 'compare_ja': jtext(chk, t['compare_ja'], w),
            'tips_ja': jtext(chk, t['tips_ja'], w),
            'ex_ja': [ex(chk, e, w) for e in t['ex_ja']],
            'ex_fa': [{'fa': a, 'latin': b, 'ja': jtext(chk, c, w)} for a, b, c in t['ex_fa']],
            'sources': [m.SRC[k] for k in t['sources']],
        })
    return {'version': 1, 'updated': DATE, 'sources': list(m.SRC.values()), 'topics': topics}


def ency(chk):
    m = importlib.import_module('src.ency')
    items = []
    for e in m.E:
        w = e['id']
        it = {k: v for k, v in e.items() if v not in ('', None, [])}
        it.pop('beliefs', None)
        for k in list(it):
            if k == 'ja' or k.endswith('_ja'):
                it[k] = jtext(chk, it[k], w)
        it['beliefs'] = [{'kind': b['kind'], 'fa': b['fa'], 'ja': jtext(chk, b['ja'], w) if b.get('ja') else None, 'evidence': b['ev']} for b in e.get('beliefs', [])]
        it['updated'] = e.get('updated', DATE)
        if not it.get('sources'):
            raise SystemExit(f'{w}: no sources')
        if e['origin'] == 'ir' and not e.get('ja'):
            raise SystemExit(f'{w}: Iran entry needs Japanese text (Japanese-speaker side)')
        items.append(it)
    lab = lambda d: [{'id': k, 'fa': a, 'ja': jtext(chk, b, k)} for k, (a, b) in d.items()]
    return {'version': 1, 'updated': DATE, 'sources': [x for it in items for x in it['sources']][:0] or [{'title': 'Per-entry sources (see each entry)', 'url': 'https://en.wikipedia.org/wiki/Iranian_cuisine'}],
            'cats': lab(m.CATS), 'belief_kinds': lab(m.BELIEF_KIND), 'evidence': lab(m.EVIDENCE), 'items': items}


def fa_course(chk):
    """Persian course for Japanese speakers: alphabet (+ writing-animation outlines), writing rules, taarof."""
    from fontTools.ttLib import TTFont
    import fa_glyphs
    a = importlib.import_module('src.fa_alphabet')
    w = importlib.import_module('src.fa_writing')
    font = TTFont(str(fa_glyphs.FONT))
    zwj = '\u200d'
    letters = []
    for i, (ch, name, name_l, joins, sound, (word, word_l, word_ja), group) in enumerate(a.L):
        forms = {'isolated': ch, 'final': zwj + ch}
        if joins:
            forms.update(initial=ch + zwj, medial=zwj + ch + zwj)
        letters.append({'id': f'l{i:02d}', 'ch': ch, 'name': name, 'name_latin': name_l, 'joins': joins, 'group': group,
                        'sound': jtext(chk, sound, ch), 'forms': forms,
                        'word': {'fa': word, 'latin': word_l, 'ja': jtext(chk, word_ja, ch)},
                        'strokes': fa_glyphs.glyph(ch, font), 'updated': DATE})
    lessons = [{'id': l['id'], 'mark': l['mark'], 'title': jtext(chk, l['title'], l['id']), 'text': jtext(chk, l['text'], l['id']),
                'points': jtext(chk, l.get('points', []), l['id']), 'ex': [{'fa': f, 'latin': x, 'ja': jtext(chk, j, l['id'])} for f, x, j in l['ex']],
                'updated': DATE} for l in w.LESSONS]
    g = importlib.import_module('src.fa_grammar')

    def point(p):
        w = p['id']
        return {'id': w, 'level': p['level'], 'mark': p['mark'], 'title': jtext(chk, p['title'], w), 'text': jtext(chk, p['text'], w),
                'points': jtext(chk, p.get('points', []), w),
                'ex': [{'fa': f, 'latin': x, 'ja': jtext(chk, j, w)} for f, x, j in p['ex']],
                'quiz': [{'q': jtext(chk, q, w), 'options': [jtext(chk, o, w) for o in opts], 'answer': ans, 'explain': jtext(chk, ex_, w),
                          'opt_fa': any('\u0600' <= ch <= '\u06ff' for ch in opts[0])} for q, opts, ans, ex_ in p.get('quiz', [])],
                'updated': p.get('updated', DATE2)}
    for p in g.PREPS + g.GRAMMAR:
        for q in p.get('quiz', []):
            if not (0 <= q[2] < len(q[1])) or len(set(q[1])) != len(q[1]):
                raise SystemExit(f"{p['id']}: bad quiz {q[0]}")
    drill = [{'id': f'd{i}', 'situation': jtext(chk, s, 'drill'), 'options': [{'fa': f, 'latin': x} for f, x in opts], 'answer': ans,
              'explain': jtext(chk, e, 'drill'), 'updated': DATE2} for i, (s, opts, ans, e) in enumerate(g.TAAROF_DRILL)]
    srcs = a.SOURCES + [s for s in g.SOURCES if s not in a.SOURCES]
    return {'version': 2, 'updated': DATE2, 'sources': srcs, 'letters': letters,
            'preps': [point(p) for p in g.PREPS], 'grammar': [point(p) for p in g.GRAMMAR], 'taarof_drill': drill,
            'similar': [{'id': f's{i}', 'letters': x, 'ja': jtext(chk, y, 'similar')} for i, (x, y) in enumerate(a.SIMILAR)],
            'same_sound': [{'id': f'ss{i}', 'sound': s, 'letters': x, 'ja': jtext(chk, y, 'same')} for i, (s, x, y) in enumerate(a.SAME_SOUND)],
            'lessons': lessons,
            'taarof': [{'id': f't{i}', 'fa': f, 'latin': x, 'ja': jtext(chk, j, 'taarof'), 'when': jtext(chk, wh, 'taarof'), 'updated': DATE} for i, (f, x, j, wh) in enumerate(w.TAAROF)]}


DATE3 = '2026-12-28'  # fa_phrases v1: Persian phrasebook + dialogues for Japanese speakers


def fa_phrases(chk):
    """Persian travel phrasebook + dialogues for Japanese speakers (src/fa_phrases.py, src/fa_dialogues.py).
    Japanese readings checked against JmdictFurigana; every Latin reading checked letter by letter against the
    Persian spelling (finglish_check.py)."""
    from finglish_check import check
    P = importlib.import_module('src.fa_phrases')
    D = importlib.import_module('src.fa_dialogues')
    bad = []

    def fl(fa, lat, where):
        r = check(fa, lat)
        if r:
            bad.append(f'{where}: {fa} / {lat}: {r}')
        return lat

    scenes = []
    for sid, title, icon, rows in P.SCENES:
        items = []
        for i, r in enumerate(rows):
            w = f'fp.{sid}.{i:02d}'
            it = {'id': w, 'fa': r[0], 'latin': fl(r[0], r[1], w), 'ja': jtext(chk, r[2], w), 'updated': DATE3}
            if len(r) > 3:
                it['note'] = jtext(chk, r[3], w)
            items.append(it)
        scenes.append({'id': sid, 'title': jtext(chk, title, sid), 'icon': icon, 'items': items, 'updated': DATE3})
    dialogues = []
    for d in D.D:
        cast = {k: {'gender': g, 'role': jtext(chk, role, d['id'])} for k, (g, role) in d['cast'].items()}
        lines = []
        for i, (k, fa, lat, ja) in enumerate(d['lines']):
            w = f"fd.{d['id']}.{i:02d}"
            if k not in cast:
                raise SystemExit(f'{w}: unknown speaker {k}')
            lines.append({'id': w, 'who': k, 'fa': fa, 'latin': fl(fa, lat, w), 'ja': jtext(chk, ja, w)})
        it = {'id': d['id'], 'title': jtext(chk, d['title'], d['id']), 'icon': d['icon'], 'cast': cast, 'lines': lines, 'updated': DATE3}
        if d.get('note'):
            it['note'] = jtext(chk, d['note'], d['id'])
        dialogues.append(it)
    if bad:
        raise SystemExit('Latin readings that do not fit the spelling:\n' + '\n'.join(bad))
    ids = [i['id'] for s in scenes for i in s['items']] + [l['id'] for d in dialogues for l in d['lines']]
    if len(ids) != len(set(ids)):
        raise SystemExit('duplicate ids')
    return {'version': 1, 'updated': DATE3, 'sources': P.SOURCES, 'scenes': scenes, 'dialogues': dialogues}


PACKS = {'particles': particles, 'verbs': verbs, 'keigo': keigo, 'culture': culture, 'ency': ency, 'fa_course': fa_course, 'fa_phrases': fa_phrases}

if __name__ == '__main__':
    chk = ReadingCheck(sys.argv[1])
    names = sys.argv[2:] or list(PACKS)
    for n in names:
        data = PACKS[n](chk)
        if chk.bad:
            raise SystemExit('unverified readings:\n' + '\n'.join(chk.bad))
        (OUTDIR / f'{n}.json').write_text(json.dumps(data, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
        print(n, 'ok', (OUTDIR / f'{n}.json').stat().st_size)
