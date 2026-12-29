#!/usr/bin/env python3
"""Course conversations: plain-text sources → annotated JSON → lesson dialogues in the packs.

Source files tools/course/content/conv/ja_*.txt (Japanese dialogues, Persian-speaker side) and fa_*.txt (Persian
dialogues, Japanese-speaker side). Format, one lesson per block:

    = ja67                                  lesson id
    roles: T=ir_stu F=jp_friend             speaker letter = role id (tools/course/content/conv_roles.py)
    @ کافه‌ی دانشگاه                         a new scene (title in the learner's language)
    T: 日本の文化について話したいです。 | می‌خواهم درباره‌ی فرهنگ ژاپن حرف بزنم.          (ja_*: Japanese | Persian)
    I: سلام، خوش اومدین! | salām, khosh umadin! | こんにちは、いらっしゃい！                  (fa_*: Persian | Latin | Japanese)
    ! 2 «について» نکته‌ی فرهنگی …             a tip tied to line 2; the «fragment» must occur in that line
    src: https://…                           (optional, after a line) the line is taken from that source

Every line without its own source was written for the app by AI and is marked ai=true in the pack; a line that is
exactly a Wikivoyage phrasebook entry (snapshots in data/course/sources) gets that page as its source instead.
Japanese is annotated with tools/course/annot.py (Sudachi proposal, kept only when JmdictFurigana confirms it;
context-dependent words written by hand), Persian Latin is checked letter by letter at build.

    python3 tools/course/conv.py <JmdictFurigana.json>      → writes content/conv/<file>.ann.json for every .txt
"""
import json, pathlib, re, sys, unicodedata

HERE = pathlib.Path(__file__).resolve().parent
CONV = HERE / 'content/conv'
SRC = HERE.parents[1] / 'data/course/sources'
WV = {'fa': ('Persian_phrasebook', 'https://en.wikivoyage.org/wiki/Persian_phrasebook (rev. 5218059, CC BY-SA 4.0)'),
      'ja': ('Japanese_phrasebook', 'https://en.wikivoyage.org/wiki/Japanese_phrasebook (rev. 5445766, CC BY-SA 4.0)')}
AI = 'ai'


def parse(path):
    out, cur, errs = {}, None, []
    for n, raw in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith('#'):
            continue
        where = f'{path.name}:{n}'
        if line.startswith('= '):
            lid = line[2:].strip()
            if lid in out:
                errs.append(f'{where}: lesson {lid} twice')
            cur = out[lid] = {'roles': {}, 'scenes': [], 'lines': [], 'tips': [], 'where': where}
        elif cur is None:
            errs.append(f'{where}: text before the first "= id"')
        elif line.startswith('roles:'):
            for p in line[6:].split():
                k, _, v = p.partition('=')
                cur['roles'][k] = v
        elif line.startswith('@'):
            cur['scenes'].append(line[1:].strip())
        elif line.startswith('!'):
            m = re.match(r'!\s*(\d+)\s*«([^»]+)»\s*(.+)', line)
            if not m:
                errs.append(f'{where}: tip must be "! <line> «fragment» text"')
                continue
            cur['tips'].append({'line': int(m[1]), 'frag': m[2], 'text': m[3].strip(), 'where': where})
        elif line.startswith('src:'):
            if not cur['lines']:
                errs.append(f'{where}: src before any line')
            else:
                cur['lines'][-1]['src'] = line[4:].strip()
        else:
            m = re.match(r'([A-Z][0-9]?):\s*(.+)', line)
            if not m:
                errs.append(f'{where}: cannot read {line!r}')
                continue
            parts = [x.strip() for x in m[2].split(' | ')]
            cur['lines'].append({'who': m[1], 'parts': parts, 'scene': max(0, len(cur['scenes']) - 1), 'where': where})
    return out, errs


def norm_fa(s):
    s = unicodedata.normalize('NFC', s).replace('ي', 'ی').replace('ك', 'ک').replace('\u200c', ' ')
    s = ''.join(c for c in s if not ('\u064b' <= c <= '\u0652'))
    return re.sub(r'[\s،؟!.?…«»:]+', ' ', s).strip()


def norm_ja(s):
    return re.sub(r'[\s、。？！?!…「」]+', '', re.sub(r'\{[^}]*\}', '', s))


def phrasebook(lang):
    name, url = WV[lang]
    t = (SRC / f'{name}.wiki').read_text(encoding='utf-8')
    if lang == 'fa':
        found = re.findall(r'[\u0600-\u06ff\u200c][\u0600-\u06ff\u200c ،؟!.\u064b-\u0652]+', t)
        return {norm_fa(x) for x in found if len(norm_fa(x)) >= 4}, url
    found = re.findall(r'[\u3040-\u30ff\u4e00-\u9fff][\u3040-\u30ff\u4e00-\u9fff、。？！ー]+', t)
    return {norm_ja(x) for x in found if len(norm_ja(x)) >= 4}, url


def annotate(jf):
    sys.path.insert(0, str(HERE))
    from annot import Annot
    A = Annot(jf)
    bad = []
    for f in sorted(CONV.glob('*.txt')):
        lang = f.name[:2]
        data, errs = parse(f)
        bad += errs
        book, book_url = phrasebook(lang)
        res = {}
        for lid, d in data.items():
            o = {'roles': d['roles'], 'scenes': [], 'lines': [], 'tips': []}
            for sc in d['scenes']:
                o['scenes'].append(sc if lang == 'ja' else _try(A.jtext, sc, d['where'], bad))
            for ln in d['lines']:
                p, w = ln['parts'], ln['where']
                need = 2 if lang == 'ja' else 3
                if len(p) != need:
                    bad.append(f'{w}: expected {need} parts separated by " | ", got {len(p)}')
                    continue
                if lang == 'ja':
                    item = {'who': ln['who'], 'scene': ln['scene'], 'ja': _try(A.jatok, p[0], w, bad), 'm': p[1]}
                    key = norm_ja(p[0])
                else:
                    item = {'who': ln['who'], 'scene': ln['scene'], 'fa': p[0], 'lat': p[1], 'm': _try(A.jtext, p[2], w, bad)}
                    key = norm_fa(p[0])
                if ln.get('src'):
                    item['src'], item['ai'] = ln['src'], False
                elif key in book:
                    item['src'], item['ai'] = book_url, False
                else:
                    item['src'], item['ai'] = AI, True
                item['where'] = w
                o['lines'].append(item)
            for t in d['tips']:
                text = t['text'] if lang == 'ja' else _try(A.jtext, t['text'], t['where'], bad)
                if lang == 'ja':
                    text = re.sub(r'⟦([^⟧]+)⟧', lambda m: '⟦' + _try(A.jatok, m[1], t['where'], bad) + '⟧', text)
                o['tips'].append({'line': t['line'], 'frag': t['frag'], 'text': text, 'where': t['where']})
            res[lid] = o
        (CONV / (f.stem + '.ann.json')).write_text(json.dumps(res, ensure_ascii=False, indent=0), encoding='utf-8')
        print(f.name, len(res), 'lessons', sum(len(v['lines']) for v in res.values()), 'lines')
    return bad


def _try(fn, s, where, bad):
    try:
        return fn(s, where)
    except ValueError as e:
        bad.append(str(e))
        return s


def load(lang):
    out = {}
    for f in sorted(CONV.glob(f'{lang}_*.ann.json')):
        for k, v in json.loads(f.read_text(encoding='utf-8')).items():
            if k in out:
                raise SystemExit(f'conversation for {k} in two files')
            out[k] = v
    return out


if __name__ == '__main__':
    b = annotate(sys.argv[1])
    if b:
        print('\n'.join(b))
        sys.exit(1)
