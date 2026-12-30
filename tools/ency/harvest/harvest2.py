import json, sys, concurrent.futures as cf
from harvest import full as _full
def full(h,t):
    try: return _full(h,t)
    except Exception as e: return None
side = sys.argv[1]
ll = json.load(open(f'{side}_ll.json'))
lang = 'ja' if side == 'japan' else 'fa'
# all topics having a term-language article (even if the content-language one is missing)
todo = {t: v[1] for t, v in ll['t'].items() if v[1]}
with cf.ThreadPoolExecutor(6) as ex:
    res = dict(zip(todo, ex.map(lambda t: full(f'{lang}.wikipedia.org', todo[t]), todo)))
json.dump(res, open(f'{side}_raw2.json', 'w'), ensure_ascii=False)
print(side, lang, len(res))
