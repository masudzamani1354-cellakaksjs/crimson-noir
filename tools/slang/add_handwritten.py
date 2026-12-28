#!/usr/bin/env python3
"""Append hand-written rows (slang-3, 2026-12-28) to the committed TSVs. Maintenance helper, run once.

    python3 tools/slang/add_handwritten.py --work <dir with sel_*.tsv, cand_*.tsv, out/*.tsv, raw/> --cache data/.cache

Every meaning in out/*.tsv was written by hand (plain Persian / Japanese) from the source definition next to it:
  Japanese rows  ← the JMdict English gloss of that entry + sense (seq/sense recorded in the row);
  Persian rows   ← the fa.wiktionary definition (fawikt:<page>), the en.wiktionary definition (enwikt) or the
                   fa.wikiquote explanation (wq / wqkh) of that phrase.
Nothing is machine-translated. New rows carry no invented example: a Japanese row gets the Tatoeba sentence JMdict
links to that sense (Japanese only, no translation), otherwise no example. New rows have no literal meaning; Persian
rows get Finglish only when en.wiktionary gives a transliteration.
Also writes data/slang/sources/fa_fawikt_lines.json (the fa.wiktionary lines the Persian rows are found in, with
revision ids) and data/slang/sources/fa_wikiquote_kh.json (fa.wikiquote «ضرب‌المثل‌های خراسانی»).
"""
from __future__ import annotations

import argparse
import csv
import glob
import gzip
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from build_sections import fa_norm  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
SRC = os.path.join(ROOT, 'data', 'slang')

KIN_CODES = {'b': 'body', 'a': 'animal', 'f': 'feeling', 'p': 'people', 's': 'situation', 'e': 'euph', 'x': 'adult'}
SLANG_CODES = {'y': 'youth', 'sc': 'school', 'n': 'net', 'c': 'colloq', 'r': 'regional', 'i': 'insult', 'x': 'sexual'}
FAKIN_CODES = {'b': 'body', 'p': 'people', 's': 'situation', 'f': 'feeling', 'e': 'euph', 'r': 'rude', 'a': 'people'}


def read_tsv(p):
    with open(p, encoding='utf-8', newline='') as f:
        return list(csv.DictReader(f, delimiter='\t', quoting=csv.QUOTE_NONE, escapechar='\\'))


def write_tsv(p, rows, cols):
    with open(p, 'w', encoding='utf-8', newline='') as f:
        w = csv.DictWriter(f, fieldnames=cols, delimiter='\t', quoting=csv.QUOTE_NONE, escapechar='\\',
                           lineterminator='\n', extrasaction='ignore')
        w.writeheader()
        for r in rows:
            w.writerow({c: (r.get(c) or '') for c in cols})


def out_rows(work, prefix):
    rows = []
    for fn in sorted(glob.glob(os.path.join(work, 'out', f'{prefix}_*.tsv'))):
        for line in open(fn, encoding='utf-8'):
            line = line.rstrip('\n')
            if line.strip():
                rows.append(line.split('\t'))
    return rows


def jm_examples(cache, wanted):
    """(seq, sense) -> (tatoeba id, Japanese sentence) of the first JMdict-linked example."""
    out = {}
    parser = ET.XMLPullParser(events=('end',))
    ent = re.compile(rb'&([a-zA-Z0-9-]+);')
    started = False
    seqs = {s for s, _ in wanted}
    with gzip.open(os.path.join(cache, 'JMdict_e_examp.gz'), 'rb') as f:
        for line in f:
            if not started:
                if not line.startswith(b'<JMdict>'):
                    continue
                started = True
            parser.feed(ent.sub(rb'@\1@', line))
            for _, e in parser.read_events():
                if e.tag != 'entry':
                    continue
                seq = e.findtext('ent_seq')
                if seq in seqs:
                    for sn, se in enumerate(e.findall('sense'), 1):
                        if (seq, str(sn)) in wanted:
                            for ex in se.findall('example'):
                                sx = {x.get('{http://www.w3.org/XML/1998/namespace}lang'): x.text for x in ex.findall('ex_sent')}
                                if sx.get('jpn'):
                                    out[(seq, str(sn))] = (ex.findtext('ex_srce'), sx['jpn'])
                                    break
                e.clear()
    return out


def ja_register(tags, cat, override=''):
    t = set(tags.split(','))
    if override:
        return override
    if cat in ('adult', 'sexual'):
        return 'sexual,vulgar' if t & {'vulg', 'X'} else 'sexual'
    if cat == 'insult':
        return 'insult,rude'
    if t & {'vulg', 'X'}:
        return 'vulgar'
    if 'derog' in t:
        return 'rude'
    if 'joc' in t:
        return 'playful'
    if t & {'sl', 'net-sl', 'col', 'm-sl'}:
        return 'casual'
    return 'neutral'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--work', required=True)
    ap.add_argument('--cache', default=os.path.join(ROOT, 'data', '.cache'))
    a = ap.parse_args()
    W = a.work
    report = {}

    # ---------- Japanese ----------
    plan = [('kinaye', 'kinaye_ja.tsv', ['kinaye'], KIN_CODES),
            ('proverb', 'proverb_ja.tsv', ['kotowaza', 'yoji'], None),
            ('slang', 'ja_entries.tsv', ['slang'], SLANG_CODES)]
    new_ja = {}
    wanted = set()
    for sec, tsv, prefixes, codes in plan:
        rows = []
        for pre in prefixes:
            sel = read_tsv(os.path.join(W, f'sel_{pre}.tsv'))
            for p in out_rows(W, pre):
                idx, code, meaning = int(p[0]), p[1], p[2].strip()
                if code == '-' or meaning == '-':
                    continue
                s = sel[idx]
                if sec == 'proverb':
                    cat, reg = ('yoji' if pre == 'yoji' else 'kotowaza'), ('sexual' if code == 'ys' else '')
                else:
                    cat, reg = codes.get(code, code), ''
                rows.append(dict(seq=s['seq'], sense=s['sense'], head=s['head'], cat=cat, tags=s['tags'], meaning=meaning,
                                 reg=reg, gloss=s['gloss']))
                wanted.add((s['seq'], s['sense']))
        new_ja[sec] = rows
    exs = jm_examples(a.cache, wanted)
    for sec, tsv, prefixes, codes in plan:
        path = os.path.join(SRC, tsv)
        old = read_tsv(path)
        cols = list(old[0].keys())
        for c in ('meaning_src',):
            if c not in cols:
                cols.append(c)
        have = {(r['seq'], r['sense']) for r in old} | {r['head'] for r in old}
        # same headword in another Japanese section is allowed only once per pack
        added = 0
        for r in new_ja[sec]:
            if (r['seq'], r['sense']) in have or r['head'] in have:
                continue
            have.add((r['seq'], r['sense']))
            have.add(r['head'])
            ex = exs.get((r['seq'], r['sense']))
            row = dict(seq=r['seq'], sense=r['sense'], head=r['head'], cat=r['cat'],
                       register=ja_register(r['tags'], r['cat'], r['reg']),
                       ex_ja=ex[1] if ex else '', ex_fa='', ex_src=f'tatoeba:{ex[0]}' if ex else '',
                       meaning_src='jmdict-gloss')
            if sec == 'slang':
                row['fa'] = r['meaning']
            else:
                row.update(literal='', meaning=r['meaning'], equiv='')
            if row['cat'] in ('youth', 'school') and 'sexual' in row['register']:
                row['register'] = 'casual'
            old.append(row)
            added += 1
        for r in old:
            r.setdefault('meaning_src', '')
            if not r.get('meaning_src'):
                r['meaning_src'] = 'editor'
        write_tsv(path, old, cols)
        report[tsv] = dict(added=added, total=len(old))

    # ---------- Persian sources ----------
    pages = json.load(open(os.path.join(W, 'raw', 'fawikt_pages.json'), encoding='utf-8'))
    wk = json.load(open(os.path.join(SRC, 'sources', 'fa_wiktionary.json'), encoding='utf-8'))
    enw = {r.split('\t')[0]: r.rstrip('\n').split('\t') for r in open(os.path.join(W, 'cand_fa_enwikt.tsv'), encoding='utf-8')}
    fak = {r.split('\t')[0]: r.rstrip('\n').split('\t') for r in open(os.path.join(W, 'cand_fa_kinaye.tsv'), encoding='utf-8')}
    fasl = {r.split('\t')[0]: r.rstrip('\n').split('\t') for r in open(os.path.join(W, 'cand_fa_slang.tsv'), encoding='utf-8')}
    prov = {r.split('\t')[0]: r.rstrip('\n').split('\t') for r in open(os.path.join(W, 'cand_fa_prov.tsv'), encoding='utf-8')}
    kh_raw = open(os.path.join(W, 'raw', 'wq_ضرب‌المثل‌های_خراسانی.txt'), encoding='utf-8').read().splitlines()
    fa_lines = {}

    def page_has(title, word):
        """The page (with '~' standing for its title) contains the phrase; returns the matching line."""
        t = pages.get(title)
        if not t:
            return None
        n = fa_norm(word)
        if n == fa_norm(title):
            # the phrase is the page itself: keep the definition lines that say so
            ls = [l for l in t['text'].splitlines() if l.startswith('#')][:3]
            fa_lines.setdefault(title, dict(revid=t['revid'], lines=[]))
            fa_lines[title]['lines'] += [l for l in ls if l not in fa_lines[title]['lines']]
            return ls[0] if ls else title
        for l in t['text'].splitlines():
            for v in (l, l.replace('~', title), l.replace('~', title + ' ')):
                if n and n in fa_norm(v):
                    fa_lines.setdefault(title, dict(revid=t['revid'], lines=[]))
                    if l not in fa_lines[title]['lines']:
                        fa_lines[title]['lines'].append(l)
                    return l
        return None

    from build_slang import finglish_of

    def fin_of(word):
        trs = [t for t in (wk.get(word, {}).get('tr') or []) if re.fullmatch(r"[A-Za-zâāšxčžġqēōūī' \-ʻ]+", t)]
        if not trs:
            return ''
        t = trs[0].lower()
        for x, y in [('â', 'a'), ('ā', 'a'), ('š', 'sh'), ('x', 'kh'), ('č', 'ch'), ('ž', 'zh'), ('ġ', 'gh'), ('q', 'gh'),
                     ('ē', 'e'), ('ō', 'o'), ('ū', 'u'), ('ī', 'i'), ("'", ''), ('ʻ', '')]:
            t = t.replace(x, y)
        return t if re.fullmatch(r"[a-z' \-]+", t) else ''

    fa_new = {'slang': [], 'kinaye': [], 'proverb': []}
    dropped = []
    for p in out_rows(W, 'fakin'):
        idx, code, word, ja = p[0], p[1], p[2].strip(), p[3].strip()
        title = fak[idx][2]
        if not page_has(title, word):
            dropped.append(('kinaye', word, 'not in its fa.wiktionary page'))
            continue
        fa_new['kinaye'].append(dict(word=word, cat=FAKIN_CODES.get(code, code), ja=ja, src=f'fawikt:{title}',
                                     register='rude' if code == 'r' else 'neutral'))
    for p in out_rows(W, 'faen'):
        idx, sec, code, ja = p[0], p[1], p[2], p[3].strip()
        word = enw[idx][1]
        row = dict(word=word, ja=ja, src='enwikt', finglish=fin_of(word))
        if sec in ('k', 'r'):
            row.update(cat=FAKIN_CODES.get(code, code) if sec == 'k' else 'rude', register='rude' if sec == 'r' else 'neutral')
            fa_new['kinaye'].append(row)
        elif sec == 'v':
            row.update(cat=code, register='neutral')
            fa_new['proverb'].append(row)
        else:
            reg = {'sexual': 'sexual,vulgar', 'insult': 'insult,rude', 'street': 'casual', 'youth': 'casual',
                   'colloquial': 'casual'}[code]
            row.update(cat=code, register=reg)
            fa_new['slang'].append(row)
    for p in out_rows(W, 'fasl'):
        idx, word, cat, ja = p[0], p[1].strip(), p[2], p[3].strip()
        title = fasl[idx][1]
        if not page_has(title, word):
            dropped.append(('slang', word, 'not in its fa.wiktionary page'))
            continue
        reg = {'sexual': 'sexual,vulgar', 'insult': 'insult,rude', 'street': 'casual', 'youth': 'casual',
               'colloquial': 'casual'}[cat]
        fa_new['slang'].append(dict(word=word, cat=cat, ja=ja, src=f'fawikt:{title}', register=reg))
    kh_norm = [fa_norm(x) for x in kh_raw]
    for p in out_rows(W, 'faprov'):
        idx, cat, word, ja = p[0], p[1], p[2].strip(), p[3].strip()
        tag = prov[idx][1]
        if tag == 'kh':
            n = fa_norm(word)
            if not any(n in x for x in kh_norm):
                dropped.append(('proverb', word, 'not on the wikiquote page'))
                continue
            src = 'wqkh'
        else:
            src = 'wq'
        fa_new['proverb'].append(dict(word=word, cat=cat, ja=ja, src=src, register='neutral'))

    # wikiquote Khorasani snapshot + fa.wiktionary lines snapshot
    json.dump(dict(title='ضرب‌المثل‌های خراسانی', url='https://fa.wikiquote.org/wiki/ضرب‌المثل‌های_خراسانی',
                   license='CC BY-SA 4.0', lines=[l for l in kh_raw if l.startswith('*')]),
              open(os.path.join(SRC, 'sources', 'fa_wikiquote_kh.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
    json.dump(fa_lines, open(os.path.join(SRC, 'sources', 'fa_fawikt_lines.json'), 'w', encoding='utf-8'),
              ensure_ascii=False, indent=0, sort_keys=True)

    # merge into TSVs (one row per normalised headword per pack; a second sense joins the first)
    for sec, tsv in (('slang', 'fa_entries.tsv'), ('kinaye', 'kinaye_fa.tsv'), ('proverb', 'proverb_fa.tsv')):
        path = os.path.join(SRC, tsv)
        old = read_tsv(path)
        cols = list(old[0].keys())
        for c in ('src', 'meaning_src') if sec == 'slang' else ('meaning_src',):
            if c not in cols:
                cols.append(c)
        seen = {fa_norm(r['word']): r for r in old}
        added = 0
        for r in fa_new[sec]:
            k = fa_norm(r['word'])
            if k in seen:
                prev = seen[k]
                if prev.get('meaning_src') == 'source-def' and r['ja'] not in prev[('ja' if sec == 'slang' else 'meaning')]:
                    key = 'ja' if sec == 'slang' else 'meaning'
                    prev[key] = prev[key] + '；' + r['ja']
                continue
            row = dict(word=r['word'], finglish=r.get('finglish', ''), cat=r['cat'], register=r['register'],
                       ex_fa='', ex_ja='', src=r['src'], meaning_src='source-def')
            if sec == 'slang':
                row['ja'] = r['ja']
            else:
                row.update(literal='', meaning=r['ja'], equiv='')
            old.append(row)
            seen[k] = row
            added += 1
        for r in old:
            if not r.get('meaning_src'):
                r['meaning_src'] = 'editor'
            if sec == 'slang' and not r.get('src'):
                r['src'] = 'wikt'
        write_tsv(path, old, cols)
        report[tsv] = dict(added=added, total=len(old))
    report['dropped'] = dropped
    print(json.dumps(report, ensure_ascii=False, indent=1))


if __name__ == '__main__':
    main()
