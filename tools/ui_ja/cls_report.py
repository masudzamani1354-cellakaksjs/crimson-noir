import os
from extract import todo, FILES, ROOT
from classify import classify
for f in FILES:
    src = open(os.path.join(ROOT, f), encoding='utf-8').read()
    for a, b, t in todo(src):
        c = classify(src, a)
        if c != 'CODE':
            print(f, src.count('\n', 0, a) + 1, c, t[:50].replace('\n', '⏎'))
