#!/usr/bin/env python3
"""Tests for tools/dict_fa (validator, merge, byte-stable pack). Run: python3 -m unittest tools/dict_fa/test_dict_fa.py"""
import gzip
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from common import clean_fa, line_problem, normalize_search, read_jsonl, senses_hash, validate, write_jsonl  # noqa: E402

CAT = {'id': 1467640, 'w': '猫', 'r': 'ねこ', 'jlpt': 5, 'rank': 1,
       's': [{'pos': ['n'], 'misc': [], 'gloss': ['cat (esp. the domestic cat, Felis catus)']},
             {'pos': ['n'], 'misc': ['col'], 'gloss': ['shamisen']}]}
CAT['h'] = senses_hash(CAT['s'])
CD = {'id': 1000001, 'w': 'ＣＤ', 'r': 'シーディー', 'jlpt': None, 'rank': 30,
      's': [{'pos': ['n'], 'misc': ['abbr'], 'gloss': ['CD', 'compact disc']}]}
CD['h'] = senses_hash(CD['s'])


class Validator(unittest.TestCase):
    def test_sense_count_must_match(self):
        self.assertIsNone(validate(CAT, ['گربه', 'شامیسن']))
        self.assertEqual(validate(CAT, ['گربه']), 'senses 1/2')
        self.assertEqual(validate(CAT, ['گربه', 'شامیسن', 'گیشا']), 'senses 3/2')
        self.assertEqual(validate(CAT, 'گربه'), 'not_a_list')

    def test_non_empty_persian(self):
        self.assertEqual(validate(CAT, ['گربه', '']), 'empty')
        self.assertEqual(validate(CAT, ['cat', 'شامیسن']), None)  # repeats an English term (allowed like "CD")
        self.assertEqual(validate(CAT, ['dog', 'شامیسن']), 'no_persian')

    def test_latin_leftovers(self):
        self.assertEqual(line_problem('گربه Felis', ['cat (esp. the domestic cat, Felis catus)']), None)
        self.assertEqual(line_problem('گربه kitty', ['cat']), 'latin:kitty')
        self.assertIsNone(validate(CD, ['CD، لوح فشرده']))

    def test_clean_and_search_normalisation(self):
        self.assertEqual(clean_fa('1. كتاب ي.'), 'کتاب ی')
        self.assertEqual(clean_fa(' مُعَلِّم '), 'معلم')
        self.assertEqual(normalize_search('گربهٔ\u200cخانگی'), 'گربه خانگی')  # hamza above U+0654 dropped, as in the app
        self.assertEqual(normalize_search('معلّم'), 'معلم')
        self.assertEqual(normalize_search('كتاب'), 'کتاب')

    def test_hash_tracks_english_only(self):
        other = [dict(s, pos=['v1']) for s in CAT['s']]
        self.assertEqual(senses_hash(other), CAT['h'])
        changed = [dict(CAT['s'][0], gloss=['cat']), CAT['s'][1]]
        self.assertNotEqual(senses_hash(changed), CAT['h'])


class Merge(unittest.TestCase):
    def test_merge_keeps_valid_current_rows_and_is_byte_stable(self):
        d = tempfile.mkdtemp()
        ent = os.path.join(d, 'entries.jsonl.gz')
        write_jsonl(ent, [CAT, CD])
        prev = os.path.join(d, 'prev.jsonl.gz')
        write_jsonl(prev, [{'id': CAT['id'], 'h': 'stale', 'fa': ['x', 'y'], 'm': 'old'}])
        shard = os.path.join(d, 'shard-0.jsonl')
        write_jsonl(shard, [{'id': CAT['id'], 'h': CAT['h'], 'fa': ['گربه', 'شامیسن'], 'm': 'gemini-3.1-flash-lite'},
                            {'id': CD['id'], 'h': CD['h'], 'fa': ['لوح فشرده', 'اضافه'], 'm': 'gemini-3.1-flash-lite'}])
        outs = []
        for n in (1, 2):
            out = os.path.join(d, f'out{n}.jsonl.gz')
            stats = os.path.join(d, f's{n}.json')
            subprocess.run([sys.executable, os.path.join(HERE, 'merge.py'), '--entries', ent, '--prev', prev,
                            '--shards', shard, '--out', out, '--stats', stats], check=True, capture_output=True)
            outs.append(out)
            s = json.load(open(stats))
            self.assertEqual(s['translated'], 1)
            self.assertEqual(s['pending'], 1)
            self.assertEqual(s['dropped'], {'english_changed': 1, 'senses': 1})
            self.assertEqual(s['jlpt']['N5'], '1/1')
        rows = read_jsonl(outs[0])
        self.assertEqual(rows, [{'id': CAT['id'], 'h': CAT['h'], 'fa': ['گربه', 'شامیسن'], 'm': 'gemini-3.1-flash-lite'}])
        a, b = (hashlib.sha256(open(o, 'rb').read()).hexdigest() for o in outs)
        self.assertEqual(a, b)
        with gzip.open(outs[0]) as f:
            self.assertTrue(f.read())


if __name__ == '__main__':
    unittest.main()
