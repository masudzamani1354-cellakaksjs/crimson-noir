#!/usr/bin/env python3
"""Weekly source check for the «قوانین» / 法律ガイド section (run by .github/workflows/laws-sources.yml).

For every source in data/laws/sources.yaml:
  kind egov     the e-Gov API v2 (laws.e-gov.go.jp/api/2/laws?law_id=…) gives the law's current revision id; a
                revision different from the one recorded in sources.yaml (`revision`) or from the last run means
                the statute was amended.
  kind qavanin  the consolidated text on qavanin.ir (behind ArvanCloud's JS check, solved with node) is fetched and
                the cited articles (`articles`) are hashed; a different hash means the articles' text changed.
  kind page     official pages: the visible text is hashed (narrowed by `marker`, a regex, when given);
                non-official pages and `static: true` pages are only checked for being reachable.
Every URL is also checked for being reachable (HTTP < 400).

State (the hashes and revisions seen last time) is kept in a JSON file, by default on the branch
ci/laws-source-state so the check needs no secrets. The first run only records a baseline.

    python3 tools/laws/check_sources.py --state state.json --report report.md [--only id,id]

Exit code 0 always; writes `changed=<n>` and `broken=<n>` to $GITHUB_OUTPUT when set. A changed source does not
mean the app text is wrong: a person reads the changed page, updates the entry and its `checked` date, and closes
the issue.
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import html
import http.cookiejar
import json
import os
import re
import subprocess
import sys
import urllib.parse
import urllib.request

import yaml

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124 Safari/537.36'


def opener():
    cj = http.cookiejar.CookieJar()
    op = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj))
    op.addheaders = [('User-Agent', UA), ('Accept-Language', 'fa,ja,en;q=0.6')]
    return op, cj


def fetch(url: str, timeout=45) -> tuple[int, str]:
    """GET with ArvanCloud's JS cookie check solved via node (qavanin.ir, rc.majlis.ir)."""
    op, cj = opener()
    for _ in range(3):
        try:
            r = op.open(url, timeout=timeout)
            status, body = r.status, r.read().decode('utf-8', 'replace')
        except urllib.error.HTTPError as e:  # ArvanCloud serves its JS check with HTTP 503
            status, body = e.code, e.read().decode('utf-8', 'replace')
        if '__arcsjs' not in body:
            return status, body
        js = re.findall(r'<script[^>]*>(.*?)</script>', body, re.S)[-1].split('document.addEventListener')[0]
        out = subprocess.run(
            ['node', '-e', 'const vm=require("vm");const c={};vm.createContext(c);vm.runInContext(require("fs").readFileSync(0,"utf8")+";this.__r=[hash_v1,hash]",c);console.log(JSON.stringify(c.__r))'],
            input=js, capture_output=True, text=True, timeout=30).stdout
        h1, h = json.loads(out)
        dom = re.search(r"Domain=' \+ encodeURIComponent\('([^']+)'\)", body).group(1)
        for k, v in (('__arcsjs', h1), ('__arcsjsc', h)):
            cj.set_cookie(http.cookiejar.Cookie(0, k, urllib.parse.quote(v), None, False, dom, True, True, '/', True, False, None, False, None, None, {}))
    raise RuntimeError('ArvanCloud check not passed')


def visible_text(body: str) -> str:
    body = re.sub(r'(?is)<(script|style|noscript|svg|header|footer|nav)[^>]*>.*?</\1>', ' ', body)
    t = html.unescape(re.sub(r'<[^>]+>', ' ', body))
    return re.sub(r'\s+', ' ', t).strip()


def sha(s: str) -> str:
    return hashlib.sha256(s.encode('utf-8')).hexdigest()[:16]


def check_egov(src: dict) -> dict:
    url = 'https://laws.e-gov.go.jp/api/2/laws?law_id=' + src['law_id']
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept': 'application/json'})
    with urllib.request.urlopen(req, timeout=60) as r:
        d = json.load(r)
    laws = d.get('laws') or []
    if not laws:
        return {'status': 'broken', 'detail': 'law_id not found in e-Gov'}
    ri = laws[0]['revision_info']
    return {'status': 'ok', 'value': ri['law_revision_id'], 'detail': f"{ri.get('law_title', '')} enforced {ri.get('amendment_enforcement_date')}"}


def check_qavanin(src: dict) -> dict:
    code, body = fetch(src['url'])
    if code >= 400 or not body:
        return {'status': 'broken' if code in (404, 410) else 'unreachable', 'detail': f'HTTP {code}'}
    t = visible_text(body)
    parts = []
    for a in src.get('articles') or []:
        m = re.search(r'ماده\s*' + re.escape(str(a)) + r'(?![0-9])', t)
        # first 500 characters of the article: its rule, not the court rulings appended after it
        parts.append(t[m.start():m.start() + 500] if m else f'<missing {a}>')
    if not parts:
        parts = [t[:4000]]
    return {'status': 'ok', 'value': sha('\n'.join(parts)), 'detail': f"{len(src.get('articles') or [])} articles"}


def check_page(src: dict, content: bool) -> dict:
    code, body = fetch(src['url'])
    if code >= 400:
        return {'status': 'broken' if code in (404, 410) else 'unreachable', 'detail': f'HTTP {code}'}
    if not content:
        return {'status': 'ok', 'value': None, 'detail': 'reachable'}
    t = visible_text(body)
    if src.get('marker'):
        m = re.search(src['marker'], t, re.S)
        t = m.group(0) if m else t
    # numbers that change on every load (view counters, clocks) are dropped
    t = re.sub(r'[0-9۰-۹]+', '#', t)
    return {'status': 'ok', 'value': sha(t), 'detail': 'content'}


def run(sources: dict, state: dict, only: set[str] | None) -> list[dict]:
    rows = []
    for sid, src in sources.items():
        if only and sid not in only:
            continue
        kind = src.get('kind')
        try:
            if kind == 'egov':
                res = check_egov(src)
            elif kind == 'qavanin':
                res = check_qavanin(src)
            else:
                res = check_page(src, content=bool(src.get('official')) and not src.get('static'))
        except Exception as e:  # network trouble is reported, never hidden
            res = {'status': 'unreachable', 'detail': f'{type(e).__name__}: {e}'[:200]}
        prev = state.get(sid, {})
        baseline = prev.get('value') or (src.get('revision') if kind == 'egov' else None)
        changed = res.get('status') == 'ok' and res.get('value') is not None and baseline is not None and res['value'] != baseline
        row = {'id': sid, 'kind': kind, 'url': src['url'], 'checked': str(src.get('checked')), **res, 'previous': baseline, 'changed': changed}
        rows.append(row)
        if res.get('status') == 'ok' and res.get('value') is not None:
            state[sid] = {'value': res['value'], 'seen': dt.date.today().isoformat()}
        print(f"{sid:28} {res.get('status'):11} {'CHANGED' if changed else ''} {res.get('detail', '')}", file=sys.stderr)
    return rows


def report(rows: list[dict]) -> str:
    ch = [r for r in rows if r['changed']]
    br = [r for r in rows if r['status'] == 'broken']
    un = [r for r in rows if r['status'] == 'unreachable']
    out = [f"Weekly check of the laws section's sources ({dt.date.today().isoformat()}): {len(rows)} sources, "
           f"{len(ch)} changed, {len(br)} broken, {len(un)} unreachable.", '']
    if ch:
        out += ['### Changed (read the page, update the entry and its `checked` date in data/laws)', '']
        out += [f"- [ ] `{r['id']}` ({r['kind']}) {r['url']} — {r['previous']} → {r['value']} · {r.get('detail', '')} · last read by a person {r['checked']}" for r in ch]
        out.append('')
    if br:
        out += ['### Broken links (find the new address and update data/laws/sources.yaml)', '']
        out += [f"- [ ] `{r['id']}` {r['url']} — {r.get('detail', '')}" for r in br]
        out.append('')
    if un:
        out += ['### Unreachable this time (often geo-blocking from the runner; retried next week)', '']
        out += [f"- `{r['id']}` {r['url']} — {r.get('detail', '')}" for r in un]
        out.append('')
    out.append('After editing: `python3 tools/laws/build_laws.py` and commit the rebuilt packs.')
    return '\n'.join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--state', default='state.json')
    ap.add_argument('--report', default='report.md')
    ap.add_argument('--only', default='')
    a = ap.parse_args()
    sources = yaml.safe_load(open(os.path.join(ROOT, 'data', 'laws', 'sources.yaml'), encoding='utf-8'))
    state = json.load(open(a.state, encoding='utf-8')) if os.path.exists(a.state) else {}
    rows = run(sources, state, set(a.only.split(',')) - {''} or None)
    json.dump(state, open(a.state, 'w', encoding='utf-8'), ensure_ascii=False, indent=1, sort_keys=True)
    open(a.report, 'w', encoding='utf-8').write(report(rows))
    n_ch = sum(r['changed'] for r in rows)
    n_br = sum(r['status'] == 'broken' for r in rows)
    if os.environ.get('GITHUB_OUTPUT'):
        with open(os.environ['GITHUB_OUTPUT'], 'a') as f:
            f.write(f'changed={n_ch}\nbroken={n_br}\n')
    print(f'{len(rows)} sources, {n_ch} changed, {n_br} broken', file=sys.stderr)


if __name__ == '__main__':
    main()
