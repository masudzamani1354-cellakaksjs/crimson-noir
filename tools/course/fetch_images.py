#!/usr/bin/env python3
"""Fetches the course's picture words from Wikimedia Commons (a fixed file per concept, chosen by hand and looked at),
records licence + author + source page, and writes a 256x256 centre-cropped JPEG to app/assets/course_img/<id>.jpg.

    python3 tools/course/fetch_images.py            # all missing
    python3 tools/course/fetch_images.py cat dog    # these again

Only free licences are accepted (CC0, public domain, CC BY, CC BY-SA); anything else stops the script.
The record goes to data/course/images.json (the build copies it into both packs; the app shows the credit).
"""
import html, io, json, pathlib, re, sys, time, urllib.parse, urllib.request
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / 'app/assets/course_img'
REC = ROOT / 'data/course/images.json'
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from image_list import IMAGES, ILLUSTRATED  # noqa: E402  id -> Commons candidates

UA = 'CrimsonNoirCourse/1.0 (https://github.com/masudzamani1354-cellakaksjs/crimson-noir)'
OK = re.compile(r'^(CC0|Public domain|PD|CC BY(-SA)? [0-9.]+( [a-z]+)?|CC BY(-SA)?)', re.I)


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA})
    for i in range(8):
        try:
            with urllib.request.urlopen(req, timeout=40) as r:
                return r.read()
        except Exception as e:  # rate limit (shared address) / network: back off
            if i == 7:
                raise
            time.sleep(20 * (i + 1))


def strip(s):
    return html.unescape(re.sub(r'<[^>]+>', '', s or '')).strip()


def search(q):
    p = urllib.parse.urlencode({'action': 'query', 'format': 'json', 'generator': 'search', 'gsrsearch': q + ' filetype:bitmap',
                                'gsrnamespace': 6, 'gsrlimit': 10, 'prop': 'imageinfo', 'iiprop': 'extmetadata|size'})
    for _ in range(8):
        j = json.loads(get('https://commons.wikimedia.org/w/api.php?' + p))
        if 'error' not in j:
            break
        time.sleep(45)  # 'search is too busy' (shared address): wait and ask again
    for pg in sorted(j.get('query', {}).get('pages', {}).values(), key=lambda x: x['index']):
        ii = pg['imageinfo'][0]
        lic = strip(ii.get('extmetadata', {}).get('LicenseShortName', {}).get('value'))
        if OK.match(lic) and ii['width'] >= 500 and ii['height'] >= 400:
            return pg['title'][5:]
    return None


def pick(k):
    for c in IMAGES[k]:
        t = search(c[7:]) if c.startswith('search:') else c
        if not t:
            continue
        try:
            return info(t)
        except SystemExit as e:
            print(k, 'skip', e)
    raise SystemExit(f'{k}: no candidate found')


def info(title):
    q = urllib.parse.urlencode({'action': 'query', 'format': 'json', 'titles': 'File:' + title, 'prop': 'imageinfo',
                                'iiprop': 'url|extmetadata', 'iiurlwidth': 400})
    j = json.loads(get('https://commons.wikimedia.org/w/api.php?' + q))
    page = next(iter(j['query']['pages'].values()))
    if 'imageinfo' not in page:
        raise SystemExit(f'not found on Commons: {title}')
    ii = page['imageinfo'][0]
    md = ii.get('extmetadata', {})
    lic = strip(md.get('LicenseShortName', {}).get('value'))
    if not OK.match(lic):
        raise SystemExit(f'{title}: licence not accepted: {lic!r}')
    return {
        'commons': title, 'licence': lic, 'licence_url': strip(md.get('LicenseUrl', {}).get('value')) or None,
        'author': strip(md.get('Artist', {}).get('value'))[:120] or 'unknown',
        'source': ii['descriptionurl'], 'thumb': ii['thumburl'],
    }


def main(ids):
    OUT.mkdir(parents=True, exist_ok=True)
    rec = json.loads(REC.read_text()) if REC.exists() else {}
    todo = [k for k in (ids or [k for k in IMAGES if k not in rec or not (OUT / f'{k}.jpg').exists()]) if k not in ILLUSTRATED]
    for k in todo:
        try:
            meta = pick(k)
        except SystemExit as e:
            print('MISSING', k, e, flush=True)
            continue
        im = Image.open(io.BytesIO(get(meta.pop('thumb')))).convert('RGB')
        w, h = im.size
        s = min(w, h)
        im = im.crop(((w - s) // 2, (h - s) // 2, (w - s) // 2 + s, (h - s) // 2 + s)).resize((256, 256), Image.LANCZOS)
        im.save(OUT / f'{k}.jpg', quality=78, optimize=True, progressive=True)
        rec[k] = meta
        REC.parent.mkdir(parents=True, exist_ok=True)
        REC.write_text(json.dumps(dict(sorted(rec.items())), ensure_ascii=False, indent=1))
        print(k, meta['commons'], meta['licence'], (OUT / f'{k}.jpg').stat().st_size, flush=True)
        time.sleep(3)
    for k in list(rec):
        if k not in IMAGES and k not in ILLUSTRATED:
            rec.pop(k)
            (OUT / f'{k}.jpg').unlink(missing_ok=True)
    REC.parent.mkdir(parents=True, exist_ok=True)
    REC.write_text(json.dumps(dict(sorted(rec.items())), ensure_ascii=False, indent=1))


if __name__ == '__main__':
    main(sys.argv[1:])
