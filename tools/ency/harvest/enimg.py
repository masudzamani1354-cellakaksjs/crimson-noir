import json, sys
from harvest import api, imageinfo
for side in ('japan','iran'):
    ll = json.load(open(f'{side}_ll.json')); raw = json.load(open(f'{side}_raw.json'))
    need = [t for t, p in raw['pages'].items() if not p.get('pageimage') or p['pageimage'] not in raw['ii']]
    en = {t: ll['c'][t][0] for t in need}
    out = {}
    titles = list(set(en.values()))
    for i in range(0, len(titles), 50):
        d = api('en.wikipedia.org', {'action': 'query', 'titles': '|'.join(titles[i:i+50]), 'prop': 'pageimages', 'piprop': 'name', 'redirects': 1})
        for p in d['query']['pages']:
            if p.get('pageimage'): out[p['title']] = p['pageimage']
    enimg = {t: out[e] for t, e in en.items() if e in out}
    ii = imageinfo(sorted(set(enimg.values())))
    raw['enimg'] = enimg; raw['ii'].update(ii)
    json.dump(raw, open(f'{side}_raw.json', 'w'), ensure_ascii=False)
    print(side, 'need', len(need), 'en found', len(enimg), 'ii', len(ii))
