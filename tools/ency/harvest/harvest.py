import json, sys, time, urllib.parse, urllib.request, pathlib, concurrent.futures as cf, re
UA = 'CrimsonNoirEncyclopedia/1.0 (https://github.com/masudzamani1354-cellakaksjs/crimson-noir; masud.zamani1354@gmail.com)'
CACHE = pathlib.Path('cache'); CACHE.mkdir(exist_ok=True)
def api(host, params, tries=5):
    params = {**params, 'format': 'json', 'formatversion': '2'}
    url = f'https://{host}/w/api.php?' + urllib.parse.urlencode(params)
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={'User-Agent': UA})
            with urllib.request.urlopen(req, timeout=40) as r:
                return json.load(r)
        except Exception as e:
            time.sleep(2 + 3 * i)
    raise RuntimeError('failed ' + url)

def langlinks(titles, lang):
    out = {}
    for i in range(0, len(titles), 50):
        chunk = titles[i:i+50]
        d = api('en.wikipedia.org', {'action': 'query', 'titles': '|'.join(chunk), 'redirects': 1, 'prop': 'langlinks', 'lllang': lang, 'lllimit': 'max'})
        q = d['query']
        norm = {x['from']: x['to'] for x in q.get('normalized', [])}
        red = {x['from']: x['to'] for x in q.get('redirects', [])}
        pages = {p['title']: p for p in q['pages']}
        for t in chunk:
            t2 = norm.get(t, t); t2 = red.get(t2, t2)
            p = pages.get(t2)
            if p and p.get('langlinks'):
                out[t] = (t2, p['langlinks'][0]['title'])
            elif p:
                out[t] = (t2, None)
    return out

def full(host, title):
    f = CACHE / (host.split('.')[0] + '_' + re.sub(r'[/\\]', '_', title) + '.json')
    if f.exists():
        return json.loads(f.read_text())
    d = api(host, {'action': 'query', 'titles': title, 'redirects': 1, 'prop': 'extracts|revisions|pageimages|info',
                   'explaintext': 1, 'exsectionformat': 'wiki', 'rvprop': 'ids|timestamp', 'piprop': 'name|original', 'inprop': 'url'})
    p = d['query']['pages'][0]
    f.write_text(json.dumps(p, ensure_ascii=False))
    return p

def lead1(host, titles):
    out = {}
    for i in range(0, len(titles), 20):
        chunk = titles[i:i+20]
        d = api(host, {'action': 'query', 'titles': '|'.join(chunk), 'prop': 'extracts', 'exintro': 1, 'explaintext': 1, 'exchars': 300, 'exlimit': 20, 'redirects': 1})
        q = d['query']
        norm = {x['from']: x['to'] for x in q.get('normalized', [])}
        red = {x['from']: x['to'] for x in q.get('redirects', [])}
        pages = {p['title']: p for p in q['pages']}
        for t in chunk:
            t2 = norm.get(t, t); t2 = red.get(t2, t2)
            if t2 in pages:
                out[t] = pages[t2].get('extract', '')
    return out

def imageinfo(files):
    out = {}
    for i in range(0, len(files), 40):
        chunk = files[i:i+40]
        d = api('commons.wikimedia.org', {'action': 'query', 'titles': '|'.join('File:' + f for f in chunk), 'prop': 'imageinfo',
                                         'iiprop': 'url|extmetadata|size|mime', 'iiurlwidth': 480})
        q = d['query']
        norm = {x['to']: x['from'] for x in q.get('normalized', [])}
        for p in q['pages']:
            if p.get('missing') or not p.get('imageinfo'):
                continue
            name = p['title'][5:]
            out[name] = p['imageinfo'][0]
            src = norm.get(p['title'])
            if src: out[src[5:]] = p['imageinfo'][0]
    return out

if __name__ == '__main__':
    side = sys.argv[1]   # japan | iran
    ns = {}; exec(open(f'topics_{side}.py').read(), ns); T = ns['T']
    content_lang, term_lang = ('fa', 'ja') if side == 'japan' else ('ja', 'fa')
    allt = sorted({t for v in T.values() for t in v})
    ll_c = langlinks(allt, content_lang); ll_t = langlinks(allt, term_lang)
    json.dump({'c': ll_c, 't': ll_t}, open(f'{side}_ll.json', 'w'), ensure_ascii=False)
    have = [t for t in allt if ll_c.get(t, (0, None))[1]]
    print(side, 'topics', len(allt), 'with', content_lang, len(have), file=sys.stderr)
    host = f'{content_lang}.wikipedia.org'
    with cf.ThreadPoolExecutor(6) as ex:
        pages = dict(zip(have, ex.map(lambda t: full(host, ll_c[t][1]), have)))
    terms = [ll_t[t][1] for t in have if ll_t.get(t, (0, None))[1]]
    leads = lead1(f'{term_lang}.wikipedia.org', terms)
    files = sorted({p['pageimage'] for p in pages.values() if p.get('pageimage')})
    ii = imageinfo(files)
    json.dump({'pages': pages, 'leads': leads, 'ii': ii}, open(f'{side}_raw.json', 'w'), ensure_ascii=False)
    print(side, 'pages', len(pages), 'images', len(files), 'ii', len(ii), file=sys.stderr)
