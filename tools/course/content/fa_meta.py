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
    ('B2', '中上級{ちゅうじょうきゅう}（B2くらい）', '書{か}き言葉{ことば}と話{はな}し言葉{ことば}の切{き}り替{か}え、アラビア語{ご}式{しき}の複数形{ふくすうけい}、抽象名詞{ちゅうしょうめいし}、新聞{しんぶん}の見出{みだ}しとラジオ、ていねいな頼{たの}み方{かた}、議論{ぎろん}、ことわざ、サアディーの詩{し}、かたい文体{ぶんたい}、過去{かこ}の仮定{かてい}、仕事{しごと}の会話{かいわ}。', ['c13', 'c14', 'c15']),
    ('C1', '上級{じょうきゅう}（C1くらい）', 'かたい文章{ぶんしょう}のつなぎ方{かた}（譲歩{じょうほ}・対{つい}になる言葉{ことば}・過去分詞{かこぶんし}の文{ぶん}・⟪مگر|magar⟫・⟪بس که|bas ke⟫）、論文{ろんぶん}と公式{こうしき}の手紙{てがみ}の言{い}い回{まわ}し、願{ねが}いと心配{しんぱい}、速{はや}い話{はな}し言葉{ことば}、皮肉{ひにく}、上級{じょうきゅう}のタアーロフ、慣用的{かんようてき}な複合動詞{ふくごうどうし}、反対意見{はんたいいけん}の言{い}い方{かた}、話{はなし}の流{なが}れを作{つく}る言葉{ことば}。', ['c16', 'c17', 'c18']),
    ('C2', '最上級{さいじょうきゅう}（C2くらい）', '古典{こてん}の詩{し}（ハーフェズ・フェルドウスィー・ルーミー）と古典{こてん}の文法{ぶんぽう}、法律{ほうりつ}と学術{がくじゅつ}の文体{ぶんたい}、演説{えんぜつ}、アラビア語{ご}の動詞{どうし}の型{かた}、掛詞{かけことば}、映画{えいが}の速{はや}い会話{かいわ}、社説{しゃせつ}、話{はな}し言葉{ことば}の強調{きょうちょう}。', ['c19', 'c20', 'c21']),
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
FI = 'https://fa.wikipedia.org/wiki/لهجه_اصفهانی (rev. 44714231)'
FY = 'https://fa.wikipedia.org/wiki/لهجه_یزدی (rev. 45137195)'
FS = 'https://fa.wikipedia.org/wiki/لهجه_شیرازی (rev. 41361370)'
FM = 'https://fa.wikipedia.org/wiki/گویش_مشهدی (rev. 45258661)'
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
    dict(id='isfahani', kind='dialect', title='エスファハーンの方言{ほうげん}', where='エスファハーン市{し}とその周辺{しゅうへん}',
         about='メロディーのような独特{どくとく}の抑揚{よくよう}で知{し}られる方言{ほうげん}です。若{わか}い世代{せだい}では特徴{とくちょう}が弱{よわ}くなっています。例{れい}はペルシア語{ご}版{ばん}ウィキペディア「エスファハーン方言{ほうげん}」の表{ひょう}から取{と}りました（ラテン文字{もじ}は表{ひょう}の発音{はつおん}記号{きごう}を簡単{かんたん}にしたもの。記号{きごう}がない語{ご}は書{か}いていません）。',
         sounds=['a が e に：⟪پدر|pedar⟫ → peder', 'o が u に：⟪کجا|kojā⟫ → kujja', '「〜です」⟪است|ast⟫ が -es に：⟪خورده است|khorde ast⟫ → khordes', 'エザーフェが -i になることがある：⟪درِ باغ|dar-e bāgh⟫ → dar-i bāgh'],
         polite='地元{じもと}の人{ひと}どうしの会話{かいわ}で使{つか}います。テレビやていねいな場面{ばめん}では標準語{ひょうじゅんご}が多{おお}いです。',
         items=[dict(std='پدر', std_l='pedar', dia='پِدِر', dia_l='peder', m='父{ちち}', note='発音{はつおん}記号{きごう} pədər', src=FI, dia_l_src=True),
                dict(std='گنبد', std_l='gonbad', dia='گُمبِز', dia_l='gombez', m='ドーム（丸屋根{まるやね}）', note='発音{はつおん}記号{きごう} gombəz', src=FI, dia_l_src=True),
                dict(std='نمک', std_l='namak', dia='نِمِک', dia_l='nemek', m='塩{しお}', note='発音{はつおん}記号{きごう} nəmək', src=FI, dia_l_src=True),
                dict(std='دکان', std_l='dokkān', dia='دکون', dia_l='dokkun', m='店{みせ}', note='発音{はつおん}記号{きごう} dokku:n', src=FI, dia_l_src=True),
                dict(std='کجا', std_l='kojā', dia='کوجا', dia_l='kujja', m='どこ', note='発音{はつおん}記号{きごう} ku:dʒʒa', src=FI, dia_l_src=True),
                dict(std='مغازه', std_l='maghāze', dia='مُغازه', dia_l='moghaze', m='店{みせ}、商店{しょうてん}', note='発音{はつおん}記号{きごう} moqaze', src=FI, dia_l_src=True),
                dict(std='خورده است', std_l='khorde ast', dia='خوردِس', dia_l='khordes', m='食{た}べた（食{た}べてしまった）', note='発音{はつおん}記号{きごう} xordəs', src=FI, dia_l_src=True),
                dict(std='چه خبر است؟', std_l='che khabar ast?', dia='چه خَبِرِس؟', dia_l='che khaberes?', m='どうしたの？・何{なに}かあった？', note='発音{はつおん}記号{きごう} tʃe xæberəs', src=FI, dia_l_src=True),
                dict(std='رفته‌ای', std_l="rafte'i", dia='رفتِیْ', dia_l='raftey', m='（きみは）行{い}ったことがある・行{い}ってしまった', note='発音{はつおん}記号{きごう} ræftey', src=FI, dia_l_src=True),
                dict(std='درِ باغ', std_l='dar-e bāgh', dia='دری باغ', dia_l='dar-i bagh', m='庭{にわ}の門{もん}', note='発音{はつおん}記号{きごう} dær-i: baq', src=FI, dia_l_src=True),
                dict(std='بخوان', std_l='bekhān', dia='بوخون', dia_l=None, m='読{よ}んで（命令{めいれい}）', note='命令形{めいれいけい}の be- が bu- になる', src=FI),
                dict(std='بچه‌ها', std_l='bachchehā', dia='بِچا', dia_l=None, m='子{こ}どもたち', note='複数{ふくすう}の -hā が -ā になる', src=FI)],
         sources=[FI]),
    dict(id='shirazi', kind='dialect', title='シーラーズの方言{ほうげん}', where='シーラーズ（ファールス州{しゅう}）',
         about='言葉{ことば}をなるべく短{みじか}く、やわらかく言{い}う方言{ほうげん}です。例{れい}はペルシア語{ご}版{ばん}ウィキペディア「シーラーズ方言{ほうげん}」に書{か}かれた語{ご}だけです（ラテン文字{もじ}の記録{きろく}がないので、方言{ほうげん}の読{よ}み方{かた}は書{か}いていません）。',
         sounds=['語末{ごまつ}の ā が o に：⟪بالا|bālā⟫ → بالو', '「その〜」（特定{とくてい}のもの）は語末{ごまつ}に -u：⟪کتاب|ketāb⟫ → کتابو', '-st の t が落{お}ちる：⟪دست|dast⟫ → دس'],
         polite='地元{じもと}の家族{かぞく}や友{とも}だちとの会話{かいわ}で使{つか}います。',
         items=[dict(std='بالا', std_l='bālā', dia='بالو', dia_l=None, m='上{うえ}', note='語末{ごまつ}の ā が o になる', src=FS),
                dict(std='بابا', std_l='bābā', dia='بابو', dia_l=None, m='お父{とう}さん', note='語末{ごまつ}の ā が o になる', src=FS),
                dict(std='کتاب', std_l='ketāb', dia='کتابو', dia_l=None, m='その本{ほん}', note='-u で「その」の意味{いみ}になる（場所{ばしょ}の名前{なまえ}にはつけない）', src=FS),
                dict(std='دست', std_l='dast', dia='دس', dia_l=None, m='手{て}', src=FS),
                dict(std='ماست', std_l='māst', dia='ماس', dia_l=None, m='ヨーグルト', src=FS),
                dict(std='دسته', std_l='daste', dia='دسّه', dia_l=None, m='取{と}っ手{て}、たば', src=FS),
                dict(std='صبح', std_l='sobh', dia='صُب', dia_l=None, m='朝{あさ}', src=FS),
                dict(std='هنوز', std_l='hanuz', dia='هنو', dia_l=None, m='まだ', src=FS),
                dict(std='زعفران', std_l="za'farān", dia='زفرون', dia_l=None, m='サフラン', src=FS),
                dict(std='شنبه', std_l='shanbe', dia='شمبد', dia_l=None, m='土曜日{どようび}', src=FS),
                dict(std='قفل', std_l='ghofl', dia='قلف', dia_l=None, m='錠前{じょうまえ}', note='音{おと}の順番{じゅんばん}が入{い}れかわる', src=FS)],
         sources=[FS]),
    dict(id='mashhadi', kind='dialect', title='マシュハドの方言{ほうげん}', where='マシュハド（ラザヴィー・ホラーサーン州{しゅう}）',
         about='ホラーサーン地方{ちほう}の中心{ちゅうしん}都市{とし}の話{はな}し言葉{ことば}です。例{れい}はペルシア語{ご}版{ばん}ウィキペディア「マシュハド方言{ほうげん}」の語彙{ごい}リストとあいさつの表{ひょう}から取{と}りました（ラテン文字{もじ}は表{ひょう}にあるものだけ）。',
         polite='地元{じもと}の家族{かぞく}や友{とも}だちとの会話{かいわ}で使{つか}います。',
         items=[dict(std='خوب هستید؟', std_l='khub hastid?', dia='خوبن؟', dia_l='khooben?', m='お元気{げんき}ですか', src=FM, dia_l_src=True),
                dict(std='حالتان خوب است؟', std_l='hāletān khub ast?', dia='حالتان خوبه؟', dia_l='haltan khoobe?', m='お元気{げんき}ですか（調子{ちょうし}はいいですか）', src=FM, dia_l_src=True),
                dict(std='خوش می‌گذرد؟', std_l='khosh migozarad?', dia='خوش مِگذِره؟', dia_l='khosh megzere?', m='楽{たの}しんでいますか', src=FM, dia_l_src=True),
                dict(std='برادر', std_l='barādar', dia='بِرار', dia_l=None, m='兄弟{きょうだい}', src=FM),
                dict(std='پشت بام', std_l='posht-e bām', dia='بوم', dia_l=None, m='屋上{おくじょう}、屋根{やね}の上{うえ}', src=FM),
                dict(std='کنار', std_l='kenār', dia='بیخ', dia_l=None, m='そば、わき', src=FM),
                dict(std='دهان', std_l='dahān', dia='پوز', dia_l=None, m='口{くち}', src=FM),
                dict(std='دیوار', std_l='divār', dia='تیفال', dia_l=None, m='かべ', src=FM),
                dict(std='کمربند', std_l='kamarband', dia='تسمه', dia_l=None, m='ベルト', src=FM),
                dict(std='بیل', std_l='bil', dia='بِل', dia_l=None, m='シャベル', src=FM)],
         sources=[FM]),
    dict(id='yazdi', kind='dialect', title='ヤズドの方言{ほうげん}', where='ヤズド州{しゅう}（ヤズド・タフト・メイボド・アルダカーンなど）',
         about='アラビア語{ご}の影響{えいきょう}が少{すく}なく、古{ふる}い語{ご}が残{のこ}っている方言{ほうげん}です。例{れい}はペルシア語{ご}版{ばん}ウィキペディア「ヤズド方言{ほうげん}」の語彙表{ごいひょう}から取{と}りました（ラテン文字{もじ}は表{ひょう}の書{か}き方{かた}のまま。ゾロアスター教徒{きょうと}の言葉{ことば}は別{べつ}の言語{げんご}です）。',
         polite='地元{じもと}の家族{かぞく}や友{とも}だちとの会話{かいわ}で使{つか}います。',
         items=[dict(std='قند', std_l='ghand', dia='قن', dia_l='Ghan', m='角砂糖{かくざとう}', src=FY, dia_l_src=True),
                dict(std='شام', std_l='shām', dia='شوم', dia_l='Shom', m='夕食{ゆうしょく}', src=FY, dia_l_src=True),
                dict(std='دیگر', std_l='digar', dia='دیه', dia_l='Dya', m='ほかの、もう', src=FY, dia_l_src=True),
                dict(std='بجنب', std_l='bejonb', dia='بِجُم', dia_l='Bejum', m='急{いそ}いで・動{うご}いて（命令{めいれい}）', src=FY, dia_l_src=True),
                dict(std='کنار', std_l='kenār', dia='کَش', dia_l='Kash', m='そば、わき', src=FY, dia_l_src=True),
                dict(std='استخر', std_l='estakhr', dia='اِسَخ', dia_l='Esakh', m='プール、池{いけ}', src=FY, dia_l_src=True),
                dict(std='بزغاله', std_l='bozghāle', dia='کَهره', dia_l='Kahrae', m='子{こ}ヤギ', src=FY, dia_l_src=True),
                dict(std='خوب', std_l='khub', dia='خَش', dia_l=None, m='よい', note='⟪خوش|khosh⟫ から変{か}わった形{かたち}', src=FY)],
         sources=[FY]),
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
