#!/usr/bin/env python3
"""Encyclopedia pack v2 (see docs/encyclopedia-schema.md).

Merges the harvested Wikipedia articles (fa + ja Wikipedia, CC BY-SA 4.0, text excerpted as written, one revision id
per source) into app/assets/content/ency.json, keeping every v1 item as it is.

  app/assets/content/ency.json            v2 index: cats, belief_kinds, evidence, items (all v1 fields + v2 fields
                                          except the long `sections`; an item with a body has "body": true)
  app/assets/content/ency_sections.json.gz {id: sections[]} — article bodies, read only when an article is opened

Fixes: category id food → food-culture (v1 already uses `food` for dishes), related ids must exist (others dropped),
duplicate ids skipped (v1 wins), every item needs ≥1 source, every image needs author + licence + source_url.
Usage: python3 tools/ency/merge_v2.py <ency_items.json> <cats.json>
"""
import gzip, json, sys, os

ROOT = os.path.join(os.path.dirname(__file__), '..', '..')
OUT = os.path.join(ROOT, 'app', 'assets', 'content')
CATMAP = {'food': 'food-culture'}
UPDATED = '2026-12-31'
SKIP = {'ir-hostage'}  # harvested article is the generic topic, not about Iran


def main(items_path, cats_path):
    v1 = json.load(open(os.path.join(OUT, 'ency.json'), encoding='utf-8'))
    draft = json.load(open(items_path, encoding='utf-8'))
    new_cats = json.load(open(cats_path, encoding='utf-8'))
    cats = list(v1['cats'])
    have = {c['id'] for c in cats}
    for cid, fa, ja, icon in new_cats:
        cid = CATMAP.get(cid, cid)
        if cid not in have:
            cats.append({'id': cid, 'fa': fa, 'ja': ja, 'icon': icon})
            have.add(cid)
    items = []
    ids = set()
    for it in v1['items']:
        items.append(it)
        ids.add(it['id'])
    # Keep every body already in the pack; a re-run only adds or replaces bodies for the items it carries
    # (it used to start from an empty dict and wipe the earlier bodies).
    sec_path = os.path.join(OUT, 'ency_sections.json.gz')
    bodies = {}
    if os.path.exists(sec_path):
        with gzip.open(sec_path, 'rt', encoding='utf-8') as f:
            bodies = json.load(f)
    dropped_img = 0
    names_fa = {i['name_fa'] for i in items}
    names_ja = {i['name_ja'] for i in items}
    for side in ('japan', 'iran'):
        for it in draft[side]:
            if it['id'] in ids:
                # Already in the pack: keep its index entry, but take the harvested body when it has none yet.
                secs = it.get('sections')
                if secs and it['id'] not in bodies:
                    bodies[it['id']] = secs
                    for old in items:
                        if old['id'] == it['id']:
                            old['body'] = True
                continue
            if it['id'] in SKIP or it['name_fa'] in names_fa or it['name_ja'] in names_ja:
                continue  # same article as an item already in the pack (another English title led to it)
            it = dict(it)
            it['cat'] = CATMAP.get(it['cat'], it['cat'])
            assert it['cat'] in have, it['cat']
            assert it.get('sources'), it['id']
            imgs = [im for im in it.get('images', []) if im.get('author') and im.get('license') and im.get('source_url') and (im.get('url') or im.get('file'))]
            dropped_img += len(it.get('images', [])) - len(imgs)
            if imgs:
                it['images'] = imgs
            else:
                it.pop('images', None)
            secs = it.pop('sections', None)
            if secs:
                bodies[it['id']] = secs
                it['body'] = True
            ids.add(it['id'])
            names_fa.add(it['name_fa'])
            names_ja.add(it['name_ja'])
            items.append(it)
    for it in items:
        if it.get('body') and it['id'] not in bodies:
            it.pop('body')
    bad = 0
    for it in items:
        if 'related' in it:
            rel = [r for r in it['related'] if r in ids and r != it['id']]
            bad += len(it['related']) - len(rel)
            if rel:
                it['related'] = rel
            else:
                it.pop('related')
    wsrc = {'title': 'Wikipedia (fa, ja) — CC BY-SA 4.0; article text excerpted as written, each item names its revision', 'url': 'https://creativecommons.org/licenses/by-sa/4.0/'}
    added = len(items) - len(v1['items'])
    out = {
        # a run that adds articles bumps the pack version (the app takes a server pack only when it is newer)
        'version': v1.get('version', 2) + (1 if added else 0),
        'updated': UPDATED if added else v1.get('updated', UPDATED),
        'sources': [x for x in v1.get('sources', []) if x != wsrc] + [wsrc],
        'cats': cats,
        'belief_kinds': v1['belief_kinds'],
        'evidence': v1['evidence'],
        'items': items,
    }
    json.dump(out, open(os.path.join(OUT, 'ency.json'), 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
    with gzip.open(os.path.join(OUT, 'ency_sections.json.gz'), 'wt', encoding='utf-8', compresslevel=9) as f:
        json.dump({k: bodies[k] for k in sorted(bodies) if k in ids}, f, ensure_ascii=False, separators=(',', ':'))
    from collections import Counter
    print('items', len(items), 'bodies', len(bodies), 'related dropped', bad, 'images dropped', dropped_img)
    print('origin', Counter(i.get('origin') for i in items))
    print('cats', Counter(i['cat'] for i in items))


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
