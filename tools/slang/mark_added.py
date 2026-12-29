#!/usr/bin/env python3
"""Record which pack entries are new since a git ref, for the «جدید / 新» badge (maintenance helper).

    python3 tools/slang/mark_added.py <git-ref> <YYYY-MM-DD>

Compares the headwords of app/assets/content/{slang,kinaye,proverb}_{ja,fa}.json with the same files at <git-ref> and
writes every headword that is not there into data/slang/added.json ({pack: {word: date}}); dates already recorded
are kept. build_slang.py reads the file and puts `added` on those entries.
"""
import json
import os
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
FILES = ['slang_ja', 'slang_fa', 'kinaye_ja', 'kinaye_fa', 'proverb_ja', 'proverb_fa']


def main():
    ref, date = sys.argv[1], sys.argv[2]
    p = os.path.join(ROOT, 'data', 'slang', 'added.json')
    added = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {}
    for f in FILES:
        cur = json.load(open(os.path.join(ROOT, 'app', 'assets', 'content', f + '.json'), encoding='utf-8'))
        old = json.loads(subprocess.check_output(['git', '-C', ROOT, 'show', f'{ref}:app/assets/content/{f}.json']))
        before = {e['word'] for e in old['entries']}
        m = added.setdefault(cur['pack'], {})
        for e in cur['entries']:
            if e['word'] not in before and e['word'] not in m:
                m[e['word']] = date
        print(cur['pack'], len(old['entries']), '->', len(cur['entries']), 'new', sum(1 for v in m.values() if v == date))
    json.dump(added, open(p, 'w', encoding='utf-8'), ensure_ascii=False, indent=0, sort_keys=True)


if __name__ == '__main__':
    main()
