#!/usr/bin/env python3
"""Reference conjugation table for test/ja_conjugator_test.dart, made by an INDEPENDENT implementation:
japanese-verb-conjugator-v2 1.0.1 (pip, BSD; fork of github.com/jshiohaha/JapaneseVerbConjugator).
Every verb of app/assets/content/conj_words.json whose class that library models (godan incl. 行く, ichidan,
する, noun+する (every 8th, to keep the file small), 来る, ずる via its じる twin) is conjugated on its written form AND its kana
reading. Output: app/test/fixtures/ja_conj_reference.json.gz
Usage: pip install japanese-verb-conjugator-v2==1.0.1 && python3 tools/academy/gen_conj_reference.py
"""
import gzip, json, pathlib
from japanese_verb_conjugator_v2 import generate_japanese_verb_by_str as G, VerbClass as VC

ROOT = pathlib.Path(__file__).resolve().parents[2]
FORMS = {  # engine form id -> library call
    'dict': ('pla', 'nonpast', 'pos'), 'nai': ('pla', 'nonpast', 'neg'), 'ta': ('pla', 'past', 'pos'),
    'nakatta': ('pla', 'past', 'neg'), 'masu': ('pol', 'nonpast', 'pos'), 'masen': ('pol', 'nonpast', 'neg'),
    'mashita': ('pol', 'past', 'pos'), 'masen_deshita': ('pol', 'past', 'neg'), 'te': ('te', 'pla', 'pos'),
    'nakute': ('te', 'pla', 'neg'), 'tara': ('tara', 'pla', 'pos'), 'tari': ('tari', 'pla', 'pos'),
    'ba': ('prov', 'pla', 'pos'), 'volitional': ('vol', 'pla', 'pos'), 'mashou': ('vol', 'pol', 'pos'),
    'potential': ('pot', 'pla', 'pos'), 'imperative': ('imp', 'pla', 'pos'), 'prohibitive': ('imp', 'pla', 'neg'),
    'causative': ('caus', 'pla', 'pos'), 'passive': ('pass', 'pla', 'pos'),
}
LIBCLS = {'godan': VC.GODAN, 'godan_iku': VC.GODAN, 'ichidan': VC.ICHIDAN, 'suru': VC.IRREGULAR, 'kuru': VC.IRREGULAR, 'zuru': VC.ICHIDAN}
DICT_BASED = {'dict', 'prohibitive'}

def norm(s):
    return s.replace('出来る', 'できる')

words = json.load(open(ROOT / 'app/assets/content/conj_words.json', encoding='utf-8'))['words']
out, n_suru = [], 0
for w in words:
    c = w['c']
    if c not in LIBCLS:
        continue
    if c == 'suru' and w['w'] != 'する':
        n_suru += 1
        if n_suru % 8:
            continue
    s, r = w['w'], w['r']
    if c == 'zuru':  # 信ずる -> 信じる (ichidan twin) for the forms not built on the dictionary form
        s2, r2 = s[:-2] + 'じる', r[:-2] + 'じる'
    else:
        s2, r2 = s, r
    row = {'w': s, 'r': r, 'c': c, 'f': {}}
    for fid, args in FORMS.items():
        if c == 'zuru' and fid in DICT_BASED:
            continue
        try:
            fs, fk = G(s2, LIBCLS[c], *args), G(r2, LIBCLS[c], *args)
            if c == 'suru':  # the library writes the potential of する as 出来る
                fs, fk = norm(fs), norm(fk)
        except Exception:
            continue
        if c == 'kuru' and s.endswith('来る') and fs.startswith(s[:-2] + '来'):
            pass
        row['f'][fid] = [fs, fk]
    out.append(row)
p = ROOT / 'app/test/fixtures/ja_conj_reference.json.gz'
with gzip.open(p, 'wt', encoding='utf-8') as f:
    json.dump({'source': 'japanese-verb-conjugator-v2 1.0.1 (BSD)', 'forms': FORMS, 'words': out}, f, ensure_ascii=False, separators=(',', ':'))
print(len(out), 'words', sum(len(x['f']) for x in out), 'forms', p.stat().st_size, 'bytes')
