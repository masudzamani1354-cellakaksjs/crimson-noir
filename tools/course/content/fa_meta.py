# 「ゼロから学ぶペルシア語」 — levels, optional tracks and the dialect track (Japanese-speaker side).
# Levels are "about" CEFR levels (A1…), never official. Dialect forms: ONLY forms written in a recorded source —
# Wikipedia "Tehrani accent" (sound changes with examples) and fa.wikiquote «ضرب‌المثل‌های خراسانی» (dialect proverb +
# standard Persian paraphrase + meaning; snapshot data/slang/sources/fa_wikiquote_kh.json). Dialect spellings keep the
# source's letters; their Latin readings are NOT given (no recorded reading; never guessed) — only the standard line
# has a checked Latin reading. The fa.wikiquote Isfahani page has proverbs without paraphrase or meaning, so none is
# used (count 0). Tehrani dialect readings are copied from the page's IPA examples (dia_l_src=True), so they are
# not run through the spelling checker (a Tehrani [i] is not written). Shirazi, Yazdi, Kermani: no source read yet (count 0). Related languages are described as separate
# languages (Wikipedia), without lessons yet.

TITLE = 'ゼロから学{まな}ぶペルシア語{ご}'
INTRO = ('文字{もじ}と音{おと}から、あいさつ、文法{ぶんぽう}、会話{かいわ}、聞{き}く・読{よ}む・書{か}く練習{れんしゅう}、そして本当{ほんとう}の話{はな}し言葉{ことば}まで、ゼロから学{まな}ぶコースです。'
         '日本語{にほんご}を話{はな}す人{ひと}のために作{つく}りました（日本語{にほんご}コースの翻訳{ほんやく}ではありません）。レベルは「だいたい」の目安{めやす}で、公式{こうしき}の資格{しかく}ではありません。'
         '「完全{かんぜん}にできるようになった」とは言{い}いません。声{こえ}は合成音声{ごうせいおんせい}で、ネイティブの録音{ろくおん}ではありません。')

LEVELS = [
    ('A1', '入門{にゅうもん}（A1くらい）', '文字{もじ}と音{おと}、あいさつ、数{かず}と時間{じかん}、動詞{どうし}のいまと過去{かこ}、エザーフェ、買{か}い物{もの}、体{からだ}と気持{きも}ち。', ['c1', 'c2', 'c3', 'c4', 'c5', 'c6']),
    ('A2', '初級{しょきゅう}（A2くらい）', 'テヘランの話{はな}し言葉{ことば}、タアーロフ、過去進行形{かこしんこうけい}と現在完了{げんざいかんりょう}、「したい・できる」、理由{りゆう}と条件{じょうけん}。', ['c7', 'c8', 'c9']),
    ('B1', '中級{ちゅうきゅう}（B1くらい）', '受{う}け身{み}、関係節{かんけいせつ}、意見{いけん}、新聞{しんぶん}の書{か}き言葉{ことば}、義務{ぎむ}と推量{すいりょう}、過去完了{かこかんりょう}、未来形{みらいけい}、仮定{かてい}、間接話法{かんせつわほう}、時{とき}・譲歩{じょうほ}・目的{もくてき}、使役{しえき}、メール・電話{でんわ}・役所{やくしょ}、複合動詞{ふくごうどうし}。', ['c10', 'c11', 'c12']),
    ('B2', '中上級{ちゅうじょうきゅう}（B2くらい）', '書{か}き言葉{ことば}と話{はな}し言葉{ことば}の切{き}り替{か}え、アラビア語{ご}式{しき}の複数形{ふくすうけい}、抽象名詞{ちゅうしょうめいし}、新聞{しんぶん}の見出{みだ}しとラジオ、ていねいな頼{たの}み方{かた}、議論{ぎろん}、ことわざ、サアディーの詩{し}、かたい文体{ぶんたい}、過去{かこ}の仮定{かてい}、仕事{しごと}の会話{かいわ}。C1は作成中{さくせいちゅう}です。', ['c13', 'c14', 'c15']),
]

EXTRAS = [
    ('slang', 'くだけた言葉{ことば}とネット', 'スラング・若者言葉{わかものことば}・悪口{わるくち}（強{つよ}さと出典{しゅってん}つき）', '/slang', 14),
    ('idioms', '慣用句{かんようく}とことわざ', 'ペルシア語{ご}の慣用句{かんようく}・ことわざと、近{ちか}い日本語{にほんご}', '/proverbs'),
    ('kinaye', '比喩{ひゆ}の言{い}い方{かた}', '言葉{ことば}どおりの意味{いみ}と本当{ほんとう}の意味{いみ}', '/kinaye'),
    ('taarof', 'ていねいな言葉{ことば}・仕事{しごと}の言葉{ことば}', 'ショマー／トー、タアーロフ、場面{ばめん}の練習{れんしゅう}', '/ja/learn/taarof'),
    ('grammar', '文法{ぶんぽう}をもっと', '初級{しょきゅう}・中級{ちゅうきゅう}・上級{じょうきゅう}の文法{ぶんぽう}と練習問題{れんしゅうもんだい}', '/ja/learn/grammar'),
    ('exams', 'テスト対策{たいさく}（練習用{れんしゅうよう}・非公式{ひこうしき}）', 'レベル別{べつ}の練習{れんしゅう}テスト', '/ja/learn/exams'),
    ('culture', '文化{ぶんか}とマナー', 'イランと日本{にほん}の文化{ぶんか}、イラン百科{ひゃっか}', '/ja/learn/culture'),
    ('dialogues', '会話{かいわ}と旅行{りょこう}', 'イランでよくある場面{ばめん}の会話{かいわ}と旅行{りょこう}フレーズ', '/ja/learn/dialogues'),
    ('songs', '歌{うた}・映画{えいが}・本当{ほんとう}の文{ぶん}', '翻訳{ほんやく}した文{ぶん}を「レッスンにする」で練習{れんしゅう}に変{か}えられます', '/translator'),
    ('laws', '公式{こうしき}な言葉{ことば}', 'イランの法律{ほうりつ}をやさしく', '/ja/laws'),
    ('dict', 'ペルシア語{ご}の辞典{じてん}', 'ペルシア語{ご}から日本語{にほんご}の意味{いみ}をさがす', '/ja/fa-dict'),
]

SOURCES = [
    {'title': 'Persian grammar — Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Persian_grammar'},
    {'title': 'Persian alphabet — Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Persian_alphabet'},
    {'title': 'Ezāfe — Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Ezafe'},
    {'title': 'Tehrani accent — Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Tehrani_accent'},
    {'title': 'Taarof — Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Taarof'},
    {'title': 'Persian — Wikibooks', 'url': 'https://en.wikibooks.org/wiki/Persian'},
    {'title': 'Wiktionary (Persian entries)', 'url': 'https://en.wiktionary.org/wiki/Category:Persian_language'},
    {'title': 'JmdictFurigana (readings of the Japanese text; Doublevil, CC BY-SA 4.0)', 'url': 'https://github.com/Doublevil/JmdictFurigana'},
    {'title': 'Pictures: Wikimedia Commons (licence and author per picture)', 'url': 'https://commons.wikimedia.org/'},
]

WP = 'https://en.wikipedia.org/wiki/'
KH = 'https://fa.wikiquote.org/wiki/ضرب‌المثل‌های_خراسانی'

DIALECTS = [
    dict(id='tehrani', kind='dialect', title='テヘランの話{はな}し言葉{ことば}', where='テヘラン（テレビや映画{えいが}の会話{かいわ}もほぼこれ）',
         about='いちばんよく聞{き}く口語{こうご}です。このコースのA2で学{まな}ぶ話{はな}し言葉{ことば}はテヘランのものです。',
         sounds=['ān → un：⟪بادام|bādām⟫ → bādum', 'st → ss：⟪دسته|daste⟫ → dasse', 'e → i：⟪جگر|jegar⟫ → jigar', '-ad → -e：⟪می‌خورد|mikhorad⟫ → mikhore'],
         polite='ていねいな場面{ばめん}でも話{はな}し言葉{ことば}を使{つか}います。書{か}くときは書{か}き言葉{ことば}にもどします。',
         items=[dict(std='بادام', std_l='bādām', dia='بادوم', dia_l='bādum', m='アーモンド', note='ān が un になる', src=WP + 'Tehrani_accent', dia_l_src=True),
                dict(std='دسته', std_l='daste', dia='دسّه', dia_l='dasse', m='束{たば}、グループ', note='st が ss になる', src=WP + 'Tehrani_accent', dia_l_src=True),
                dict(std='پسته', std_l='peste', dia='پسّه', dia_l='pesse', m='ピスタチオ', note='st が ss になる', src=WP + 'Tehrani_accent', dia_l_src=True),
                dict(std='جگر', std_l='jegar', dia='جگر', dia_l='jigar', m='肝臓{かんぞう}、レバー', note='つづりは同{おな}じで、e が i に聞{き}こえる', src=WP + 'Tehrani_accent', dia_l_src=True),
                dict(std='شکار', std_l='shekār', dia='شکار', dia_l='shikār', m='狩{か}り', note='e が i に聞{き}こえる', src=WP + 'Tehrani_accent', dia_l_src=True),
                dict(std='کشمش', std_l='keshmesh', dia='کشمش', dia_l='kishmish', m='干{ほ}しぶどう', note='e が i に聞{き}こえる', src=WP + 'Tehrani_accent', dia_l_src=True),
                dict(std='می‌خورد', std_l='mikhorad', dia='می‌خوره', dia_l='mikhore', m='（彼{かれ}は）食{た}べる', note='3人称{にんしょう}の -ad が -e', src=WP + 'Tehrani_accent', dia_l_src=True),
                dict(std='برو', std_l='borow', dia='برو', dia_l='boro', m='行{い}って', note='ow が長{なが}い o になる', src=WP + 'Tehrani_accent', dia_l_src=True)],
         sources=[WP + 'Tehrani_accent']),
    dict(id='khorasani', kind='dialect', title='ホラーサーンの方言{ほうげん}（マシュハドのある地方{ちほう}）', where='イラン北東部{ほくとうぶ}のホラーサーン地方{ちほう}',
         about='ホラーサーン地方{ちほう}のことわざを、出典{しゅってん}にある書{か}き言葉{ことば}の言{い}いかえといっしょに紹介{しょうかい}します。方言{ほうげん}の読{よ}み方{かた}は記録{きろく}がないので書{か}いていません（推測{すいそく}しません）。',
         polite='地元{じもと}の家族{かぞく}や友{とも}だちとの会話{かいわ}で使{つか}われます。',
         items=[dict(std='خدا سرما را به اندازهٔ پوشاک می‌دهد.', std_l='khodā sarmā rā be andāze-ye pushāk midahad.', dia='خدا سِرمار دِ خاردِه پوشاک وَمِدَه', dia_l=None,
                     m='神{かみ}さまは着{き}る物{もの}に合{あ}わせて寒{さむ}さをくださる（人{ひと}は耐{た}えられる分{ぶん}だけの苦労{くろう}をあたえられる）', src=KH),
                dict(std='اگر شامی بود، اول شب می‌بود.', std_l='agar shāmi bud, avval-e shab mibud.', dia='اگه شوومه مِبو اول نماشُم مِبو', dia_l=None,
                     m='夕食{ゆうしょく}が出{で}るなら、夜{よる}のはじめに出{で}ていたはずだ（してくれる気{き}があるなら、最初{さいしょ}にしてくれたはず）', src=KH),
                dict(std='نان گندم شکم فولادی می‌خواهد.', std_l='nān-e gandom shekam-e fuladi mikhāhad.', dia='نون گندم شکم فولادی مَیَه', dia_l=None,
                     m='小麦{こむぎ}のパンには鉄{てつ}の胃袋{いぶくろ}がいる（大変{たいへん}な仕事{しごと}はだれにでもできるわけではない）', src=KH),
                dict(std='نه خورده‌ایم و نه برده‌ایم، اما ما را درد کمر گرفته است.', std_l="na khorde'im va na borde'im, ammā mā rā dard-e kamar gerefte ast.", dia='نه خوردَه نِه بُردَه مار بِگرفتَه درد گُردَه', dia_l=None,
                     m='食{た}べてもいないし持{も}って行{い}ってもいないのに、腰{こし}が痛{いた}くなった（何{なに}もしていないのに疑{うたが}われる）', src=KH)],
         sources=[KH]),
    dict(id='isfahani', kind='dialect', title='エスファハーンの方言{ほうげん}', where='エスファハーン',
         about='出典{しゅってん}（fa.wikiquote のエスファハーンのことわざ）には意味{いみ}や言{い}いかえが書{か}かれていないため、まだ例{れい}を入{い}れていません。推測{すいそく}で作{つく}った例{れい}は入{い}れません。', items=[],
         sources=['https://fa.wikiquote.org/wiki/ضرب‌المثل‌های_اصفهانی']),
    dict(id='shirazi', kind='dialect', title='シーラーズの方言{ほうげん}', where='シーラーズ', about='確{たし}かな出典{しゅってん}をまだ読{よ}んでいないため、例{れい}はありません（推測{すいそく}しません）。', items=[], sources=[]),
    dict(id='yazdi', kind='dialect', title='ヤズドの方言{ほうげん}', where='ヤズド', about='確{たし}かな出典{しゅってん}をまだ読{よ}んでいないため、例{れい}はありません（推測{すいそく}しません）。', items=[], sources=[]),
    dict(id='kermani', kind='dialect', title='ケルマーンの方言{ほうげん}', where='ケルマーン', about='確{たし}かな出典{しゅってん}をまだ読{よ}んでいないため、例{れい}はありません（推測{すいそく}しません）。', items=[], sources=[]),
    dict(id='gilaki', kind='language', title='ギラキ語{ご}', where='カスピ海{かい}沿岸{えんがん}のギーラーン州{しゅう}',
         about='ペルシア語{ご}の方言{ほうげん}ではなく、別{べつ}の言語{げんご}です（北西{ほくせい}イラン語群{ごぐん}のカスピ海{かい}グループ）。レッスンは作成中{さくせいちゅう}です。', items=[], sources=[WP + 'Gilaki_language']),
    dict(id='mazandarani', kind='language', title='マーザンダラーン語{ご}', where='カスピ海{かい}沿岸{えんがん}のマーザンダラーン州{しゅう}',
         about='ギラキ語{ご}と近{ちか}い、別{べつ}の言語{げんご}です（カスピ海{かい}グループ）。レッスンは作成中{さくせいちゅう}です。', items=[], sources=[WP + 'Mazanderani_language']),
    dict(id='azerbaijani', kind='language', title='アゼルバイジャン語{ご}（トルコ系{けい}）', where='イラン北西部{ほくせいぶ}（タブリーズなど）とテヘランにも多{おお}くの話者{わしゃ}',
         about='トルコ語{ご}の仲間{なかま}（テュルク諸語{しょご}）で、ペルシア語{ご}とは系統{けいとう}がまったくちがう言語{げんご}です。レッスンは作成中{さくせいちゅう}です。', items=[], sources=[WP + 'Azerbaijani_language']),
    dict(id='kurdish', kind='language', title='クルド語{ご}', where='イラン西部{せいぶ}（クルディスタン州{しゅう}など）',
         about='ペルシア語{ご}と同{おな}じイラン語派{ごは}ですが、別{べつ}の言語{げんご}です。いくつかの大{おお}きな方言{ほうげん}に分{わ}かれます。レッスンは作成中{さくせいちゅう}です。', items=[], sources=[WP + 'Kurdish_language']),
    dict(id='luri', kind='language', title='ロル語{ご}', where='ザグロス山脈{さんみゃく}（ロレスターン州{しゅう}など）',
         about='南西{なんせい}イラン語群{ごぐん}に属{ぞく}する、ペルシア語{ご}と近{ちか}い別{べつ}の言語{げんご}です。レッスンは作成中{さくせいちゅう}です。', items=[], sources=[WP + 'Luri_language']),
]
