#!/usr/bin/env python3
"""Validates the course packs (app/assets/content/course_{ja,fa}.json) and prints their counts.
Checks: structure and unique ids; every lesson filled (explanation, ≥4 words, ≥2 sentences, ≥1 grammar note, ≥1
spot-the-error item); age values (0/14/18) and the 18+ unit kept separate; slurs never among a lesson's words or
sentences (explained only); every picture exists, is 256×256 and has a licence + author + source; dialect items cite a
source. Exit code 1 on any problem.   python3 tools/course/validate_course.py [--json counts.json]
"""
import json, pathlib, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
IMG = ROOT / 'app/assets/course_img'


def check(name):
    p = ROOT / f'app/assets/content/course_{name}.json'
    d = json.loads(p.read_text())
    bad, ids = [], set()
    c = dict(levels=0, chapters=0, units=0, lessons=0, words=0, sentences=0, grammar=0, spot_error=0, dialogue_lines=0,
             sensitive=0, slur_warnings=0, explain_lines=0, pictures_used=0, lessons_by_age={'0': 0, '14': 0, '18': 0},
             dialects=0, dialect_items=0, dialect_dialogues=0, conv_lessons=0, conv_ai_lines=0, conv_sourced_lines=0, conv_tips=0, by_level={})
    for k in ('version', 'target', 'learner', 'title', 'intro', 'levels', 'extras', 'sources', 'images'):
        if k not in d:
            bad.append(f'missing {k}')
    pics = set()
    for lv in d['levels']:
        c['levels'] += 1
        bl = c['by_level'].setdefault(lv['id'], {'lessons': 0, 'conv_lessons': 0, 'conv_lines': 0})
        for ch in lv['chapters']:
            c['chapters'] += 1
            for u in ch['units']:
                c['units'] += 1
                ages = {l['age'] for l in u['lessons']}
                if 18 in ages and ages != {18}:
                    bad.append(f"{u['id']}: 18+ lessons must be in their own unit")
                for l in u['lessons']:
                    w = l['id']
                    c['lessons'] += 1
                    if w in ids:
                        bad.append(f'duplicate lesson id {w}')
                    ids.add(w)
                    if l['age'] not in (0, 14, 18):
                        bad.append(f'{w}: age {l["age"]}')
                    c['lessons_by_age'][str(l['age'])] += 1
                    if not l['x'] or len(l['w']) < 4 or len(l['s']) < 2 or not l['g'] or not l['err']:
                        bad.append(f"{w}: not filled (x {len(l['x'])}, w {len(l['w'])}, s {len(l['s'])}, g {len(l['g'])}, err {len(l['err'])})")
                    for it in l['w'] + l['s']:
                        if not it.get('t') or not it.get('r') or not it.get('m'):
                            bad.append(f"{it.get('id')}: text/reading/meaning missing")
                        if it.get('img'):
                            pics.add(it['img'])
                    slurs = {x['w']['t'] for x in l['sens'] if x['slur']}
                    for it in l['w'] + l['s']:
                        if any(s in it['t'] for s in slurs):
                            bad.append(f"{it['id']}: a slur is used in an exercise item")
                    for x in l['sens']:
                        if l['age'] < 14:
                            bad.append(f'{w}: sensitive item in an all-ages lesson')
                        if x['slur'] and l['age'] != 18:
                            bad.append(f'{w}: slur warning outside the 18+ unit')
                        if not x['src'] or not (1 <= x['lvl'] <= 5):
                            bad.append(f"{x['id']}: needs a source and a level 1..5")
                    c['words'] += len(l['w'])
                    c['sentences'] += len(l['s'])
                    c['grammar'] += len(l['g'])
                    c['spot_error'] += len(l['err'])
                    c['dialogue_lines'] += len(l['d'])
                    bl['lessons'] += 1
                    if l.get('dm'):
                        c['conv_lessons'] += 1
                        bl['conv_lessons'] += 1
                        bl['conv_lines'] += len(l['d'])
                        c['conv_tips'] += len(l['dm']['tips'])
                        for x in l['d']:
                            if not x.get('speaker') or not x['speaker'].get('fa') or not x['speaker'].get('ja'):
                                bad.append(f"{w}: dialogue line without a speaker label")
                            if not x.get('t') or not x.get('r') or not x.get('m') or not x.get('src'):
                                bad.append(f"{w}: dialogue line without text/reading/translation/source")
                            c['conv_ai_lines' if x.get('ai') else 'conv_sourced_lines'] += 1
                        if not 12 <= len(l['d']) <= 25:
                            bad.append(f"{w}: conversation has {len(l['d'])} lines (12–25)")
                    c['sensitive'] += len([x for x in l['sens'] if not x['slur']])
                    c['slur_warnings'] += len([x for x in l['sens'] if x['slur']])
                    c['explain_lines'] += len(l['x'])
    for k in pics:
        f = IMG / f'{k}.jpg'
        meta = d['images'].get(k)
        if not f.exists():
            bad.append(f'picture file missing: {k}')
        if not meta or not meta.get('licence') or not meta.get('author') or not meta.get('source'):
            bad.append(f'picture {k}: licence/author/source missing')
        else:
            try:
                from PIL import Image
                if Image.open(f).size != (256, 256):
                    bad.append(f'picture {k}: not 256x256')
            except ImportError:
                pass
    c['pictures_used'] = len(pics)
    for v in c['by_level'].values():
        v['avg_conv_lines'] = round(v['conv_lines'] / v['conv_lessons'], 1) if v['conv_lessons'] else 0
    for dl in d.get('dialects', []):
        c['dialects'] += 1
        c['dialect_items'] += len(dl['items'])
        c['dialect_dialogues'] += len(dl.get('dialogues', []))
        for it in dl['items']:
            if not it.get('src'):
                bad.append(f"{dl['id']}: item without source")
    return c, bad


if __name__ == '__main__':
    out, allbad = {}, []
    for n in ('ja', 'fa'):
        c, bad = check(n)
        out[n] = c
        allbad += [f'course_{n}: {b}' for b in bad]
    print(json.dumps(out, ensure_ascii=False, indent=1))
    if '--json' in sys.argv:
        pathlib.Path(sys.argv[sys.argv.index('--json') + 1]).write_text(json.dumps(out, ensure_ascii=False, indent=1))
    if allbad:
        print('\n'.join(allbad))
        sys.exit(1)
