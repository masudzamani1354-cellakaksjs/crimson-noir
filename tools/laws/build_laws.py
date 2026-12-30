#!/usr/bin/env python3
"""Builds the «قوانین» / 法律ガイド packs from data/laws and validates them.

  data/laws/sources.yaml     source registry (every URL, publisher, official flag, the date a person last read it)
  data/laws/categories.yaml  categories and their topics, in app order
  data/laws/src/*.yaml       entries: one per (country, topic); country jp|ir

Two packs, one per side (no screen mixes them):
  app/assets/content/laws_fa.json  Persian-speaker side: JAPAN's laws explained in Persian, each with the Iranian
                                   rule on the same topic as a short comparison.
  app/assets/content/laws_ja.json  Japanese-speaker side: IRAN's laws explained in plain Japanese with furigana on
                                   the harder kanji (verified readings only, tools/slang/ruby.py), each with the
                                   Japanese rule on the same topic as a comparison.

    python3 tools/laws/build_laws.py            validate + build (needs sudachipy + sudachidict_core + the
                                                JmdictFurigana/kanji cache in $CN_DATA_CACHE or work/data_cache)
    python3 tools/laws/build_laws.py --check    validate the YAML and check that the committed packs were built
                                                from it (src_sha256); pure Python + PyYAML, used in CI
    python3 tools/laws/build_laws.py --links    also fetch every source URL and fail on a broken one

Validation (both modes): unique ids, known country/topic/severity/status, every topic in a category, every entry
has ≥1 source and ≥1 official source, every source id exists and has an https URL, a publisher and a `checked`
date (YYYY-MM-DD, not in the future), history/pending have dates and sources, the texts a side needs exist
(jp: Persian title/summary/body + Japanese title/summary; ir: Japanese title/summary/body + Persian
title/summary), no empty strings, no unused sources.
"""
from __future__ import annotations

import argparse
import datetime as dt
import glob
import hashlib
import json
import os
import re
import sys
import urllib.request

import yaml

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
DATA = os.path.join(ROOT, 'data', 'laws')
OUT = os.path.join(ROOT, 'app', 'assets', 'content')
SEVERITIES = {'info', 'warning', 'fine', 'prison', 'death'}
STATUSES = {'in_force', 'pending_change', 'unclear'}
DATE = re.compile(r'^\d{4}-\d{2}-\d{2}$')
VERSION = 3  # bump on every content update (LearnPacks server updates compare `version`); v2 2026-12-30: 125 Japan + 89 Iran entries; v3 2026-12-31: 181 Japan + 130 Iran

NOTE = {
    'fa': 'این بخش برای آشنایی است، نه مشاوره‌ی حقوقی. قانون‌ها عوض می‌شوند؛ برای کار مهم، متن رسمی را در منبع ببین یا از وکیل بپرس.',
    'ja': 'これは法律の紹介で、法律相談ではありません。法律は変わります。大事なことは出典の公式の文を見るか、弁護士に聞いてください。',
}


class Invalid(Exception):
    pass


def src_files():
    return [os.path.join(DATA, 'sources.yaml'), os.path.join(DATA, 'categories.yaml')] + sorted(glob.glob(os.path.join(DATA, 'src', '*.yaml')))


def src_sha() -> str:
    h = hashlib.sha256()
    for f in src_files():
        h.update(os.path.relpath(f, ROOT).encode())
        h.update(open(f, 'rb').read())
    return h.hexdigest()


def load():
    sources = yaml.safe_load(open(os.path.join(DATA, 'sources.yaml'), encoding='utf-8'))
    cats = yaml.safe_load(open(os.path.join(DATA, 'categories.yaml'), encoding='utf-8'))
    entries = []
    for f in sorted(glob.glob(os.path.join(DATA, 'src', '*.yaml'))):
        d = yaml.safe_load(open(f, encoding='utf-8'))
        for e in d['entries']:
            e['_file'] = os.path.basename(f)
            entries.append(e)
    return sources, cats, entries


def _date(v, where, errs, future_ok=False):
    s = str(v) if v is not None else ''
    if not DATE.match(s):
        errs.append(f'{where}: date {v!r} is not YYYY-MM-DD')
        return None
    try:
        d = dt.date.fromisoformat(s)
    except ValueError:
        errs.append(f'{where}: date {v!r} does not exist')
        return None
    if not future_ok and d > dt.date.today() + dt.timedelta(days=1):
        errs.append(f'{where}: date {s} is in the future')
    return s


def _text(v, where, errs):
    if not isinstance(v, str) or not v.strip():
        errs.append(f'{where}: missing text')
        return False
    if v != v.strip():
        errs.append(f'{where}: leading/trailing space')
    return True


def validate(sources, cats, entries) -> list[str]:
    errs: list[str] = []
    # sources
    for sid, s in sources.items():
        w = f'source {sid}'
        if not isinstance(s, dict):
            errs.append(f'{w}: not a mapping')
            continue
        if s.get('kind') not in ('egov', 'qavanin', 'page'):
            errs.append(f'{w}: kind must be egov|qavanin|page')
        u = s.get('url', '')
        if not isinstance(u, str) or not u.startswith('https://') or ' ' in u:
            errs.append(f'{w}: url must be https:// without spaces')
        if s.get('kind') == 'egov' and not s.get('law_id'):
            errs.append(f'{w}: egov source needs law_id')
        if s.get('kind') == 'qavanin' and not s.get('ids'):
            errs.append(f'{w}: qavanin source needs ids')
        t = s.get('title') or {}
        _text(t.get('fa'), f'{w}.title.fa', errs)
        _text(t.get('ja'), f'{w}.title.ja', errs)
        _text(s.get('publisher'), f'{w}.publisher', errs)
        if not isinstance(s.get('official'), bool):
            errs.append(f'{w}: official must be true/false')
        _date(s.get('checked'), f'{w}.checked', errs)
    # categories
    topic_cat: dict[str, str] = {}
    cat_ids = set()
    for c in cats:
        if c['id'] in cat_ids:
            errs.append(f"category {c['id']}: duplicate")
        cat_ids.add(c['id'])
        _text(c.get('fa'), f"category {c['id']}.fa", errs)
        _text(c.get('ja'), f"category {c['id']}.ja", errs)
        for t in c.get('topics', []):
            if t in topic_cat:
                errs.append(f'topic {t}: in two categories ({topic_cat[t]}, {c["id"]})')
            topic_cat[t] = c['id']
    # entries
    seen = set()
    used = set()
    for e in entries:
        eid = e.get('id', '?')
        w = f"{e.get('_file')}:{eid}"
        if eid in seen:
            errs.append(f'{w}: duplicate id')
        seen.add(eid)
        c = e.get('country')
        if c not in ('jp', 'ir'):
            errs.append(f'{w}: country must be jp|ir')
            continue
        if eid != f"{c}.{e.get('topic')}":
            errs.append(f'{w}: id must be <country>.<topic>')
        if e.get('topic') not in topic_cat:
            errs.append(f'{w}: topic {e.get("topic")!r} is in no category (data/laws/categories.yaml)')
        if e.get('severity') not in SEVERITIES:
            errs.append(f'{w}: severity must be one of {sorted(SEVERITIES)}')
        if e.get('status', 'in_force') not in STATUSES:
            errs.append(f'{w}: status must be one of {sorted(STATUSES)}')
        if e.get('status') == 'pending_change' and not e.get('pending'):
            errs.append(f'{w}: pending_change needs a pending block')
        for k in ('effective', 'updated'):
            if k in e:
                _date(e[k], f'{w}.{k}', errs, future_ok=(k == 'effective'))
        ss = e.get('sources') or []
        if not ss:
            errs.append(f'{w}: no sources')
        for s in ss:
            if s not in sources:
                errs.append(f'{w}: unknown source {s}')
            used.add(s)
        if ss and not any(sources.get(s, {}).get('official') for s in ss):
            errs.append(f'{w}: needs at least one official source')
        _text(e.get('refs'), f'{w}.refs', errs)
        if e.get('country') == 'ir' and re.search('[\u0600-\u06FF]', str(e.get('refs') or '')):
            errs.append(f'{w}.refs: Iran entries are shown on the Japanese side, so refs must be written in Japanese')
        main, other = ('fa', 'ja') if c == 'jp' else ('ja', 'fa')
        m = e.get(main) or {}
        for k in ('title', 'summary', 'example'):
            _text(m.get(k), f'{w}.{main}.{k}', errs)
        body = m.get('body') or []
        if not body:
            errs.append(f'{w}.{main}.body: empty')
        for i, b in enumerate(body):
            _text(b, f'{w}.{main}.body[{i}]', errs)
        for i, t in enumerate(m.get('terms') or []):
            _text(t.get('t'), f'{w}.{main}.terms[{i}].t', errs)
            _text(t.get('e'), f'{w}.{main}.terms[{i}].e', errs)
        o = e.get(other) or {}
        _text(o.get('title'), f'{w}.{other}.title', errs)
        _text(o.get('summary'), f'{w}.{other}.summary', errs)
        cmp_ = e.get('compare')
        if cmp_ is not None and not isinstance(cmp_, str):
            errs.append(f'{w}: compare must be an entry id')
        for i, h in enumerate(e.get('history') or []):
            hw = f'{w}.history[{i}]'
            _date(h.get('effective'), f'{hw}.effective', errs)
            _date(h.get('until'), f'{hw}.until', errs)
            for s in h.get('sources') or []:
                if s not in sources:
                    errs.append(f'{hw}: unknown source {s}')
                used.add(s)
            if not h.get('sources'):
                errs.append(f'{hw}: no sources')
            _text((h.get(main) or {}).get('summary'), f'{hw}.{main}.summary', errs)
        p = e.get('pending')
        if p:
            _text(p.get(main), f'{w}.pending.{main}', errs)
            for s in p.get('sources') or []:
                if s not in sources:
                    errs.append(f'{w}.pending: unknown source {s}')
                used.add(s)
            if not p.get('sources'):
                errs.append(f'{w}.pending: no sources')
    ids = {e.get('id') for e in entries}
    for e in entries:
        if e.get('compare') and e['compare'] not in ids:
            errs.append(f"{e['id']}: compare target {e['compare']} does not exist")
    for s in sources:
        if s not in used:
            errs.append(f'source {s}: not used by any entry')
    return errs


# ───────────────────────────── build ─────────────────────────────

def _cache_dir():
    for d in (os.environ.get('CN_DATA_CACHE'), os.path.join(ROOT, 'data', '.cache'), os.path.join(ROOT, '..', 'data_cache')):
        if d and os.path.exists(os.path.join(d, 'kanji.json')):
            return d
    raise SystemExit('kanji.json / JmdictFurigana cache not found (set CN_DATA_CACHE)')


def _rubifier():
    sys.path.insert(0, os.path.join(ROOT, 'tools', 'slang'))
    from ruby import Rubifier  # noqa: E402
    import tarfile
    cache = _cache_dir()
    jf = os.path.join(cache, 'JmdictFurigana.json')
    if not os.path.exists(jf):
        with tarfile.open(jf + '.tar.gz') as t:
            m = [x for x in t.getmembers() if x.name.endswith('.json')][0]
            data = json.load(t.extractfile(m))
    else:
        data = json.load(open(jf, encoding='utf-8-sig'))
    return Rubifier(cache, data)


def _src(sources, sid, lang):
    s = sources[sid]
    return {
        'id': sid,
        'title': s['title'][lang],
        'url': s['url'],
        'publisher': s['publisher'],
        'official': bool(s['official']),
        'checked': str(s['checked']),
    }


def build_side(side, sources, cats, entries, ruby):
    """side 'fa' shows jp entries; side 'ja' shows ir entries."""
    country, other_country = ('jp', 'ir') if side == 'fa' else ('ir', 'jp')
    by_id = {e['id']: e for e in entries}
    rb = (lambda s: ruby(s) if s else s) if side == 'ja' else (lambda s: s)
    topic_cat = {t: c['id'] for c in cats for t in c['topics']}
    out = []
    for c in cats:
        for t in c['topics']:
            e = by_id.get(f'{country}.{t}')
            if not e:
                continue
            m = e[side]
            ss = e['sources']
            checked = min(str(sources[s]['checked']) for s in ss)
            item = {
                'id': e['id'],
                'topic': t,
                'cat': topic_cat[t],
                'severity': e['severity'],
                'status': e.get('status', 'in_force'),
                'title': rb(m['title']),
                'summary': rb(m['summary']),
                'body': [rb(b) for b in m['body']],
                'example': rb(m['example']),
                'terms': [{'t': rb(x['t']), 'e': rb(x['e'])} for x in (m.get('terms') or [])],
                'refs': e['refs'],
                'checked': checked,
                'updated': str(e.get('updated') or checked),
                'changed': bool(e.get('updated')),  # the rule itself changed recently → «جدید / 新» badge in the app
                'sources': [_src(sources, s, side) for s in ss],
            }
            if e.get('effective'):
                item['effective'] = str(e['effective'])
            if e.get('history'):
                item['history'] = [{
                    'effective': str(h['effective']),
                    'until': str(h['until']),
                    'summary': rb(h[side]['summary']),
                    'body': [rb(b) for b in h[side].get('body') or []],
                    'sources': [_src(sources, s, side) for s in h['sources']],
                } for h in e['history']]
            if e.get('pending'):
                p = e['pending']
                item['pending'] = {'text': rb(p[side]), 'sources': [_src(sources, s, side) for s in p['sources']]}
            # comparison: the other country's rule on the same topic, or an explicit `compare` target
            o = by_id.get(f'{other_country}.{t}')
            if e.get('compare') and by_id[e['compare']]['country'] == other_country:
                o = by_id[e['compare']]
            if o:
                item['compare'] = {
                    'id': o['id'],
                    'country': other_country,
                    'title': rb(o[side]['title']),
                    'summary': rb(o[side]['summary']),
                    'severity': o['severity'],
                    'sources': [_src(sources, s, side) for s in o['sources']],
                }
            out.append(item)
    updated = max(x['updated'] for x in out)
    return {
        'version': VERSION,
        'side': side,
        'country': country,
        'updated': updated,
        'src_sha256': src_sha(),
        'note': rb(NOTE[side]),
        'cats': [{'id': c['id'], 'icon': c['icon'], 'title': rb(c[side])} for c in cats if any(x['cat'] == c['id'] for x in out)],
        'entries': out,
    }


def check_links(sources) -> list[str]:
    bad = []
    ua = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124 Safari/537.36'
    for sid, s in sources.items():
        try:
            req = urllib.request.Request(s['url'], headers={'User-Agent': ua, 'Accept-Language': 'fa,ja,en;q=0.5'})
            with urllib.request.urlopen(req, timeout=40) as r:
                if r.status >= 400:
                    bad.append(f'{sid}: HTTP {r.status} {s["url"]}')
        except urllib.error.HTTPError as ex:
            bad.append(f'{sid}: HTTP {ex.code} {s["url"]}')
        except Exception as ex:  # network errors are reported, not hidden
            bad.append(f'{sid}: {type(ex).__name__} {ex} {s["url"]}')
    return bad


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--check', action='store_true', help='validate + check committed packs are current (no build)')
    ap.add_argument('--links', action='store_true', help='also fetch every source URL')
    a = ap.parse_args()
    sources, cats, entries = load()
    errs = validate(sources, cats, entries)
    if a.links:
        errs += check_links(sources)
    if errs:
        print('\n'.join(errs), file=sys.stderr)
        raise SystemExit(f'{len(errs)} problem(s)')
    n = {c: sum(1 for e in entries if e['country'] == c) for c in ('jp', 'ir')}
    if a.check:
        sha = src_sha()
        for side in ('fa', 'ja'):
            p = os.path.join(OUT, f'laws_{side}.json')
            d = json.load(open(p, encoding='utf-8'))
            if d.get('src_sha256') != sha:
                raise SystemExit(f'{p} is out of date: run python3 tools/laws/build_laws.py')
        print(f'ok: {n["jp"]} Japan entries (Persian side), {n["ir"]} Iran entries (Japanese side), {len(sources)} sources; packs current')
        return
    r = _rubifier()
    for side in ('fa', 'ja'):
        pack = build_side(side, sources, cats, entries, r.annotate)
        p = os.path.join(OUT, f'laws_{side}.json')
        with open(p, 'w', encoding='utf-8') as f:
            json.dump(pack, f, ensure_ascii=False, separators=(',', ':'))
            f.write('\n')
        print(f'{p}: {len(pack["entries"])} entries, {os.path.getsize(p):,} bytes')
    print(f'furigana: {r.verified} verified, {len(r.skipped)} hard words left without (no verified reading): {sorted(set(r.skipped))[:40]}')


if __name__ == '__main__':
    main()
