"""Context check for furigana on single-kanji words in the cooking packs (Japanese side).

Why: SudachiPy proposes one reading per word and tools/slang/ruby.py accepted any reading that JmdictFurigana uses for
that kanji somewhere. For a word that is ONE kanji that is not enough: the dictionary knows 米 as こめ, まい and べい, so
「米を洗う」 came out as 米《べい》 (America), 柄 as がら instead of え (a spatula's handle), 店 as てん in 「店で」,
鶏 as にわとり in 鶏もも肉, 辛い as つらい in a stew…

Rule (reviewed by hand on every single-kanji word of both packs, 2026-12-29):
  * a single-kanji word gets furigana only when the kanji is in this table: either a context rule below decides the
    reading from the words around it, or the word was reviewed and its one reading is fixed in BARE / OKURI;
  * a single kanji that is not in the table, or a context the rule cannot decide, gets NO furigana. Nothing is guessed.
Multi-kanji words keep the dictionary check (whole-word JmdictFurigana entry), which was reviewed and is right.
"""
from __future__ import annotations

import re

KATA = re.compile(r'[\u30a0-\u30ffー]')
KAN = re.compile(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff々]')
DIGIT = re.compile(r'[0-9０-９]')

# Reviewed bare single-kanji words whose reading does not change in these packs (kanji → reading).
BARE = {
    '塩': 'しお', '煮': 'に', '肉': 'にく', '卵': 'たまご', '油': 'あぶら', '豆': 'まめ', '鍋': 'なべ', '湯': 'ゆ',
    '葉': 'は', '皮': 'かわ', '色': 'いろ', '用': 'よう', '手': 'て', '液': 'えき', '糸': 'いと', '羊': 'ひつじ',
    '穴': 'あな', '串': 'くし', '器': 'うつわ', '麺': 'めん', '約': 'やく', '晩': 'ばん', '皿': 'さら', '状': 'じょう',
    '底': 'そこ', '厚': 'あつ', '味': 'あじ', '夏': 'なつ', '酢': 'す', '口': 'くち', '布': 'ぬの', '州': 'しゅう',
    '別': 'べつ', '秋': 'あき', '枚': 'まい', '芯': 'しん', '風': 'ふう', '具': 'ぐ', '秒': 'びょう', '頭': 'あたま',
    '足': 'あし', '層': 'そう', '粒': 'つぶ', '回': 'かい', '冬': 'ふゆ', '氷': 'こおり', '肺': 'はい', '似': 'に',
    '星': 'ほし', '紙': 'かみ', '茶': 'ちゃ', '象': 'ぞう', '耳': 'みみ', '指': 'ゆび', '幅': 'はば', '緑': 'みどり',
    '量': 'りょう', '可': 'か', '産': 'さん', '体': 'からだ', '式': 'しき', '数': 'すう', '倍': 'ばい', '網': 'あみ',
    '輪': 'わ', '桑': 'くわ', '板': 'いた', '縦': 'たて', '骨': 'ほね', '鯛': 'たい', '面': 'めん', '目': 'め',
    '昔': 'むかし', '台': 'だい', '熱': 'あつ', '品': 'ひん', '窓': 'まど', '組': 'くみ', '扉': 'とびら', '糖': 'とう',
    '棒': 'ぼう', '波': 'なみ', '庭': 'にわ', '炭': 'すみ', '鴨': 'かも', '席': 'せき', '黒': 'くろ', '茎': 'くき',
    '元': 'もと', '砂': 'すな', '春': 'はる', '芽': 'め', '順': 'じゅん', '裏': 'うら', '舌': 'した', '毛': 'け',
    '殻': 'から', '花': 'はな', '甘': 'あま', '背': 'せ', '道': 'みち', '命': 'いのち', '袋': 'ふくろ', '膜': 'まく',
    '個': 'こ', '根': 'ね', '字': 'じ', '飴': 'あめ', '類': 'るい', '筋': 'すじ', '固': 'かた', '次': 'つぎ', '横': 'よこ',
    '点': 'てん', '玉': 'たま', '系': 'けい', '端': 'はし', '綿': 'わた', '実': 'み', '梅': 'うめ', '縁': 'ふち',
    '柄': 'え', '鶏': 'とり', '脂': 'あぶら', '赤': 'あか', '青': 'あお',
}

# Kanji whose okurigana word was reviewed: the dictionary reading is right whatever the ending EXCEPT these, which
# have two readings with the same ending and are decided by context (or dropped).
OKURI_AMBIGUOUS = {'辛', '通', '開', '止', '空', '解', '臭', '弾', '汚', '抱', '被', '降', '外', '後', '生', '上', '下',
                   '入', '出', '行', '来', '著', '表', '現', '細', '冷', '重', '苦', '角', '分'}


NOT_NOUN = ('助詞', '補助記号', '接続詞', '助動詞', '動詞', '形容詞', '形状詞', '副詞', '')

# Two words the tokenizer splits whose compound reading changes (rendaku); merged and checked against JmdictFurigana.
COMPOUNDS = {'粉砂糖': 'こなざとう'}


def _minutes(num: str) -> str:
    """分 after a number: 1, 3, 4, 6, 8, 10 (0) → ぷん, otherwise ふん (2 にふん, 5 ごふん, 7 ななふん, 9 きゅうふん)."""
    d = num[-1]
    d = chr(ord(d) - 0xFEE0) if '０' <= d <= '９' else d
    return 'ぷん' if d in '13468' or (d == '0') else 'ふん'


def decide_bare(k: str, prev: str, prev_pos: str, nxt: str):
    """Reading for a one-kanji word k with no kana ending. prev = text before it (in the same field), prev_pos = Sudachi
    part of speech of the word before it, nxt = text after it. Returns the reading, or None = no furigana."""
    p = prev[-1:] if prev else ''
    suffix = bool(p) and (KAN.match(p) or KATA.match(p))  # glued to a noun before it: 菓子店, バスマティ米, スパイス店
    if k == '米':
        if prev.endswith('もち'):
            return 'ごめ'
        return 'まい' if suffix else 'こめ'
    if k == '店':
        return 'てん' if suffix else 'みせ'
    if k == '分':
        if nxt.startswith('目'):
            return None  # 7分目 (しちぶめ) — the dictionary splits it wrongly
        m = re.search(r'([0-9０-９]+)$', prev)
        if m:
            return _minutes(m.group(1))
        if p and (KATA.match(p) or KAN.match(p)):
            return 'ぶん'  # 2カップ分, 4人分
        return None
    if k == '粉':
        if suffix:
            return 'こ'  # 小麦粉 (split), 上新粉, 米粉
        if p == '' or prev_pos in NOT_NOUN:
            return 'こな'  # 粉チーズ, ひよこ豆の粉, ふるった粉, 余分な粉
        return None  # glued to a hiragana noun: no reviewed reading
    if k == '汁':
        if suffix:
            return 'じる'  # レモン汁, ライム汁
        if p == '' or prev_pos in NOT_NOUN:
            return 'しる'  # 玉ねぎの汁, すりおろした汁, 甘ずっぱい汁
        return None  # ぶどう汁: じる/しる both heard → none
    if k == '種':
        return 'しゅ' if suffix else 'たね'
    if k == '魚':
        if prev.endswith('白身'):
            return 'ざかな'
        return None if suffix else 'さかな'
    if k == '朝':
        return 'ちょう' if (p and KATA.match(p)) else ('あさ' if not suffix else None)
    if k in ('形', '型'):
        if suffix or (prev_pos == '名詞' and re.match(r'[\u3040-\u309f]', p)):
            return 'がた'  # クローバー形, 半月形, くし形, ひし形, パウンド型
        if p == '' or prev_pos in NOT_NOUN:
            return 'かたち' if k == '形' else 'かた'  # 山の形, 平たい形, 熱い型, 敷いた型
        return None
    if k == '細':
        return 'ほそ' if nxt.startswith('麺') else None  # 細麺
    if k == '角':
        if p and (DIGIT.match(p) or re.match(r'[a-zA-Z]', p)):
            return 'かく'  # 3cm角
        if re.match(r'^[がはを]立', nxt):
            return 'つの'  # 角が立つ (meringue peaks)
        return None
    if k == '方':
        return 'かた' if prev_pos == '動詞' else None  # 炊き方
    if k == '牛':
        return 'うし' if nxt.startswith('の') else 'ぎゅう'  # 牛ヒレ肉, 牛すね肉
    if k == '黄':
        return 'き' if nxt.startswith('えんどう') else None
    if k == '尾':
        return None  # 尾脂: no reviewed reading
    if k == '脂':
        return None if prev.endswith('尾') else 'あぶら'
    if k == '箱':
        return 'ばこ' if suffix else 'はこ'
    if k == '版':
        return 'ばん' if (suffix or (p and prev_pos == '名詞')) else 'はん'
    return BARE.get(k)


def decide_okuri(k: str, default: str, surface: str, prev: str, nxt: str):
    """Reading of the kanji in a one-kanji word with a kana ending (煮る, 辛い). default = the dictionary's reading."""
    if k not in OKURI_AMBIGUOUS:
        return default
    tail = surface[1:]
    if k == '辛':
        return 'から'  # cooking: spicy, never つらい
    if k == '通':
        return 'とお' if prev.endswith('火が') else None  # 火が通る
    if k == '止':
        return 'と' if prev.endswith('火を') and tail[:1] == 'め' else None  # 火を止める (never やめる here)
    if k == '開':
        if tail.startswith('け'):
            return 'あ'  # 扉を開ける
        if prev.endswith('から'):
            return 'あ'  # (店が) 夜明け前から開いています
        if prev.endswith('ときに'):
            return 'ひら'  # 揚げるときに開きます (the pastry opens)
        return None
    if k == '冷':
        return default if tail[:1] in ('た', 'ま', 'め', 'や', 'え') else None  # 冷たい/冷ます/冷める/冷やす/冷える
    if k == '重':
        return default if tail[:1] in ('ね', 'な', 'く', 'し', 'い', 'た') else None
    if k == '細':
        return default if tail[:2] in ('かい', 'かく', 'い', 'く') or tail[:1] in ('い', 'く') else None
    if k == '苦':
        return default if tail[:1] in ('み', 'く', 'い') and default == 'にが' else None
    if k == '分':
        return default if tail[:1] in ('け', 'か') and default == 'わ' else None
    if k == '角':
        return None
    return None
