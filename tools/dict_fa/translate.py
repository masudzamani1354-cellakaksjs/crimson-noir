#!/usr/bin/env python3
"""Translate pending JMdict entries into Persian through the Worker's POST /v1/dictionary/batch.

    CN_ACCESS_TOKEN=… python3 tools/dict_fa/translate.py --entries entries.jsonl.gz --have dict_fa.jsonl.gz \
        --out shard-0.jsonl --shard 0 --shards 3 --batch 80 --max-calls 110 --deadline-min 100

The Worker holds the Gemini key and runs the text model cascade (gemini-3.1-flash-lite → gemini-3.5-flash-lite →
gemma-4-26b-a4b-it → gemma-4-31b-it); this script never sees a key. Auth: inside GitHub Actions (dict-fa.yml,
permissions id-token: write) a short-lived GitHub OIDC token with audience crimson-noir-dict-fa, which the Worker
accepts on this route only (backend/src/gh_oidc.ts); elsewhere the app token in CN_ACCESS_TOKEN. Never printed.

Resumable: entries already in --have with the same English hash are skipped; every accepted entry is appended
to --out (flushed per batch), so a run that stops (quota, deadline, crash) keeps what it got. Stops when the
server says every model's daily quota is used (HTTP 429 quota_exhausted), at --max-calls, at the deadline, or
after 5 failures in a row. Entries rejected by validation are retried at most twice in smaller batches.
Writes <out>.stats.json.
"""
import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from common import read_jsonl, validate  # noqa: E402

DEFAULT_SERVER = 'https://crimson-noir-api.crimson-noir.workers.dev'


OIDC_AUDIENCE = 'crimson-noir-dict-fa'


class Auth:
    """Request headers for the Worker: the app token, or a GitHub Actions OIDC token refreshed every 4 minutes."""

    def __init__(self):
        self.app_token = os.environ.get('CN_ACCESS_TOKEN', '')
        self.oidc_url = os.environ.get('ACTIONS_ID_TOKEN_REQUEST_URL', '')
        self.oidc_req = os.environ.get('ACTIONS_ID_TOKEN_REQUEST_TOKEN', '')
        self._jwt, self._at = '', 0.0

    @property
    def available(self) -> bool:
        return bool(self.app_token or (self.oidc_url and self.oidc_req))

    def headers(self) -> dict:
        if self.app_token:
            return {'x-cn-token': self.app_token}
        if not self._jwt or time.time() - self._at > 240:
            sep = '&' if '?' in self.oidc_url else '?'
            req = urllib.request.Request(f'{self.oidc_url}{sep}audience={OIDC_AUDIENCE}',
                                         headers={'authorization': f'bearer {self.oidc_req}'})
            with urllib.request.urlopen(req, timeout=30) as r:
                self._jwt = json.loads(r.read().decode('utf-8'))['value']
            self._at = time.time()
        return {'authorization': f'Bearer {self._jwt}'}


def post(server: str, auth: 'Auth', entries: list[dict], timeout: int = 200):
    body = json.dumps({'entries': [{'id': e['id'], 'w': e['w'], 'r': e['r'], 'senses': e['s']} for e in entries]},
                      ensure_ascii=False).encode('utf-8')
    try:
        auth_headers = auth.headers()
    except Exception as e:
        return 0, {'error': {'kind': 'network', 'message_raw': f'oidc {type(e).__name__}'}}
    req = urllib.request.Request(f'{server}/v1/dictionary/batch', data=body, method='POST', headers={
        'content-type': 'application/json', 'user-agent': 'crimson-noir-dict-fa/1', **auth_headers})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, json.loads(r.read().decode('utf-8'))
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode('utf-8'))
        except Exception:
            return e.code, {}
    except Exception as e:  # timeout, connection reset
        return 0, {'error': {'kind': 'network', 'message_raw': type(e).__name__}}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--entries', required=True)
    ap.add_argument('--have', default='')
    ap.add_argument('--out', required=True)
    ap.add_argument('--shard', type=int, default=0)
    ap.add_argument('--shards', type=int, default=1)
    ap.add_argument('--batch', type=int, default=80)
    ap.add_argument('--max-calls', type=int, default=100)
    ap.add_argument('--deadline-min', type=float, default=100)
    ap.add_argument('--server', default=os.environ.get('CN_SERVER', DEFAULT_SERVER))
    args = ap.parse_args()
    token = Auth()
    if not token.available:
        sys.exit('no credentials: run inside dict-fa.yml (id-token: write) or set CN_ACCESS_TOKEN')

    entries = read_jsonl(args.entries)
    have = {}
    if args.have and os.path.exists(args.have):
        have = {r['id']: r['h'] for r in read_jsonl(args.have)}
    pending_all = [e for e in entries if have.get(e['id']) != e['h']]
    pending = [e for i, e in enumerate(pending_all) if i % args.shards == args.shard]  # keeps the priority order
    print(f'shard {args.shard}/{args.shards}: {len(pending)} pending of {len(pending_all)} '
          f'({len(entries) - len(pending_all)} of {len(entries)} already done)', flush=True)

    t_end = time.time() + args.deadline_min * 60
    calls = fails_in_row = 0
    ok = 0
    models: dict[str, int] = {}
    rejected_why: dict[str, int] = {}
    tries: dict[int, int] = {}
    queue = list(pending)
    retry: list[dict] = []
    stop = 'done'
    with open(args.out, 'a', encoding='utf-8') as out:
        while queue or retry:
            if calls >= args.max_calls:
                stop = 'max_calls'
                break
            if time.time() > t_end:
                stop = 'deadline'
                break
            if queue:
                batch, queue = queue[:args.batch], queue[args.batch:]
            else:
                n = max(5, args.batch // 8)
                batch, retry = retry[:n], retry[n:]
            calls += 1
            t0 = time.time()
            status, body = post(args.server, token, batch)
            dt = time.time() - t0
            if status != 200:
                err = (body or {}).get('error') or {}
                kind, detail = err.get('kind'), err.get('detail')
                print(f'call {calls}: HTTP {status} {kind} {detail} ({dt:.0f}s)', flush=True)
                if status == 429 and kind == 'quota_exhausted':
                    stop = 'quota'
                    queue = batch + queue
                    break
                if status in (401, 403):
                    stop = 'unauthorized'
                    break
                fails_in_row += 1
                queue = batch + queue
                if fails_in_row >= 5:
                    stop = 'failures'
                    break
                time.sleep(min(120, 10 * 2 ** fails_in_row))
                continue
            fails_in_row = 0
            model = (body.get('provider') or {}).get('model', '?')
            by_id = {e['id']: e for e in batch}
            got = set()
            for it in body.get('items') or []:
                e = by_id.get(it.get('id'))
                if not e or e['id'] in got:
                    continue
                why = validate(e, it.get('fa'))
                if why:  # the server validates too; this is the client-side copy of the same rules
                    rejected_why[why.split(':')[0]] = rejected_why.get(why.split(':')[0], 0) + 1
                    continue
                got.add(e['id'])
                out.write(json.dumps({'id': e['id'], 'h': e['h'], 'fa': it['fa'], 'm': model},
                                     ensure_ascii=False, separators=(',', ':')) + '\n')
            out.flush()
            ok += len(got)
            models[model] = models.get(model, 0) + len(got)
            for r in body.get('rejected') or []:
                w = str(r.get('why', '?')).split(':')[0].split(' ')[0]
                rejected_why[w] = rejected_why.get(w, 0) + 1
            for e in batch:
                if e['id'] not in got:
                    tries[e['id']] = tries.get(e['id'], 0) + 1
                    if tries[e['id']] <= 2:
                        retry.append(e)
            print(f'call {calls}: {len(got)}/{len(batch)} ok via {model} ({dt:.0f}s); total {ok}', flush=True)

    left = len(queue) + len(retry)
    gave_up = sum(1 for e in pending if tries.get(e['id'], 0) > 2)
    stats = {'shard': args.shard, 'pending_at_start': len(pending), 'translated': ok, 'calls': calls,
             'stop': stop, 'left_in_shard': left, 'gave_up_after_3_tries': gave_up, 'models': models,
             'rejected': rejected_why}
    with open(args.out + '.stats.json', 'w') as f:
        json.dump(stats, f, indent=1)
    print(json.dumps(stats), flush=True)


if __name__ == '__main__':
    main()
