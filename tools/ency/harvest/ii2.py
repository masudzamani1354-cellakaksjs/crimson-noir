import json
from harvest import imageinfo
for s in ('japan','iran'):
    raw=json.load(open(s+'_raw.json')); r2=json.load(open(s+'_raw2.json'))
    files=sorted({p['pageimage'] for p in r2.values() if p and p.get('pageimage')} - set(raw['ii']))
    raw['ii'].update(imageinfo(files)); json.dump(raw,open(s+'_raw.json','w'),ensure_ascii=False); print(s,len(files))
