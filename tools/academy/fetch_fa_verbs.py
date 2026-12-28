#!/usr/bin/env python3
"""Simple (one-word) Persian verbs from en.wiktionary Category:Persian_verbs: infinitive, present stem and its
transliteration ({{fa-verb|prstem=..|tr2=..}}), first English sense, and the rendered conjugation tables
({{fa-conj...}}: literary Iranian + colloquial Tehrani) as the reference for test/fa_conjugator_test.dart.
Output: tools/academy/out/fa_verbs_raw.json (CC BY-SA 4.0, Wiktionary contributors; page URL per verb)."""
import json, re, html, sys, time, urllib.parse, urllib.request, pathlib
API = 'https://en.wiktionary.org/w/api.php'
UA = {'User-Agent': 'CrimsonNoirAcademy/1.0 (+https://github.com/masudzamani1354-cellakaksjs/crimson-noir)'}
OUT = pathlib.Path(__file__).parent / 'out'; OUT.mkdir(exist_ok=True)

def get(params):
    params = dict(params, format='json', formatversion=2)
    for a in range(8):
        time.sleep(1.5)
        try:
            req = urllib.request.Request(API + '?' + urllib.parse.urlencode(params), headers=UA)
            d = json.load(urllib.request.urlopen(req, timeout=60))
            if 'error' in d: raise RuntimeError(d['error'])
            return d
        except Exception as e:
            print('retry', a, str(e)[:80], file=sys.stderr)
            time.sleep(10 + a * 15)
    raise SystemExit('API failed')

titles, cont = [], {}
while True:
    d = get(dict(action='query', list='categorymembers', cmtitle='Category:Persian_verbs', cmlimit=500, cmnamespace=0, **cont))
    titles += [m['title'] for m in d['query']['categorymembers']]
    if 'continue' not in d: break
    cont = {'cmcontinue': d['continue']['cmcontinue']}
simple = [t for t in titles if ' ' not in t and '\u200c' not in t and t.endswith('ن')]
print(len(titles), 'verbs,', len(simple), 'one-word', file=sys.stderr)

verbs = []
for i in range(0, len(simple), 50):
    d = get(dict(action='query', prop='revisions', rvprop='content', rvslots='main', titles='|'.join(simple[i:i + 50])))
    for p in d['query']['pages']:
        if 'revisions' not in p: continue
        t = p['revisions'][0]['slots']['main']['content']
        a = t.find('==Persian==')
        if a < 0: continue
        mb = re.search(r'\n==[^=]', t[a + 12:])
        sec = t[a:a + 12 + mb.start()] if mb else t[a:]
        m = re.search(r'\{\{fa-verb\|([^}]*)\}\}', sec)
        if not m: continue
        args = dict(x.split('=', 1) for x in m.group(1).split('|') if '=' in x)
        conj = re.findall(r'\{\{(?:fa-conj[^}]*|prs-conj[^}]*)\}\}', sec)
        sense = re.search(r'^# (.+)$', sec, re.M)
        verbs.append({'inf': p['title'], 'prstem': args.get('prstem'), 'prtr': args.get('tr2'), 'cls': args.get('cls'),
                      'tr': args.get('tr'), 'sense': sense.group(1) if sense else None, 'conj': conj,
                      'url': 'https://en.wiktionary.org/wiki/' + urllib.parse.quote(p['title'])})
print(len(verbs), 'with fa-verb;', sum(1 for v in verbs if v['conj']), 'with conjugation', file=sys.stderr)

def render(text):
    d = get(dict(action='parse', text=text, prop='text', contentmodel='wikitext', disablelimitreport=1))
    return d['parse']['text']

for k, v in enumerate(verbs):
    if not v['conj']: continue
    h = render(' '.join(v['conj']))
    v['tables'] = h
    if k % 20 == 0: print(k, file=sys.stderr)
json.dump(verbs, open(OUT / 'fa_verbs_raw.json', 'w', encoding='utf-8'), ensure_ascii=False)
