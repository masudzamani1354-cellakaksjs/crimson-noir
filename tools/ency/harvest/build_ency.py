import json, re, sys, html
sys.path.insert(0, '/workspace/work/cn-content/data')
from hepburn import reading_to_hepburn
CATS = [
 ('history','تاریخ','歴史《れきし》','history_edu'),('people','چهره‌های نامدار','人物《じんぶつ》','person'),
 ('geography','جغرافیا و شهرها','地理《ちり》・都市《とし》','place'),('religion','دین و باورها','宗教《しゅうきょう》・信仰《しんこう》','temple_buddhist'),
 ('festivals','جشن‌ها و گاه‌شماری','祭《まつ》り・暦《こよみ》','celebration'),('literature','ادبیات و شعر','文学《ぶんがく》・詩《し》','menu_book'),
 ('arts','هنر، موسیقی و سینما','芸術《げいじゅつ》・音楽《おんがく》・映画《えいが》','palette'),('architecture','معماری','建築《けんちく》','account_balance'),
 ('food-culture','فرهنگ خوراک','食文化《しょくぶんか》','ramen_dining'),('medicine','پزشکی سنتی و سلامت','伝統医学《でんとういがく》・健康《けんこう》','healing'),
 ('society','جامعه و زندگی روزمره','社会《しゃかい》・暮《く》らし','groups'),('education','آموزش','教育《きょういく》','school'),
 ('economy','اقتصاد','経済《けいざい》','payments'),('language','زبان و خط','言語《げんご》・文字《もじ》','translate'),
 ('science','علم و اختراع','科学《かがく》・発明《はつめい》','science'),('sports','ورزش','スポーツ','sports_martial_arts'),
 ('mythology','اسطوره و افسانه','神話《しんわ》・伝説《でんせつ》','auto_stories')]
CATMAP = {'food': 'food-culture'}
DROP = re.compile(r'^(脚注|注釈|出典|参考文献|参考資料|関連項目|外部リンク|関連書籍|ギャラリー|画像|注|関連文献|文献|脚注・出典|補註|منابع|منبع|پانویس|پانویس‌ها|جستارهای وابسته|پیوند به بیرون|یادداشت‌ها|نگارخانه|گالری|برای مطالعهٔ بیشتر|برای مطالعه بیشتر|کتاب‌شناسی|پیوند به بیرون|منابع و پانویس|پیوندهای بیرونی|ارجاعات|فهرست منابع|جستارهای مرتبط)$')
FREE = re.compile(r'^(Public domain|PD|CC0|CC BY(-SA)? ?\d|CC-BY|CC BY-SA|Attribution|GFDL|FAL|Copyrighted free use)', re.I)
SEC_CAP, SECS, LEAD_CAP = 1800, 8, 2200

def clean(t):
    lines = [l for l in t.split('\n') if '\\displaystyle' not in l and not l.strip().startswith('{')]
    t = '\n'.join(lines)
    t = re.sub(r'\n{3,}', '\n\n', t)
    return t.strip()

def cap(t, n):
    if len(t) <= n: return t
    cut = t[:n]
    m = max(cut.rfind(x) for x in ('。', '.', '.\n', '؟', '!', '！'))
    return (cut[:m+1] if m > n * 0.5 else cut) + ' …'

def split(extract):
    parts = re.split(r'\n*(={2,}) *(.+?) *={2,}\n*', '\n' + extract)
    lead = clean(parts[0]); secs = []; cur = None
    for i in range(1, len(parts), 3):
        lvl, title, body = len(parts[i]), parts[i+1].strip(), parts[i+2]
        if lvl == 2:
            cur = [title, clean(body), DROP.match(title) is not None]; secs.append(cur)
        elif cur is not None:
            sub = clean(body)
            if sub and not cur[2]: cur[1] += ('\n\n' if cur[1] else '') + title + '\n' + sub
    return lead, [(t, b) for t, b, d in secs if not d and len(b) > 80]

def summary(lead, lang):
    first = lead.split('\n')[0]
    sents = re.split(r'(?<=[。.!؟])\s*', first)
    out = ''
    for s in sents:
        if len(out) + len(s) > 420 and out: break
        out += s + ('' if lang == 'ja' else ' ')
    return out.strip()

def kana_of(lead, title):
    m = re.search(r'[（(]([ぁ-ゖー・ ]+)[、,，）)]', lead[:200])
    return m.group(1).replace(' ', '') if m else None

def fa_latin(lead_ja):
    m = re.search(r'ペルシア語[:：]\s*[\u0600-\u06ff\u200c ]+[、,]\s*([A-Za-zāīūčšžġḡḫḥ\'ʼʿʾ\-ēōá-ú ]+)[）)、]', lead_ja[:300])
    return m.group(1).strip() if m else None

def artist(meta):
    a = meta.get('Artist', {}).get('value', '')
    a = html.unescape(re.sub(r'<[^>]+>', '', a)).strip()
    return re.sub(r'\s+', ' ', a)[:120]

def img(raw, names, caption_fa, caption_ja):
    for n in names:
        if not n: continue
        ii = raw['ii'].get(n) or raw['ii'].get(n.replace('_', ' '))
        if not ii: continue
        meta = ii.get('extmetadata', {})
        lic = meta.get('LicenseShortName', {}).get('value', '')
        if not FREE.match(lic) or 'NonFree' in json.dumps(meta.get('NonFree', '')) or meta.get('NonFree', {}).get('value') == 'true':
            continue
        if not ii.get('mime', '').startswith('image/') or ii.get('mime') == 'image/tiff': continue
        au = artist(meta) or ('unknown (public domain)' if lic.lower().startswith(('public', 'pd')) else '')
        if not au: continue
        return {'url': ii.get('thumburl') or ii['url'], 'caption_fa': caption_fa, 'caption_ja': caption_ja, 'author': au,
                'license': lic, 'license_url': meta.get('LicenseUrl', {}).get('value', ''), 'source_url': ii['descriptionurl']}
    return None

def slug(s):
    return re.sub(r'[^a-z0-9]+', '-', s.lower().encode('ascii', 'ignore').decode()).strip('-')[:60]

def wsrc(p, lang):
    rev = p['revisions'][0]['revid']
    name = {'fa': 'ویکی‌پدیای فارسی', 'ja': 'ウィキペディア日本語版'}[lang]
    return {'title': f"{p['title']} — {name} (Wikipedia {lang}, oldid {rev}, CC BY-SA 4.0; text excerpted as written)",
            'url': f'https://{lang}.wikipedia.org/w/index.php?oldid={rev}'}

def build(side):
    ns = {}; exec(open(f'topics_{side}.py').read(), ns); T = ns['T']
    raw = json.load(open(f'{side}_raw.json')); r2 = json.load(open(f'{side}_raw2.json')); ll = json.load(open(f'{side}_ll.json'))
    pfx, origin = ('jp', 'jp') if side == 'japan' else ('ir', 'ir')
    items, seen = [], set()
    for cat, titles in T.items():
        for t in titles:
            pf = raw['pages'].get(t) if side == 'japan' else r2.get(t)
            pj = r2.get(t) if side == 'japan' else raw['pages'].get(t)
            if not pf or not pj or pf.get('missing') or pj.get('missing'): continue
            reader = pf if side == 'japan' else pj
            if len(reader.get('extract', '')) < 450: continue   # 2026-12-31: 600 → 450 (a short fa/ja article still gives a real paragraph)
            iid = f"{pfx}-{slug(ll['c'].get(t, [t])[0] if ll['c'].get(t) else t)}"
            if iid in seen: continue
            seen.add(iid)
            lf, sf = split(pf.get('extract', '')); lj, sj = split(pj.get('extract', ''))
            if not lf or not lj: continue
            sources = [wsrc(pf, 'fa'), wsrc(pj, 'ja')]
            sections = []
            sections.append({'id': 'intro', 'title_fa': 'درآمد', 'fa': cap(lf, LEAD_CAP), 'src': [0]})
            for i, (st, b) in enumerate(sf[:SECS]):
                sections.append({'id': f'fa{i+1}', 'title_fa': st, 'fa': cap(b, SEC_CAP), 'src': [0]})
            sections.append({'id': 'intro-ja', 'title_ja': '概要《がいよう》', 'ja': cap(lj, LEAD_CAP), 'src': [1]})
            for i, (st, b) in enumerate(sj[:SECS]):
                sections.append({'id': f'ja{i+1}', 'title_ja': st, 'ja': cap(b, SEC_CAP), 'src': [1]})
            terms = []
            kana = kana_of(lj, pj['title'])
            name_kana = None
            if side == 'japan':
                term = {'t': pj['title'], 'lang': 'ja'}
                if re.search(r'[\u3400-\u9fff]', pj['title']) and kana:
                    term['k'] = kana; name_kana = kana
                    r = reading_to_hepburn(kana)
                    if r: term['r'] = r
                elif re.fullmatch(r'[ぁ-ゖァ-ヺー・]+', pj['title']):
                    r = reading_to_hepburn(pj['title'].replace('・', ''))
                    if r: term['r'] = r
                term['m_fa'] = pf['title']; term['m_ja'] = pj['title']
                terms.append(term)
            else:
                term = {'t': pf['title'], 'lang': 'fa'}
                lat = fa_latin(lj)
                if lat: term['r'] = lat
                term['m_fa'] = pf['title']; term['m_ja'] = pj['title']
                terms.append(term)
                if re.search(r'[\u3400-\u9fff]', pj['title']) and kana: name_kana = kana
            names = [reader.get('pageimage'), (pj if reader is pf else pf).get('pageimage'), raw.get('enimg', {}).get(t)]
            im = img(raw, names, pf['title'], pj['title'])
            it = {'id': iid, 'cat': cat, 'name_fa': pf['title'], 'name_ja': pj['title'], 'fa': summary(lf, 'fa'), 'ja': summary(lj, 'ja'),
                  'sources': sources, 'updated': '2026-12-31', 'origin': origin}
            if term.get('r') and side == 'japan': it['r'] = term['r']
            if side == 'iran' and term.get('r'): it['r'] = term['r']
            it['tags'] = [cat, side, slug(ll['c'][t][0]) if ll['c'].get(t) else slug(t)]
            if name_kana: it['name_kana'] = name_kana
            it['name_orig'] = pj['title'] if side == 'japan' else pf['title']
            it['sections'] = sections
            if im: it['images'] = [im]
            it['terms'] = terms
            it['age'] = 0
            it['_text'] = pf.get('extract', '') + pj.get('extract', '')
            items.append(it)
    # related: other items whose name appears in this article's text
    for it in items:
        rel = []
        for o in items:
            if o is it: continue
            if (len(o['name_fa']) >= 3 and o['name_fa'] in it['_text']) or (len(o['name_ja']) >= 2 and o['name_ja'] in it['_text']):
                rel.append(o['id'])
            if len(rel) >= 6: break
        if rel: it['related'] = rel
    for it in items:
        it.pop('_text')
        # keep schema key order: move related/age after terms
        if 'related' in it:
            r = it.pop('related'); a = it.pop('age'); it['related'] = r; it['age'] = a
    return items

if __name__ == '__main__':
    out = {}
    for side in ('japan', 'iran'):
        out[side] = build(side)
        from collections import Counter
        c = Counter(i['cat'] for i in out[side])
        print(side, len(out[side]), 'with image', sum('images' in i for i in out[side]), dict(c))
    json.dump(out, open('ency_items.json', 'w'), ensure_ascii=False)
    json.dump(CATS, open('cats.json', 'w'), ensure_ascii=False)
