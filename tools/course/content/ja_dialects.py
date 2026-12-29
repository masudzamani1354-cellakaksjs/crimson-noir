# Dialect examples for the Persian-speaker side (Japanese course), added 2026-12-29.
# Okinawan: lines copied from the Wikivoyage Okinawan phrasebook (romaji = the page's own; kana as on the page).
# Kansai: a short AI-written dialogue that uses only Kansai forms already sourced in ja_meta.DIALECTS (Wikipedia
# "Kansai dialect") and the Wikivoyage Japanese phrasebook (おおきに); every line is marked ai=True.
WV_OK = 'https://en.wikivoyage.org/wiki/Okinawan_phrasebook (rev. 5096798, CC BY-SA 4.0)'
WV_JA = 'https://en.wikivoyage.org/wiki/Japanese_phrasebook (rev. 5445766, CC BY-SA 4.0)'
WP_KS = 'https://en.wikipedia.org/wiki/Kansai_dialect'
TR = ('مسافر ایرانی', '旅行者{りょこうしゃ}（イラン人{じん}）')
LO = ('اهل محل', '地元{じもと}の人{ひと}')
CL = ('فروشنده', '店員{てんいん}')


def L(who, spk, t, kana, r, m, std, src, ai=False):
    return {'who': who, 'spk': spk, 't': t, 'kana': kana, 'r': r, 'm': m, 'std': std, 'src': src, 'ai': ai}


EXTRA = {
 'okinawa': dict(dialogues=[dict(title='سلام و احوال‌پرسی به زبان اوکیناوایی', note='همه‌ی جمله‌ها عیناً از کتابچه‌ی گفت‌وگوی ویکی‌وویج آمده‌اند (فقط اسم جایگزین شده).', sources=[WV_OK], lines=[
     L('A', LO, 'はいさい。', 'はいさい。', 'haisai.', 'سلام. (مرد می‌گوید)', 'こんにちは 。', WV_OK),
     L('B', TR, 'はいたい。', 'はいたい。', 'haitai.', 'سلام. (زن می‌گوید)', 'こんにちは 。', WV_OK),
     L('A', LO, 'がんじゅーやみせーみ？', 'がんじゅーやみせーみ？', 'ganju yamisemi?', 'حالتان خوب است؟', 'お 元気{げんき} です か 。', WV_OK),
     L('B', TR, 'ちくんやいびーん。', 'ちくんやいびーん。', 'chikun yaibin.', 'خوبم، ممنون.', '元気{げんき} です 、 ありがとう 。', WV_OK),
     L('A', LO, '名前や何やいびーが？', 'なまえや なんやいびーが？', 'namaeya nanyaibīga?', 'اسمتان چیست؟', 'お 名前{なまえ} ^は 何{なん} です か 。', WV_OK),
     L('B', TR, 'はじみてぃやーさい。', 'はじみてぃやーさい。', 'hajimitēyāsai.', 'خوشوقتم.', 'はじめまして 。', WV_OK),
     L('A', LO, 'またやーさい。', 'またやーさい。', 'matayāsai.', 'خدانگهدار.', 'さようなら 。', WV_OK)])], sources=[WV_OK]),
 'kansai': dict(dialogues=[dict(title='خرید در بازار اوساکا (گفت‌وگوی کوتاه)', note='این گفت‌وگو را هوش مصنوعی نوشته، فقط با واژه‌های کانسایی‌ای که منبع دارند (ویکی‌پدیا «Kansai dialect» و کتابچه‌ی ویکی‌وویج). صدای برنامه لهجه را نمی‌تواند تقلید کند.', sources=[WP_KS, WV_JA], lines=[
     L('A', TR, 'これ、なんぼ？', 'これ、なんぼ？', 'kore, nanbo?', 'این چند است؟', 'これ 、 いくら ？', WP_KS, True),
     L('B', CL, '三百円や。', 'さんびゃくえんや。', 'sanbyakuen ya.', 'سیصد ین است.', '三百円{さんびゃくえん} だ 。', WP_KS, True),
     L('A', TR, 'めっちゃ安い！ほんま？', 'めっちゃやすい！ほんま？', 'metcha yasui! honma?', 'خیلی ارزان است! راست می‌گویی؟', 'とても 安{やす}い ！ 本当{ほんとう} ？', WP_KS, True),
     L('B', CL, 'ほんまや。ええもんやで。', 'ほんまや。ええもんやで。', 'honma ya. ē mon ya de.', 'راستش را می‌گویم. جنس خوبی است.', '本当{ほんとう} だ 。 いい もの だ よ 。', WP_KS, True),
     L('A', TR, 'これはあかん、もう買われへん。', 'これはあかん、もうかわれへん。', 'kore wa akan, mō kawarehen.', 'نه دیگر، دیگر نمی‌توانم بخرم (پولم ته کشید).', 'これ ^は だめ だ 、 もう 買{か}えない 。', WP_KS, True),
     L('B', CL, 'おおきに！', 'おおきに！', 'ōkini!', 'خیلی ممنون!', 'ありがとう ！', WV_JA, True)])], sources=[WP_KS, WV_JA]),
}
