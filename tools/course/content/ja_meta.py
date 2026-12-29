# «آموزش صفر تا صد ژاپنی» — levels, optional tracks and the dialect track (Persian-speaker side).
# Levels are "about" JLPT levels (N5…), never official. Dialect forms: ONLY forms written on the cited Wikipedia pages
# (snapshots fetched 2026-12-29); a dialect whose page could not be read or gives no example is described without
# items. Readings: jatok notation, checked against JmdictFurigana (dialect words mostly in kana).

TITLE = 'آموزش صفر تا صد ژاپنی'
INTRO = ('یک دوره‌ی کامل از صفر: صدا و خط، واژه، دستور، گفت‌وگو، شنیدن، خواندن و نوشتن، و زبان واقعی کوچه و خیابان. '
         'هر درس توضیح ساده، مثال، واژه با تصویر و صدا، تمرین‌های گوناگون و آزمون کوتاه دارد. سطح‌ها «حدود» JLPT هستند، نه مدرک رسمی. '
         'برنامه هرگز ادعای «تسلط کامل» نمی‌کند؛ برای مدرک رسمی باید در آزمون JLPT شرکت کنید. صداها ساخته‌شده (سنتز) هستند، نه ضبط گوینده‌ی بومی.')

LEVELS = [
    ('N5', 'مقدماتی (حدود N5)', 'خط و صدا، سلام و معرفی، عدد و ساعت، فعل‌های ⟦ます⟧، صفت، خرید، رفت‌وآمد، بدن و احساسات.', ['c1', 'c2', 'c3', 'c4', 'c5', 'c6']),
    ('N4', 'پیش‌متوسط (حدود N4)', 'شکل ⟦て⟧، گفتار دوستانه، خواستن و توانستن، مقایسه، دلیل، شرط، دادن و گرفتن.', ['c7', 'c8', 'c9']),
    ('N3', 'متوسط (حدود N3)', 'کِیگوی پایه، مجهول و سببی، نظر و حدس، هدف و تغییر، تصمیم و انتظار، تضاد، زمان، نوشتار رسمی.', ['c10', 'c11', 'c12']),
    ('N2', 'پیش‌پیشرفته (حدود N2)', 'واژه‌های رابطه (درباره، نسبت به، از نظرِ)، تضاد رسمی، اجبار، «به محض اینکه»، داوری و احتمال خطر، ایمیل کاری، خبر، حال‌وهوا و پند. سطح N1 در دست ساخت است؛ تا آن موقع درس‌های گرامر N1 آکادمی را ببینید.', ['c13', 'c14', 'c15']),
]

# Optional tracks offered after the main path (spec «ادامه مسیر»): each opens an existing section of the app.
EXTRAS = [
    ('slang', 'زبان کوچه و اینترنت', 'عامیانه، زبان جوان‌ها و اینترنت، فحش‌ها با شدت و منبع', '/slang', 14),
    ('idioms', 'کنایه و ضرب‌المثل', 'کنایه‌ها، ضرب‌المثل‌ها و چهارکانجی‌ها با معادل فارسی', '/proverbs'),
    ('keigo', 'زبان کاری و احترام', 'کِیگو: پنج نوع، فعل‌های ویژه، جمله‌های اداری', '/learn/keigo'),
    ('grammar', 'دستور پیشرفته N5 تا N1', 'نکته‌های دستوری همه‌ی سطح‌ها با مثال و صدا', '/grammar'),
    ('exams', 'آمادگی آزمون (تمرینی، غیررسمی)', 'آزمون‌های مرحله‌ای N5 تا N1 از محتوای برنامه', '/learn/exams'),
    ('culture', 'فرهنگ و آداب', 'پل فرهنگی ایران و ژاپن و دانشنامه', '/learn/culture'),
    ('dialogues', 'گفت‌وگو و داستان', 'دیالوگ‌های چندصدایی و کتابچه‌ی سفر', '/dialogues'),
    ('manga', 'فهم مانگا، انیمه و داستان', 'مترجم مانگا با لحن، القاب و دیالوگ', '/manga'),
    ('songs', 'فهم ترانه و متن واقعی', 'هر جمله یا ترانه را در مترجم ترجمه کنید و با «به درس تبدیل کن» از آن درس بسازید', '/translator'),
    ('laws', 'زبان رسمی و اداری', 'قوانین ژاپن به زبان ساده با واژه‌های رسمی', '/laws'),
    ('dict', 'واژه‌نامه', 'کانجی، خوانش و معنی', '/dictionary'),
]

SOURCES = [
    {'title': 'JMdict / JmdictFurigana (EDRDG, CC BY-SA 4.0; Doublevil)', 'url': 'https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project'},
    {'title': 'Japanese grammar — Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Japanese_grammar'},
    {'title': 'Japanese — Wikibooks', 'url': 'https://en.wikibooks.org/wiki/Japanese'},
    {'title': 'Japanese pitch accent — Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Japanese_pitch_accent'},
    {'title': 'Honorific speech in Japanese — Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Honorific_speech_in_Japanese'},
    {'title': 'Wiktionary (Japanese entries)', 'url': 'https://en.wiktionary.org/wiki/Category:Japanese_language'},
    {'title': 'Pictures: Wikimedia Commons (licence and author per picture)', 'url': 'https://commons.wikimedia.org/'},
]

WP = 'https://en.wikipedia.org/wiki/'

DIALECTS = [
    dict(id='kansai', kind='dialect', title='کانسای (اوساکا)', where='اوساکا، کوبه و منطقه‌ی کانسای',
         about='پرشنونده‌ترین لهجه‌ی ژاپن، به‌خصوص در کمدی. به جای ⟦だ⟧ ⟦や⟧ می‌گوید و منفی را با ⟦へん⟧ می‌سازد.',
         sounds=['منفی: ⟦行{い}かない⟧ ← ⟦行{い}かへん⟧ یا ⟦行{い}かん⟧', 'رابط جمله: ⟦だ⟧ ← ⟦や⟧، ⟦だろう⟧ ← ⟦やろ⟧'],
         polite='در موقعیت رسمی کانسایی‌ها هم بیشتر ⟦です⟧ و ⟦ます⟧ می‌گویند؛ لهجه برای گفت‌وگوی دوستانه است.',
         items=[dict(std='ありがとう', dia='おおきに', m='ممنون', note='«مای‌دو اوکینی» = همیشه ممنون (در مغازه‌ها)', src=WP + 'Kansai_dialect'),
                dict(std='だめ', dia='あかん', m='نه، نمی‌شه، بد است', note='⟦食{た}べたら あかん⟧ = نباید بخوری', src=WP + 'Kansai_dialect'),
                dict(std='違{ちが}う', dia='ちゃう', m='نه، این نیست، غلط است', src=WP + 'Kansai_dialect'),
                dict(std='本当{ほんとう}', dia='ほんま', m='واقعاً، راستی', note='⟦それ ほんま ？⟧ = راست می‌گی؟', src=WP + 'Kansai_dialect'),
                dict(std='ばか', dia='あほ', m='احمق (در کانسای ملایم‌تر از ばか)', src=WP + 'Kansai_dialect'),
                dict(std='いい', dia='ええ', m='خوب', note='⟦かっこ ええ で⟧ = خوش‌تیپ شدی', src=WP + 'Kansai_dialect'),
                dict(std='たくさん', dia='ぎょうさん', m='زیاد', src=WP + 'Kansai_dialect'),
                dict(std='とても', dia='めっちゃ', m='خیلی (بیشتر جوان‌ها)', src=WP + 'Kansai_dialect'),
                dict(std='いくら', dia='なんぼ', m='چند (قیمت)', src=WP + 'Kansai_dialect'),
                dict(std='疲{つか}れる', dia='しんどい', m='خسته، طاقت‌فرسا', note='امروز در همه‌ی ژاپن رایج شده', src=WP + 'Kansai_dialect'),
                dict(std='好{す}き なん だ', dia='好{す}き や ねん', m='دوستت دارم / دوستش دارم', src=WP + 'Kansai_dialect'),
                dict(std='行{い}かない', dia='行{い}かへん', m='نمی‌روم', src=WP + 'Kansai_dialect')],
         sources=[WP + 'Kansai_dialect']),
    dict(id='kyoto', kind='dialect', title='کیوتو', where='شهر کیوتو (بخشی از لهجه‌های کانسای)',
         about='لهجه‌ی نرم و مؤدب کیوتو؛ پسوند ⟦はる⟧ احترامِ ملایم و خودمانی نشان می‌دهد.',
         sounds=['احترام ملایم: فعل + ⟦はる⟧'], polite='⟦はる⟧ برای احترام بدون رسمیت است، حتی درباره‌ی آشناها.',
         items=[dict(std='食{た}べる', dia='食{た}べはる', m='میل می‌کنند (احترام ملایم)', src=WP + 'Kansai_dialect#Kyoto'),
                dict(std='見{み}る', dia='見{み}はる', m='می‌بینند (احترام ملایم)', src=WP + 'Kansai_dialect#Kyoto'),
                dict(std='です', dia='どす', m='است (مؤدبانه‌ی قدیمی کیوتو)', note='امروز بیشتر در زبان گیشاها و سالمندان', src=WP + 'Kansai_dialect')],
         sources=[WP + 'Kansai_dialect']),
    dict(id='hakata', kind='dialect', title='هاکاتا (فوکوئوکا)', where='فوکوئوکا در کیوشو',
         about='لهجه‌ی کیوشو با پایان‌های ⟦ばい⟧ و ⟦たい⟧ و پرسش با ⟦と？⟧.',
         sounds=['پرسش: ⟦の？⟧ ← ⟦と？⟧ با آهنگ بالارونده', 'تأکید: ⟦ばい⟧، ⟦たい⟧'],
         items=[dict(std='帰{かえ}る の ？', dia='帰{かえ}る と ？', m='برمی‌گردی؟', src=WP + 'Hakata_dialect'),
                dict(std='どう', dia='どげん', m='چطور، چه جور', src=WP + 'Hakata_dialect'),
                dict(std='だから', dia='やけん', m='چون، پس', src=WP + 'Hakata_dialect')],
         sources=[WP + 'Hakata_dialect']),
    dict(id='tosa', kind='dialect', title='توسا (کوچی)', where='استان کوچی در شیکوکو',
         about='لهجه‌ی توسا مثل انگلیسی بین «دارم انجام می‌دهم» و «انجام داده‌ام» فرق می‌گذارد.',
         sounds=['در حال انجام: ⟦〜ゆう⟧؛ انجام‌شده: ⟦〜ちゅう⟧', 'احتمال: ⟦だろう⟧ ← ⟦ろー⟧'],
         items=[dict(std='やって いる よ', dia='やりゆう き', m='دارم انجامش می‌دهم', src=WP + 'Tosa_dialect'),
                dict(std='済{す}ませて いる よ', dia='やっちゅう き', m='انجامش داده‌ام', src=WP + 'Tosa_dialect'),
                dict(std='晴{は}れる だろう', dia='晴{は}れる ろー', m='احتمالاً آفتابی می‌شود', src=WP + 'Tosa_dialect'),
                dict(std='高{たか}い だろう', dia='高{たか}い ろー', m='احتمالاً گران است', src=WP + 'Tosa_dialect')],
         sources=[WP + 'Tosa_dialect']),
    dict(id='nagoya', kind='dialect', title='ناگویا', where='ناگویا و استان آیچی',
         about='لهجه‌ی ناگویا مصوت‌های دوتایی را یکی می‌کند و واژه‌های خاص خودش را دارد.',
         items=[dict(std='ばか', dia='たわけ', m='احمق', src=WP + 'Nagoya_dialect'),
                dict(std='自転車{じてんしゃ}', dia='ケッタ', m='دوچرخه', src=WP + 'Nagoya_dialect'),
                dict(std='とても', dia='どえらい', m='خیلی، بی‌اندازه', src=WP + 'Nagoya_dialect'),
                dict(std='怖{こわ}い', dia='おそがい', m='ترسناک', src=WP + 'Nagoya_dialect'),
                dict(std='さっさと', dia='ちゃっと', m='زود، فوراً', src=WP + 'Nagoya_dialect')],
         sources=[WP + 'Nagoya_dialect']),
    dict(id='okinawa', kind='language', title='زبان اوکیناوایی (اوچی‌نا‌گوچی)', where='جزیره‌ی اوکیناوا',
         about='اوکیناوایی لهجه‌ی ژاپنی نیست؛ زبانی جدا از خانواده‌ی ریوکیو است که با ژاپنی خویشاوند است. امروز بیشتر سالمندان آن را روان حرف می‌زنند.',
         items=[dict(std='沖縄{おきなわ} ^へ ようこそ', dia='うちなー んかい めんそーれー', m='به اوکیناوا خوش آمدید', src=WP + 'Okinawan_language')],
         sources=[WP + 'Okinawan_language']),
    dict(id='hiroshima', kind='dialect', title='هیروشیما', where='هیروشیما',
         about='منبع این لهجه هنوز خوانده و بررسی نشده؛ برای همین نمونه‌ای نیامده است (حدس زده نمی‌شود).', items=[], sources=[WP + 'Hiroshima_dialect']),
    dict(id='tohoku', kind='dialect', title='توهوکو', where='شمال شرقی ژاپن',
         about='منبع این لهجه هنوز خوانده و بررسی نشده؛ برای همین نمونه‌ای نیامده است (حدس زده نمی‌شود).', items=[], sources=[WP + 'Tōhoku_dialect']),
]
