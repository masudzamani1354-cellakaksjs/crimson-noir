"""Regression test for furigana on one-kanji words in the cooking packs (bug 2026-12-29: 米《べい》, 柄《がら》…).

    python3 -m unittest tools/cooking/test_furigana_ctx.py

Part 1 checks the context rules directly (no tokenizer needed). Part 2 checks the built pack
app/assets/content/cooking_ja.json for the wrong readings that shipped before the fix, and the romaji on the
Persian side (traditional Hepburn: ん before b/m/p → m).
"""
import json
import os
import re
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import furigana_ctx as F  # noqa: E402
from build_cooking import romaji  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))


def bare(k, prev='', pos='', nxt=''):
    return F.decide_bare(k, prev, pos, nxt)


class ContextRules(unittest.TestCase):
    # (kanji, text before, POS of the word before, text after) → reading, None = no furigana
    CASES = [
        ('米', '', '', 'を水が澄むまで', 'こめ'),            # 米を洗う: rice, not べい (America)
        ('米', '残りの', '助詞', 'を山の形に', 'こめ'),
        ('米', 'バスマティ', '名詞', '）', 'まい'),          # compound: バスマティ米
        ('米', '短粒', '名詞', 'がよい', 'まい'),
        ('米', 'もち', '名詞', '', 'ごめ'),
        ('柄', '山の形にのせ、', '補助記号', 'で5か所', 'え'),  # handle of a spatula, not がら
        ('店', 'スパイス', '名詞', 'にあります', 'てん'),
        ('店', '頭と足を', '助詞', 'で処理', 'みせ'),
        ('分', '6〜7', '名詞', 'ゆでます', 'ふん'),          # ななふん
        ('分', '中火で10', '名詞', '、', 'ぷん'),            # じゅっぷん
        ('分', '弱火で3', '名詞', '煮ます', 'ぷん'),         # さんぷん
        ('分', '片面1', '名詞', 'ずつ', 'ぷん'),             # いっぷん
        ('分', '冷凍庫で15', '名詞', '固め', 'ふん'),        # じゅうごふん
        ('分', '米2カップ', '名詞', 'をヨーグルト', 'ぶん'),
        ('分', '紙カップに7', '名詞', '目まで', None),       # 7分目 (しちぶめ): none rather than a guess
        ('粉', '小麦', '名詞', 'をまぶし', 'こ'),
        ('粉', '上新', '名詞', 'でよい', 'こ'),
        ('粉', 'ひよこ豆の', '助詞', '）', 'こな'),
        ('粉', '', '', 'チーズ', 'こな'),
        ('汁', 'レモン', '名詞', '少々', 'じる'),
        ('汁', '玉ねぎの', '助詞', 'を絞る', 'しる'),
        ('汁', 'すっぱいぶどう', '名詞', '（', None),
        ('実', 'ケシの', '助詞', '', 'み'),                  # not じつ
        ('種', 'デーツ（', '補助記号', 'を取って', 'たね'),
        ('種', 'マザーフティ', '名詞', 'など', 'しゅ'),
        ('魚', '白身', '名詞', '（切り身）', 'ざかな'),      # not ぎょ
        ('魚', '揚げた', '助動詞', 'を合わせる', 'さかな'),
        ('朝', 'ササン', '名詞', 'の王妃', 'ちょう'),
        ('朝', '冬の', '助詞', 'や', 'あさ'),
        ('梅', '南高', '名詞', '）', 'うめ'),                # not ばい
        ('形', 'クローバー', '名詞', 'の小さな', 'がた'),    # not けい
        ('形', 'ひし', '名詞', 'に切ります', 'がた'),
        ('形', '山の', '助詞', 'にのせ', 'かたち'),
        ('形', 'やわらかく', '形容詞', 'が残る', 'かたち'),
        ('型', 'パウンド', '名詞', 'に入れ', 'がた'),
        ('型', '耐熱の', '助詞', 'に油', 'かた'),
        ('縁', 'かぶせて', '助詞', 'をとじます', 'ふち'),    # not えん
        ('細', '炒った', '助動詞', '麺', 'ほそ'),            # 細麺 (ほそめん), not さい
        ('角', '5cm', '名詞', '）', 'かく'),
        ('角', '卵白と塩を', '助詞', 'が立つまで', 'つの'),  # peaks, not かど
        ('角', 'これは', '助詞', 'です', None),
        ('方', '炊き', '動詞', 'の家庭', 'かた'),
        ('牛', 'ラムまたは', '助詞', 'ヒレ肉', 'ぎゅう'),
        ('牛', '羊または', '助詞', 'のひき肉', 'うし'),
        ('鶏', '', '', 'もも肉', 'とり'),                    # not にわとり
        ('黄', '（', '補助記号', 'えんどう豆）', 'き'),      # not こう
        ('尾', '羊の', '助詞', '脂', None),
        ('脂', '羊の尾', '名詞', '', None),
        ('箱', 'お客さまのときに', '助詞', 'で買って', 'はこ'),
        ('版', '肉を入れた', '助動詞', 'もあります', 'はん'),
        ('版', 'えび', '名詞', '。', 'ばん'),
        ('塩', '', '', '', 'しお'),
        ('謎', '', '', '', None),                            # not reviewed → none
    ]

    def test_bare(self):
        for k, prev, pos, nxt, want in self.CASES:
            with self.subTest(k=k, prev=prev, nxt=nxt):
                self.assertEqual(bare(k, prev, pos, nxt), want)

    def test_okurigana(self):
        ok = F.decide_okuri
        self.assertEqual(ok('辛', 'つら', '辛い', 'すっぱくて', '煮込み'), 'から')
        self.assertEqual(ok('通', 'かよ', '通っ', '中まで火が', 'て'), 'とお')
        self.assertIsNone(ok('通', 'かよ', '通っ', '学校に', 'て'))
        self.assertEqual(ok('開', 'ひら', '開い', '夜明け前から', 'ています'), 'あ')
        self.assertEqual(ok('開', 'あ', '開け', '途中で扉を', 'ないこと'), 'あ')
        self.assertEqual(ok('開', 'ひら', '開き', '揚げるときに', 'ます'), 'ひら')
        self.assertEqual(ok('止', 'と', '止め', '火を', 'ます'), 'と')
        self.assertIsNone(ok('止', 'と', '止め', 'なくなったら', 'ます'))
        self.assertEqual(ok('煮', 'に', '煮る', '', ''), 'に')
        self.assertEqual(ok('冷', 'さ', '冷まし', '', ''), 'さ')


class BuiltPack(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(os.path.join(ROOT, 'app/assets/content/cooking_ja.json'), encoding='utf-8') as f:
            cls.ja = json.load(f)
        with open(os.path.join(ROOT, 'app/assets/content/cooking_fa.json'), encoding='utf-8') as f:
            cls.fa = json.load(f)
        cls.text = json.dumps(cls.ja['entries'], ensure_ascii=False)

    def test_wrong_readings_gone(self):
        for bad in ['米《べい》', '柄《がら》', '鶏《にわとり》', '辛《つら》', '実《じつ》', '魚《ぎょ》', '梅《ばい》',
                    '縁《えん》', '黄《こう》', '細《さい》', '形《けい》', '通《かよ》']:
            # as a word of its own (inside a compound such as 果実《じつ》 these readings are right)
            hits = [self.text[max(0, m.start() - 8):m.end() + 4]
                    for m in re.finditer(r'(?<![\u3400-\u9fff々》])' + re.escape(bad) + r'(?![\u3400-\u9fff々])', self.text)]
            self.assertEqual(hits, [], bad)
        # 店《てん》 only right after a noun (スパイス店, 食材店); alone it is みせ
        for m in re.finditer(r'店《てん》', self.text):
            before = re.sub(r'《[^》]*》', '', self.text[max(0, m.start() - 6):m.start()])
            self.assertRegex(before[-1:], r'[\u30a0-\u30ff\u3400-\u9fff]', before)
        # 分《ふん》 / 分《ぷん》 only after a number, and the right one for that number
        for m in re.finditer(r'([0-9０-９])分《(ふん|ぷん)》', self.text):
            self.assertEqual(m.group(2), 'ぷん' if m.group(1) in '13468０0' else 'ふん', m.group(0))
        for m in re.finditer(r'(.)分《(ふん|ぷん)》', self.text):
            self.assertRegex(m.group(1), r'[0-9０-９]', m.group(0))

    def test_readings_are_kana(self):
        for r in re.findall(r'《([^》]*)》', self.text):
            self.assertRegex(r, r'^[\u3040-\u309fー]+$')

    def test_romaji_hepburn(self):
        self.assertEqual(romaji('てんぷら'), 'tempura')
        self.assertEqual(romaji('しんばし'), 'shimbashi')
        self.assertEqual(romaji('あんみつ'), 'ammitsu')
        self.assertEqual(romaji('とんかつ'), 'tonkatsu')
        self.assertEqual(romaji('きんいろ'), "kin'iro")
        self.assertEqual(romaji('まっちゃ'), 'matcha')
        for e in self.fa['entries']:
            self.assertEqual(e['romaji'], romaji(e['reading']), e['id'])
            self.assertNotRegex(e['romaji'], r'n[bmp]', e['id'])


if __name__ == '__main__':
    unittest.main()
