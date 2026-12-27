"""Checks every ruby annotation 漢字《かな》 in the app's Dart sources against JmdictFurigana: the kanji run and its
reading must be a (kanji, reading) pair that JmdictFurigana itself segments that way (a whole entry, or a run of
consecutive kanji segments inside one). Nothing is guessed: an annotation that is not found fails the check.

    python3 tools/ui_ja/check_ruby.py --jf <JmdictFurigana.json> [paths...]   (default: app/lib)
"""
import argparse, json, os, re, sys

RUBY = re.compile(r'([\u3400-\u9fff\uf900-\ufaff々]+)《([^》]+)》')
KANJI = re.compile(r'^[\u3400-\u9fff\uf900-\ufaff々]+$')


def load_pairs(jf_path):
    data = json.load(open(jf_path, encoding='utf-8-sig'))
    pairs = set()
    for e in data:
        segs = e['furigana']
        for i in range(len(segs)):
            base, rt = '', ''
            for j in range(i, len(segs)):
                s = segs[j]
                if not s.get('rt') or not KANJI.match(s['ruby']):
                    break
                base += s['ruby']
                rt += s['rt']
                pairs.add((base, rt))
        if KANJI.match(e['text']):
            pairs.add((e['text'], e['reading']))
    return pairs


def scan(paths):
    for p in paths:
        if os.path.isdir(p):
            for root, _, files in os.walk(p):
                for f in files:
                    if f.endswith('.dart') and not f.endswith('.g.dart'):
                        yield os.path.join(root, f)
        else:
            yield p


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--jf', required=True)
    ap.add_argument('paths', nargs='*')
    a = ap.parse_args()
    here = os.path.dirname(os.path.abspath(__file__))
    paths = a.paths or [os.path.join(here, '..', '..', 'app', 'lib')]
    pairs = load_pairs(a.jf)
    bad, n = [], 0
    for f in scan(paths):
        src = open(f, encoding='utf-8').read()
        for m in RUBY.finditer(src):
            n += 1
            if (m[1], m[2]) not in pairs:
                bad.append(f'{os.path.relpath(f)}:{src.count(chr(10), 0, m.start()) + 1}: {m[1]}《{m[2]}》')
    for b in bad:
        print('NOT IN JmdictFurigana:', b)
    print(f'{n} ruby annotations, {len(bad)} unverified')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
