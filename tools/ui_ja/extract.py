import sys, re, os, json
from dartstr import units, FA
ROOT = os.path.join(os.path.dirname(__file__), '..', '..', 'app', 'lib')
FILES = open(os.path.join(os.path.dirname(__file__), 'files.txt')).read().split()

def todo(src):
    for a, b, spans in units(src):
        t = src[a:b]
        if not FA.search(t):
            continue
        pre = src[max(0, a - 40):a]
        if re.search(r'\btrp?\(\s*$', pre):
            continue  # already tr(fa, …)
        if re.search(r'\b\w*Fa\s*:\s*$', pre) or re.search(r'\bfa\s*:\s*$', pre):
            continue  # titleFa: — data that has a Japanese twin field
        line_start = src.rfind('\n', 0, a) + 1
        if src[line_start:a].lstrip().startswith('//'):
            continue
        yield a, b, t

if __name__ == '__main__':
    out = []
    for f in FILES:
        p = os.path.join(ROOT, f)
        src = open(p, encoding='utf-8').read()
        for a, b, t in todo(src):
            ln = src.count('\n', 0, a) + 1
            out.append(f'{f}:{ln}\t' + t.replace('\n', '⏎'))
    print('\n'.join(out))
    print(len(out), file=sys.stderr)
