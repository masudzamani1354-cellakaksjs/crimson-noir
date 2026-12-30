#!/usr/bin/env python3
"""Builds the zero-to-advanced course packs from tools/course/content into app/assets/content:
  course_ja.json — «آموزش صفر تا صد ژاپنی», Japanese for Persian speakers (Persian-speaker side)
  course_fa.json — 「ゼロから学ぶペルシア語」, Persian for Japanese speakers (Japanese-speaker side)
Every Japanese reading is checked against JmdictFurigana (nothing guessed: the build stops on an unknown pair);
every Persian Latin reading is checked letter by letter against its spelling (tools/academy/finglish_check.py);
then tools/course/validate_course.py checks structure, completeness, images/licences and the age rules.

    python3 tools/course/build_course.py <JmdictFurigana.json> [ja|fa ...]
"""
import importlib, json, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(ROOT / 'tools/academy'))
from jatok import render, ReadingCheck  # noqa: E402
from finglish_check import check as fcheck  # noqa: E402
import conv as convmod  # noqa: E402
from content.conv_roles import ROLES  # noqa: E402

OUT = ROOT / 'app/assets/content'
IMAGES = json.loads((ROOT / 'data/course/images.json').read_text()) if (ROOT / 'data/course/images.json').exists() else {}
VERSION = {'ja': 5, 'fa': 6}   # 2026-12-31: more teaching steps, sentences and spot-the-error items (content/more_*.py)
UPDATED = '2026-12-31'
INLINE_JA = re.compile(r'⟦([^⟧]+)⟧')
INLINE_FA = re.compile(r'⟪([^|⟫]+)\|([^⟫]+)⟫')
RUBY = re.compile(r'([\u3400-\u9fff\uf900-\ufaff々〆ヵヶ]+)\{([^}]*)\}')
KANJI = re.compile(r'[\u3400-\u9fff\uf900-\ufaff]')


class Ctx:
    def __init__(self, jf):
        self.chk = ReadingCheck(jf)
        self.bad = []
        self.used_img = set()

    # ── Japanese (target language on the fa side; UI language on the ja side)
    def ja(self, s, where):
        s = re.sub(r'([。！？、])(?=\S)', r'\1 ', s)
        if s.startswith('〜') and len(s) > 1:  # a pattern ending (〜たら): render the rest, keep the tilde
            r = self.ja(s[1:].lstrip(), where)
            return {**r, 'ja': '〜' + r['ja'], 'kana': '〜' + r['kana'], 'romaji': '~' + r['romaji'],
                    'tok': [['〜', '~', '〜']] + r['tok']}
        try:
            r = render(s)
        except ValueError as e:
            self.bad.append(f'{where}: {e}')
            return {'ja': s, 'kana': s, 'romaji': '', 'tok': [], 'pairs': []}
        self.chk.check(r, where)
        return r

    def ja_obj(self, s, where):
        r = self.ja(s, where)
        return {'t': r['ja'], 'k': r['kana'], 'r': r['romaji'], 'tok': r['tok']}

    def fa_text(self, s, where):
        """Persian learner text with ⟦jatok⟧ inline Japanese → «日本語 (romaji)»."""
        if s is None:
            return None
        if isinstance(s, (list, tuple)):
            return [self.fa_text(x, where) for x in s]

        def rep(m):
            r = self.ja(m[1], where)
            return f"{r['ja']} ({r['romaji']})" if r['romaji'] and r['romaji'] != r['ja'] else r['ja']
        return INLINE_JA.sub(rep, s)

    def jtext(self, s, where):
        """Japanese UI text: 漢字{かな} checked → 漢字《かな》; ⟪fa|latin⟫ checked → 「fa（latin）」; a kanji without a
        reading is an error (the Japanese side shows readings on every kanji word it teaches with)."""
        if s is None:
            return None
        if isinstance(s, (list, tuple)):
            return [self.jtext(x, where) for x in s]

        def fa(m):
            self.fl(m[1], m[2], where)
            return f'{m[1]}（{m[2]}）'
        s = INLINE_FA.sub(fa, s)
        for run, reading in RUBY.findall(s):
            if not self.chk.ok(run, reading):
                self.bad.append(f'{where}: {run}{{{reading}}}')
        out = RUBY.sub(lambda m: f'{m[1]}《{m[2]}》', s)
        bare = re.sub(r'[\u3400-\u9fff\uf900-\ufaff々]+《[^》]*》', '', out)
        if KANJI.search(bare):
            self.bad.append(f'{where}: kanji without reading in {s!r}')
        return out

    # ── Persian
    def fl(self, fa, lat, where):
        r = fcheck(fa, lat)
        if r:
            self.bad.append(f'{where}: Latin does not fit «{fa}» / {lat}: {r}')
        return lat

    def img(self, k, where):
        if k is None:
            return None
        if k not in IMAGES:
            self.bad.append(f'{where}: image {k} has no licence record (run tools/course/fetch_images.py)')
        self.used_img.add(k)
        return k


def load_more(target):
    """More teaching steps per lesson (content/more_<target>_*.py, dict M: lesson id → x/g/s/err/w lists), appended
    after the lesson's own items so earlier item ids stay the same."""
    out = {}
    for p in sorted((HERE / 'content').glob(f'more_{target}_*.py')):
        for k, v in importlib.import_module(f'content.{p.stem}').M.items():
            for kk, vv in v.items():  # several files may add to one lesson
                out.setdefault(k, {}).setdefault(kk, []).extend(vv)
    return out


def with_more(l, more):
    m = more.get(l['id'])
    if not m:
        return l
    l = dict(l)
    for k in ('x', 'w', 's', 'g', 'err'):
        have = {_norm(x) for x in l.get(k, [])}
        add = []
        for x in m.get(k, []):  # an added item that repeats one the lesson already has is dropped (same text)
            if _norm(x) not in have:
                have.add(_norm(x))
                add.append(x)
            else:
                DROPPED.append(f"{l['id']}.{k}: {_norm(x)}")
        l[k] = list(l.get(k, [])) + add
    return l


DROPPED = []


def _norm(x):
    s = x if isinstance(x, str) else x[0]
    return re.sub(r'[\s^]|\{[^}]*\}', '', s)


def tokens_fa(fa):
    return [w for w in re.split(r'\s+', fa.strip()) if w]


# ────────────────────────────────────────────────────── Japanese course (Persian-speaker side)

def build_ja(c):
    mods = [importlib.import_module(f'content.{m}') for m in ('ja_n5a', 'ja_n5b', 'ja_real', 'ja_n4', 'ja_n3', 'ja_n2', 'ja_n2b', 'ja_n1')]
    meta = importlib.import_module('content.ja_meta')
    more = load_more('ja')

    def word(w, where, i):
        o = c.ja_obj(w[0], where)
        o.pop('tok')
        o.update(id=f'{where}.w{i}', m=w[1])
        if len(w) > 2 and w[2]:
            o['img'] = c.img(w[2], where)
        return o

    def sent(s, where, i):
        o = c.ja_obj(s[0], where)
        o.update(id=f'{where}.s{i}', m=s[1])
        return o

    def sens(x, where, i):
        o = {'id': f'{where}.x{i}', 'w': c.ja_obj(x['w'], where), 'tr': x['tr'], 'lit': c.fa_text(x.get('lit'), where),
             'imp': c.fa_text(x.get('imp'), where), 'lvl': x['lvl'], 'reg': x['reg'], 'use': c.fa_text(x['use'], where),
             'ex': ({**c.ja_obj(x['ex'][0], where), 'm': x['ex'][1]} if x.get('ex') else None),
             'diff': c.fa_text(x.get('diff'), where), 'cult': c.fa_text(x.get('cult'), where), 'ok': c.fa_text(x['ok'], where),
             'src': x['src'], 'slur': x.get('slur', False)}
        o['w'].pop('tok')
        return o

    def lesson(l, n):
        w = l['id']
        l = with_more(l, more)
        out = {'id': w, 'n': n, 'title': l['t'], 'goal': l['goal'], 'age': l['age'],
               'x': c.fa_text(l['x'], w),
               'w': [word(x, w, i) for i, x in enumerate(l['w'])],
               's': [sent(x, w, i) for i, x in enumerate(l['s'])],
               'g': [{'title': a, 'text': c.fa_text(b, w)} for a, b in l['g']],
               'err': [{'wrong': c.ja_obj(a, w), 'right': c.ja_obj(b, w), 'why': c.fa_text(y, w)} for a, b, y in l['err']],
               'd': [{'who': a, **c.ja_obj(b, w), 'm': m} for a, b, m in l['d']],
               'sens': [sens(x, w, i) for i, x in enumerate(l['sens'])]}
        if l.get('link'):
            out['link'] = {'route': l['link'][0], 'label': l['link'][1]}
        dialogue(c, 'ja', out, CONV_JA.get(w))
        return out
    return assemble('ja', meta, [ch for m in mods for ch in m.CHAPTERS], lesson, c)


# ────────────────────────────────────────────────────── Persian course (Japanese-speaker side)

def build_fa(c):
    mods = [importlib.import_module(f'content.{m}') for m in ('fa_a1a', 'fa_a1b', 'fa_real', 'fa_a2', 'fa_b1', 'fa_b2', 'fa_c1', 'fa_c1b', 'fa_c2')]
    meta = importlib.import_module('content.fa_meta')
    more = load_more('fa')

    def fobj(fa, lat, where):
        return {'t': fa, 'k': None, 'r': c.fl(fa, lat, where), 'tok': tokens_fa(fa)}

    def word(x, where, i):
        o = fobj(x[0], x[1], where)
        o.pop('tok')
        o.update(id=f'{where}.w{i}', m=c.jtext(x[2], where))
        if len(x) > 3 and x[3]:
            o['img'] = c.img(x[3], where)
        return o

    def sens(x, where, i):
        return {'id': f'{where}.x{i}', 'w': {'t': x['w'], 'k': None, 'r': c.fl(x['w'], x['pr'], where)}, 'tr': c.jtext(x['tr'], where),
                'lit': c.jtext(x.get('lit'), where), 'imp': c.jtext(x.get('imp'), where), 'lvl': x['lvl'], 'reg': c.jtext(x['reg'], where),
                'use': c.jtext(x['use'], where),
                'ex': ({**fobj(x['ex'][0], x['ex'][1], where), 'm': c.jtext(x['ex'][2], where)} if x.get('ex') else None),
                'diff': c.jtext(x.get('diff'), where), 'cult': c.jtext(x.get('cult'), where), 'ok': c.jtext(x['ok'], where),
                'src': x['src'], 'slur': x.get('slur', False)}

    def lesson(l, n):
        w = l['id']
        l = with_more(l, more)
        out = {'id': w, 'n': n, 'title': c.jtext(l['t'], w), 'goal': c.jtext(l['goal'], w), 'age': l['age'],
               'x': c.jtext(l['x'], w),
               'w': [word(x, w, i) for i, x in enumerate(l['w'])],
               's': [{**fobj(a, b, w), 'id': f'{w}.s{i}', 'm': c.jtext(m, w)} for i, (a, b, m) in enumerate(l['s'])],
               'g': [{'title': c.jtext(a, w), 'text': c.jtext(b, w)} for a, b in l['g']],
               'err': [{'wrong': fobj(a, al, w), 'right': fobj(b, bl, w), 'why': c.jtext(y, w)} for a, al, b, bl, y in l['err']],
               'd': [{'who': a, **fobj(b, bl, w), 'm': c.jtext(m, w)} for a, b, bl, m in l['d']],
               'sens': [sens(x, w, i) for i, x in enumerate(l['sens'])]}
        if l.get('link'):
            out['link'] = {'route': l['link'][0], 'label': c.jtext(l['link'][1], w)}
        dialogue(c, 'fa', out, CONV_FA.get(w))
        return out
    return assemble('fa', meta, [ch for m in mods for ch in m.CHAPTERS], lesson, c)


CONV_JA, CONV_FA = convmod.load('ja'), convmod.load('fa')
AI_NOTE = {'ja': 'این گفت‌وگو را هوش مصنوعی برای برنامه نوشته است (جمله‌هایی که منبع دارند جدا علامت خورده‌اند). خوانش‌ها با JmdictFurigana بررسی شده‌اند.',
           'fa': 'この会話{かいわ}はアプリのためにAIが書{か}いたものです（出典{しゅってん}のある文{ぶん}には印{しるし}があります）。ラテン文字{もじ}の読{よ}みはつづりと照{て}らし合{あ}わせてあります。'}


def dialogue(c, target, out, d):
    """Replaces the lesson's short dialogue with its conversation (content/conv): speakers with clear labels in both
    languages, scenes, one reading + translation + source per line, tips tied to a line that really is in it."""
    if not d:
        return
    w = out['id']
    lines, used = [], {}
    for i, ln in enumerate(d['lines']):
        rid = d['roles'].get(ln['who'])
        if rid not in ROLES:
            c.bad.append(f"{ln['where']}: speaker {ln['who']} has no role (roles: {d['roles']})")
            continue
        fa_l, ja_l, party = ROLES[rid]
        used[rid] = party
        spk = {'id': rid, 'fa': fa_l, 'ja': c.jtext(ja_l, w), 'party': party}
        if target == 'ja':
            body = c.ja_obj(ln['ja'], ln['where'])
        else:
            body = {'t': ln['fa'], 'k': None, 'r': c.fl(ln['fa'], ln['lat'], ln['where']), 'tok': tokens_fa(ln['fa'])}
        m = ln['m'] if target == 'ja' else c.jtext(ln['m'], ln['where'])
        lines.append({'who': ln['who'], 'speaker': spk, 'scene': ln['scene'], **body, 'm': m, 'src': ln['src'], 'ai': ln['ai']})
    if 'learner' not in used.values() or 'local' not in used.values():
        c.bad.append(f'{w}: a conversation needs the learner and a native speaker (roles {d["roles"]})')
    tips = []
    for t in d['tips']:
        k = t['line'] - 1
        if not 0 <= k < len(lines):
            c.bad.append(f"{t['where']}: tip points at line {t['line']} (dialogue has {len(lines)})")
            continue
        if t['frag'] not in lines[k]['t']:
            c.bad.append(f"{t['where']}: tip fragment «{t['frag']}» is not in line {t['line']} ({lines[k]['t']})")
            continue
        tips.append({'line': k, 'frag': t['frag'], 'text': c.fa_text(t['text'], t['where']) if target == 'ja' else c.jtext(t['text'], t['where']), 'ai': True})
    tx = (lambda s: s) if target == 'ja' else (lambda s: c.jtext(s, w))
    out['d'] = lines
    out['dm'] = {'scenes': [tx(s) for s in d['scenes']] or [None], 'tips': tips,
                 'ai_lines': sum(1 for x in lines if x['ai']), 'note': tx(AI_NOTE[target]) if target == 'fa' else AI_NOTE[target]}


def assemble(target, meta, chapters, lesson, c):
    tx = c.fa_text if target == 'ja' else c.jtext
    by_id = {ch[0]: ch for ch in chapters}
    levels, n = [], 0
    for lid, title, desc, ch_ids in meta.LEVELS:
        chs = []
        for cid in ch_ids:
            if cid not in by_id:
                raise SystemExit(f'level {lid}: chapter {cid} missing')
            _, ctitle, units = by_id[cid]
            us = []
            for uid, utitle, lessons in units:
                ls = []
                for l in lessons:
                    n += 1
                    ls.append(lesson(l, n))
                us.append({'id': uid, 'title': tx(utitle, uid), 'age': max([l['age'] for l in lessons] + [0]) if all(l['age'] for l in lessons) else 0, 'lessons': ls})
            chs.append({'id': cid, 'title': tx(ctitle, cid), 'units': us})
        levels.append({'id': lid, 'title': tx(title, lid), 'desc': tx(desc, lid), 'chapters': chs})
    used = sorted(c.used_img)
    pack = {'version': VERSION[target], 'updated': UPDATED, 'target': target, 'learner': 'fa' if target == 'ja' else 'ja',
            'title': tx(meta.TITLE, 'meta'), 'intro': tx(meta.INTRO, 'meta'), 'levels': levels,
            'extras': [{'id': e[0], 'title': tx(e[1], e[0]), 'desc': tx(e[2], e[0]), 'route': e[3], 'age': e[4] if len(e) > 4 else 0} for e in meta.EXTRAS],
            'dialects': build_dialects(meta, c, target),
            'sources': meta.SOURCES,
            'images': {k: {x: IMAGES[k].get(x) for x in ('commons', 'licence', 'licence_url', 'author', 'source')} for k in used if k in IMAGES}}
    return pack


from content.dialects_extra import EXTRA as DIALECT_EXTRA  # noqa: E402
NO_SOURCE = {'ja': 'برای این گویش هنوز منبعِ معتبری با مثال پیدا نکرده‌ایم؛ مثالی ساخته یا حدس زده نمی‌شود.',
             'fa': 'この言葉{ことば}の例{れい}がのっている確{たし}かな出典{しゅってん}がまだ見{み}つかっていません。例{れい}を作{つく}ったり推測{すいそく}したりはしません。'}


def dialect_item(c, target, it, where):
    if target == 'ja':
        return {'std': c.ja_obj(it['std'], where), 'dia': {'t': it['dia'], 'k': it.get('kana', it['dia']), 'r': it.get('dia_r')}, 'm': it['m'],
                'note': c.fa_text(it.get('note'), where), 'src': it['src']}
    return {'std': {'t': it['std'], 'r': c.fl(it['std'], it['std_l'], where)}, 'dia': {'t': it['dia'], 'r': it.get('dia_r')},
            'm': c.jtext(it['m'], where), 'note': c.jtext(it.get('note'), where), 'src': it['src']}


def build_dialects(meta, c, target):
    out = []
    for d in getattr(meta, 'DIALECTS', []):
        w = d['id']
        items = []
        for i, it in enumerate(d['items']):
            where = f'{w}.{i}'
            if target == 'ja':
                o = {'std': c.ja_obj(it['std'], where), 'dia': c.ja_obj(it['dia'], where), 'm': it['m'], 'note': c.fa_text(it.get('note'), where), 'src': it['src']}
            else:
                o = {'std': {'t': it['std'], 'r': c.fl(it['std'], it['std_l'], where)}, 'dia': {'t': it['dia'], 'r': (it['dia_l'] if it.get('dia_l_src') else c.fl(it['dia'], it['dia_l'], where)) if it.get('dia_l') else None},
                     'm': c.jtext(it['m'], where), 'note': c.jtext(it.get('note'), where), 'src': it['src']}
            items.append(o)
        tx = c.fa_text if target == 'ja' else c.jtext
        extra = DIALECT_EXTRA.get(target, {}).get(w, {})
        for i, it in enumerate(extra.get('items', [])):
            items.append(dialect_item(c, target, it, f'{w}.x{i}'))
        dialogues = []
        for k, dg in enumerate(extra.get('dialogues', [])):
            where = f'{w}.d{k}'
            lines = []
            for j, ln in enumerate(dg['lines']):
                o = {'who': ln['who'], 'speaker': {'fa': ln['spk'][0], 'ja': c.jtext(ln['spk'][1], where)}, 't': ln['t'], 'r': ln.get('r'),
                     'm': ln['m'] if target == 'ja' else c.jtext(ln['m'], where), 'src': ln['src'], 'ai': ln.get('ai', False)}
                if ln.get('std'):  # the same line in the standard language, with its checked reading
                    o['std'] = c.ja_obj(ln['std'], where) if target == 'ja' else {'t': ln['std'], 'r': c.fl(ln['std'], ln['std_l'], where)}
                if target == 'ja' and ln.get('kana'):
                    o['t'], o['k'] = ln['t'], ln['kana']
                if not o['src']:
                    c.bad.append(f'{where}.{j}: dialect dialogue line without a source')
                lines.append(o)
            dialogues.append({'title': tx(dg['title'], where), 'note': tx(dg.get('note'), where), 'lines': lines, 'sources': dg['sources']})
        status = 'sourced' if (items or dialogues) else 'no_source'
        o = {'id': w, 'kind': d['kind'], 'title': tx(d['title'], w), 'where': tx(d['where'], w), 'about': tx(extra.get('about', d['about']), w),
             'sounds': tx(d.get('sounds', []), w), 'polite': tx(d.get('polite'), w), 'items': items, 'dialogues': dialogues,
             'status': status, 'sources': d['sources'] + [x for x in extra.get('sources', []) if x not in d['sources']]}
        if status == 'no_source':
            o['no_source'] = tx(NO_SOURCE[target], w)
        out.append(o)
    return out


if __name__ == '__main__':
    import kanji_review
    if kanji_review.check():
        raise SystemExit('single-kanji readings not reviewed in context:\n' + '\n'.join(kanji_review.check()))
    c = Ctx(sys.argv[1])
    which = sys.argv[2:] or ['ja', 'fa']
    for t in which:
        c.used_img = set()
        pack = build_ja(c) if t == 'ja' else build_fa(c)
        if c.chk.bad or c.bad:
            raise SystemExit('problems:\n' + '\n'.join(c.chk.bad + c.bad))
        p = OUT / f'course_{t}.json'
        p.write_text(json.dumps(pack, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
        print(p.name, 'ok', p.stat().st_size)
