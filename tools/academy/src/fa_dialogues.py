# Persian dialogues for Japanese speakers (Japanese-speaker side, /ja/learn/dialogues; twin of the Persian side's
# 会話劇). Short everyday scenes in Iran, as people in Tehran speak (話し言葉, colloquial spelling), written for the
# app and checked against the references in fa_phrases.SOURCES (same Latin style and build checks as fa_phrases.py).
# Every speaker is an adult (age rule). Audio: the app's Persian voices (Edge Dilara/Farid online, Piper offline),
# a woman's line with a female voice and a man's line with a male voice where the chosen engine has one.
# Scene: dict(id, title (ja, readings in {}), icon, cast {key: (gender 'f'/'m', role_ja)}, lines [(key, fa, latin, ja)],
#             note (ja, optional)).

D = []

D.append(dict(id='taxi', title='タクシーに乗{の}る', icon='🚕',
  cast={'a': ('f', '旅行者{りょこうしゃ}'), 'b': ('m', '運転手{うんてんしゅ}')},
  lines=[
    ('a', 'سلام آقا، دربست تا میدون ونک چند می‌شه؟', 'salām āghā, darbast tā meydun-e vanak chand mishe?', 'こんにちは。貸{か}し切{き}りでヴァナク広場{ひろば}までいくらですか？'),
    ('b', 'سلام خانم، صد و پنجاه تومن.', 'salām khānom, sad o panjāh toman.', 'こんにちは。15万トマンです。'),
    ('a', 'یه کم گرونه. صد و بیست چطوره؟', 'ye kam gerune. sad o bist chetore?', 'ちょっと高いですね。12万はどうですか？'),
    ('b', 'باشه، بفرمایید سوار شید.', 'bāshe, befarmāyid savār shid.', 'いいですよ。どうぞ乗ってください。'),
    ('a', 'ممنون. لطفاً کولر رو روشن کنید.', 'mamnun. lotfan kuler ro roshan konid.', 'ありがとう。エアコンをつけてください。'),
    ('b', 'چشم. اهل کجایید؟', 'cheshm. ahl-e kojāyid?', 'わかりました。どちらの方{かた}ですか？'),
    ('a', 'ژاپنی‌ام.', 'zhāponiam.', '日本人です。'),
  ],
  note='「チェシム」（直訳{ちょくやく}：目）は「かしこまりました」。ていねいに引き受けるときの言葉です。値段{ねだん}の「150」は話し言葉で「15万トマン」の意味{いみ}です（千{せん}を省{はぶ}きます）。'))

D.append(dict(id='bakery', title='パン屋{や}で', icon='🫓',
  cast={'a': ('m', '旅行者'), 'b': ('m', 'パン屋')},
  lines=[
    ('a', 'سلام، دو تا نون سنگک می‌خوام.', 'salām, do tā nun-e sangak mikhām.', 'こんにちは、サンギャク（石で焼{や}くパン）を2枚ください。'),
    ('b', 'کنجد داشته باشه یا ساده؟', 'konjed dāshte bāshe yā sāde?', 'ごまつき、それともふつうの？'),
    ('a', 'کنجدی، لطفاً. چند می‌شه؟', 'konjedi, lotfan. chand mishe?', 'ごまつきでお願いします。いくらですか？'),
    ('b', 'بیست تومن.', 'bist toman.', '2万トマンです。'),
    ('a', 'بفرمایید. مرسی.', 'befarmāyid. mersi.', 'どうぞ。ありがとう。'),
    ('b', 'نوش جان!', 'nush-e jān!', 'めしあがれ！'),
  ]))

D.append(dict(id='bazaar', title='バザールで値段{ねだん}の交渉{こうしょう}', icon='🧶',
  cast={'a': ('f', '旅行者'), 'b': ('m', '店{みせ}の人')},
  lines=[
    ('a', 'ببخشید، این روسری چنده؟', 'bebakhshid, in rusari chande?', 'すみません、このスカーフはいくらですか？'),
    ('b', 'قابل شما رو نداره.', 'ghābel-e shomā ro nadāre.', 'あなたからお代{だい}はいただけません。'),
    ('a', 'خواهش می‌کنم، قیمتش چنده؟', 'khāhesh mikonam, gheymatesh chande?', 'いえいえ、おいくらですか？'),
    ('b', 'چهارصد تومن.', 'chahārsad toman.', '40万トマンです。'),
    ('a', 'خیلی گرونه! سیصد می‌دید؟', 'kheyli gerune! sisad midid?', '高すぎます！30万になりませんか？'),
    ('b', 'نه خانم، جنسش ابریشمه. سیصد و پنجاه.', 'na khānom, jensesh abrishame. sisad o panjāh.', 'いいえ、これは絹{きぬ}ですよ。35万。'),
    ('a', 'باشه، برمی‌دارم.', 'bāshe, barmidāram.', 'わかりました、買います。'),
  ],
  note='「ガーベレ・ショマー・ロー・ナダーレ」はタアーロフ（ていねいなことわり）で、本当にただではありません。もう一度値段をきくのがふつうです。'))

D.append(dict(id='hotel', title='ホテルのチェックイン', icon='🏨',
  cast={'a': ('m', '旅行者'), 'b': ('f', 'フロントの人')},
  lines=[
    ('b', 'سلام، خوش اومدید. بفرمایید.', 'salām, khosh umadid. befarmāyid.', 'こんにちは、ようこそ。どうぞ。'),
    ('a', 'سلام. یه اتاق به اسم ساتو رزرو کردم.', 'salām. ye otāgh be esm-e sāto rezerv kardam.', 'こんにちは。佐藤{さとう}の名前で部屋{へや}を予約{よやく}しました。'),
    ('b', 'بله، دو شب. پاسپورتتون رو لطف می‌کنید؟', 'bale, do shab. pāsportetun ro lotf mikonid?', 'はい、2泊{はく}ですね。パスポートをお願いできますか？'),
    ('a', 'بفرمایید. صبحونه ساعت چنده؟', "befarmāyid. sobhune sā'at-e chande?", 'どうぞ。朝ごはんは何時ですか？'),
    ('b', 'از هفت تا ده، طبقه‌ی همکف.', 'az haft tā dah, tabaghe-ye hamkaf.', '7時から10時まで、1階です。'),
    ('a', 'رمز وای‌فای چیه؟', 'ramz-e vāyfāy chiye?', 'Wi-Fiのパスワードは？'),
    ('b', 'روی کارت کلید نوشته. اتاقتون سیصد و دوئه.', 'ru-ye kārt-e kelid neveshte. otāghetun sisad o doe.', 'カードキーに書いてあります。お部屋は302号室{ごうしつ}です。'),
  ]))

D.append(dict(id='restaurant', title='レストランで注文{ちゅうもん}', icon='🍢',
  cast={'a': ('f', '旅行者'), 'b': ('m', '店員{てんいん}')},
  lines=[
    ('b', 'خوش اومدید. چی میل دارید؟', 'khosh umadid. chi meyl dārid?', 'いらっしゃいませ。何になさいますか？'),
    ('a', 'یه جوجه‌کباب با برنج، لطفاً.', 'ye jujekabāb bā berenj, lotfan.', 'とり肉{にく}のケバブとごはんをお願いします。'),
    ('b', 'نوشیدنی چی؟', 'nushidani chi?', 'お飲{の}み物{もの}は？'),
    ('a', 'یه دوغ. تند که نیست؟', 'ye dugh. tond ke nist?', 'ドゥーグを。からくないですよね？'),
    ('b', 'نه، اصلاً تند نیست.', 'na, aslan tond nist.', 'いいえ、ぜんぜんからくありません。'),
    ('a', 'خیلی خوشمزه بود. صورت‌حساب رو بیارید، لطفاً.', 'kheyli khoshmaze bud. surathesāb ro biyārid, lotfan.', 'とてもおいしかったです。お会計{かいけい}をお願いします。'),
    ('b', 'قابلی نداره، نود تومن می‌شه.', 'ghābeli nadāre, navad toman mishe.', 'たいしたものではありません。9万トマンになります。'),
  ]))

D.append(dict(id='directions', title='道{みち}をきく', icon='🧭',
  cast={'a': ('m', '旅行者'), 'b': ('f', '通行人{つうこうにん}')},
  lines=[
    ('a', 'ببخشید خانم، موزه‌ی ملی کجاست؟', 'bebakhshid khānom, muze-ye melli kojāst?', 'すみません、国立{こくりつ}博物館{はくぶつかん}はどこですか？'),
    ('b', 'مستقیم برید، سر چهارراه دوم بپیچید سمت راست.', 'mostaghim berid, sar-e chahārrāh-e dovvom bepichid samt-e rāst.', 'まっすぐ行って、2つ目の交差点{こうさてん}で右に曲{ま}がってください。'),
    ('a', 'پیاده چقدر راهه؟', 'piyāde cheghadr rāhe?', '歩{ある}いてどのくらいですか？'),
    ('b', 'ده دقیقه. خیلی دور نیست.', 'dah daghighe. kheyli dur nist.', '10分です。そんなに遠{とお}くありません。'),
    ('a', 'خیلی ممنون، لطف کردید.', 'kheyli mamnun, lotf kardid.', 'ご親切{しんせつ}にどうもありがとう。'),
    ('b', 'خواهش می‌کنم. سفر خوش!', 'khāhesh mikonam. safar khosh!', 'どういたしまして。よい旅{たび}を！'),
  ]))

D.append(dict(id='metro', title='地下鉄{ちかてつ}で', icon='🚇',
  cast={'a': ('f', '旅行者'), 'b': ('f', '乗客{じょうきゃく}')},
  lines=[
    ('a', 'ببخشید، این قطار می‌ره تجریش؟', 'bebakhshid, in ghatār mire tajrish?', 'すみません、この電車{でんしゃ}はタジリーシュへ行きますか？'),
    ('b', 'نه عزیزم، باید توی ایستگاه بعدی خط عوض کنی.', "na azizam, bāyad tu istgāh-e ba'di khat avaz koni.", 'いいえ。次{つぎ}の駅{えき}で乗りかえないとね。'),
    ('a', 'کدوم خط؟', 'kodum khat?', '何線{なにせん}ですか？'),
    ('b', 'خط یک، همون قرمزه.', 'khat-e yek, hamun ghermeze.', '1号線{ごうせん}、赤いのよ。'),
    ('a', 'مرسی، خیلی لطف کردید.', 'mersi, kheyli lotf kardid.', 'ありがとう、ご親切に。'),
    ('b', 'خواهش می‌کنم. فارسیت چه خوبه!', 'khāhesh mikonam. fārsit che khube!', 'いいのよ。ペルシア語、上手{じょうず}ね！'),
  ],
  note='「アズィーザム」（わたしの大切{たいせつ}な人）は、知らない人にも親しみをこめて使います。'))

D.append(dict(id='home', title='友達{ともだち}の家で', icon='🏠',
  cast={'a': ('m', '日本人の客{きゃく}'), 'b': ('f', '家の人'), 'c': ('m', '友達')},
  lines=[
    ('c', 'بیا تو، خوش اومدی!', 'biyā tu, khosh umadi!', '入って、よく来たね！'),
    ('a', 'سلام. این گل‌ها برای شماست.', 'salām. in golhā barāye shomāst.', 'こんにちは。この花はみなさんに。'),
    ('b', 'وای، چرا زحمت کشیدی! بفرما بشین.', 'vāy, cherā zahmat keshidi! befarmā beshin.', 'まあ、気をつかわなくていいのに！どうぞすわって。'),
    ('b', 'چای می‌خوری یا شربت؟', 'chāy mikhori yā sharbat?', 'お茶とシャルバト（あまい飲み物）、どっちがいい？'),
    ('a', 'چای، مرسی.', 'chāy, mersi.', 'お茶をお願いします。'),
    ('b', 'شیرینی هم بردار، تعارف نکن!', "shirini ham bardār, ta'ārof nakon!", 'おかしもとって、遠慮{えんりょ}しないで！'),
    ('a', 'دستتون درد نکنه، خیلی خوشمزه‌ست.', 'dastetun dard nakone, kheyli khoshmazast.', 'ありがとうございます、とてもおいしいです。'),
  ]))

D.append(dict(id='dinner', title='夕食{ゆうしょく}のタアーロフ', icon='🍲',
  cast={'a': ('f', '日本人の客'), 'b': ('f', '家の人')},
  lines=[
    ('b', 'یه کم دیگه برنج بکشم برات؟', 'ye kam-e dige berenj bekesham barāt?', 'ごはん、もう少しよそおうか？'),
    ('a', 'نه، مرسی، سیر شدم.', 'na, mersi, sir shodam.', 'いいえ、ありがとう。おなかいっぱいです。'),
    ('b', 'تعارف نکن، تو که چیزی نخوردی!', "ta'ārof nakon, to ke chizi nakhordi!", '遠慮しないで、ほとんど食べてないじゃない！'),
    ('a', 'واقعاً سیرم. دستپختتون عالیه.', "vāghe'an siram. dastpokhtetun āliye.", '本当{ほんとう}にいっぱいです。お料理{りょうり}、最高{さいこう}です。'),
    ('b', 'نوش جونت.', 'nush-e junet.', 'よかった、めしあがれ。'),
  ],
  note='すすめる→ことわる→またすすめる、がタアーロフのふつうの流れです。本当にいらないときは、何度かはっきりことわりましょう。'))

D.append(dict(id='pharmacy', title='薬局{やっきょく}で', icon='💊',
  cast={'a': ('m', '旅行者'), 'b': ('f', '薬剤師{やくざいし}')},
  lines=[
    ('a', 'سلام، یه چیزی برای سرماخوردگی می‌خوام.', 'salām, ye chizi barāye sarmākhordegi mikhām.', 'こんにちは、かぜの薬がほしいです。'),
    ('b', 'تب هم دارید؟', 'tab ham dārid?', '熱{ねつ}もありますか？'),
    ('a', 'یه کم. گلوم هم درد می‌کنه.', 'ye kam. galum ham dard mikone.', '少し。のどもいたいです。'),
    ('b', 'این قرص رو روزی سه بار بعد از غذا بخورید.', 'in ghors ro ruzi se bār ba\'d az ghazā bokhorid.', 'この錠剤{じょうざい}を1日3回、食後{しょくご}に飲んでください。'),
    ('a', 'به چیزی حساسیت ندارم. چند می‌شه؟', 'be chizi hassāsiyat nadāram. chand mishe?', 'アレルギーはありません。いくらですか？'),
    ('b', 'چهل تومن. اگه بهتر نشدید برید دکتر.', 'chehel toman. age behtar nashodid berid doktor.', '4万トマンです。よくならなかったらお医者{いしゃ}さんへ行ってください。'),
  ]))

D.append(dict(id='doctor', title='病院{びょういん}で', icon='🩺',
  cast={'a': ('f', '旅行者'), 'b': ('m', '医者{いしゃ}')},
  lines=[
    ('b', 'خب، چه مشکلی دارید؟', 'khob, che moshkeli dārid?', 'さて、どうしましたか？'),
    ('a', 'از دیشب دلم درد می‌کنه.', 'az dishab delam dard mikone.', 'ゆうべからおなかがいたいです。'),
    ('b', 'چی خوردید؟', 'chi khordid?', '何を食べましたか？'),
    ('a', 'توی خیابون آش خوردم.', 'tu khiyābun āsh khordam.', '道ばたでアーシュ（スープ）を食べました。'),
    ('b', 'چیز مهمی نیست. آب زیاد بخورید و استراحت کنید.', 'chiz-e mohemmi nist. āb ziyād bokhorid o esterāhat konid.', 'たいしたことはありません。水をたくさん飲んで休{やす}んでください。'),
    ('a', 'ممنونم آقای دکتر.', 'mamnunam āghā-ye doktor.', 'ありがとうございます、先生{せんせい}。'),
  ]))

D.append(dict(id='simcard', title='SIMカードを買う', icon='📱',
  cast={'a': ('m', '旅行者'), 'b': ('m', '店の人')},
  lines=[
    ('a', 'سلام، سیم‌کارت مسافر دارید؟', 'salām, simkārt-e mosāfer dārid?', 'こんにちは、旅行者{りょこうしゃ}用{よう}のSIMカードはありますか？'),
    ('b', 'بله. پاسپورتتون همراهتونه؟', 'bale. pāsportetun hamrāhetune?', 'はい。パスポートはお持ちですか？'),
    ('a', 'بله، بفرمایید. اینترنتش چند گیگه؟', 'bale, befarmāyid. internetesh chand gige?', 'はい、どうぞ。インターネットは何ギガですか？'),
    ('b', 'بیست گیگ، برای یه ماه.', 'bist gig, barāye ye māh.', '20ギガで、1か月です。'),
    ('a', 'خوبه، همینو می‌خوام.', 'khube, hamino mikhām.', 'いいですね、これにします。'),
    ('b', 'الان فعالش می‌کنم.', "alān fa'ālesh mikonam.", '今{いま}使えるようにしますね。'),
  ]))

D.append(dict(id='exchange', title='両替所{りょうがえじょ}で', icon='💱',
  cast={'a': ('f', '旅行者'), 'b': ('m', '両替所の人')},
  lines=[
    ('a', 'سلام، یورو رو امروز چند می‌خرید؟', 'salām, yuro ro emruz chand mikharid?', 'こんにちは、今日のユーロの買い取りはいくらですか？'),
    ('b', 'امروز خوبه. چقدر دارید؟', 'emruz khube. cheghadr dārid?', '今日はいいですよ。いくらお持ちですか？'),
    ('a', 'صد یورو.', 'sad yuro.', '100ユーロです。'),
    ('b', 'بفرمایید، اینم پولتون. بشمارید.', 'befarmāyid, inam puletun. beshmārid.', 'どうぞ、こちらがお金です。数{かぞ}えてください。'),
    ('a', 'درسته، ممنون. رسید هم می‌دید؟', 'doroste, mamnun. resid ham midid?', '合{あ}っています、ありがとう。レシートももらえますか？'),
    ('b', 'حتماً.', 'hatman.', 'もちろんです。'),
  ]))

D.append(dict(id='teahouse', title='チャイハネで', icon='🫖',
  cast={'a': ('m', '旅行者'), 'b': ('m', 'チャイハネの人'), 'c': ('m', 'となりの客')},
  lines=[
    ('a', 'یه چای و یه قلیون دوسیب، لطفاً.', 'ye chāy o ye ghalyun-e dosib, lotfan.', 'お茶と、ダブルアップル味{あじ}の水{みず}たばこをお願いします。'),
    ('b', 'چشم. با قند یا نبات؟', 'cheshm. bā ghand yā nabāt?', 'かしこまりました。角砂糖{かくざとう}と、ナバート（棒{ぼう}あめ）とどちらに？'),
    ('a', 'نبات، لطفاً.', 'nabāt, lotfan.', 'ナバートで。'),
    ('c', 'از کجا اومدی، رفیق؟', 'az kojā umadi, rafigh?', 'どこから来たの、きみ？'),
    ('a', 'از ژاپن. شما اهل همین‌جایید؟', 'az zhāpon. shomā ahl-e haminjāyid?', '日本から。あなたはここの方ですか？'),
    ('c', 'آره، تبریزی‌ام. خوش اومدی!', 'āre, tabriziam. khosh umadi!', 'うん、タブリーズ出身{しゅっしん}だよ。ようこそ！'),
  ]))

D.append(dict(id='bus', title='長距離{ちょうきょり}バスのきっぷ', icon='🚌',
  cast={'a': ('f', '旅行者'), 'b': ('m', 'きっぷ売り場の人')},
  lines=[
    ('a', 'یه بلیت برای شیراز می‌خوام، برای امشب.', 'ye belit barāye shirāz mikhām, barāye emshab.', '今夜{こんや}のシーラーズ行きのきっぷを1枚ください。'),
    ('b', 'وی‌آی‌پی یا معمولی؟', "vi-āy-pi yā ma'muli?", 'VIP（ゆったり席）とふつう、どちらにしますか？'),
    ('a', 'وی‌آی‌پی. ساعت چند حرکت می‌کنه؟', "vi-āy-pi. sā'at-e chand harekat mikone?", 'VIPで。何時に出ますか？'),
    ('b', 'ساعت ده شب، صبح می‌رسه.', "sā'at-e dah-e shab, sobh mirese.", '夜10時です。朝に着きます。'),
    ('a', 'خوبه. صندلی جلو دارید؟', 'khube. sandali jelo dārid?', 'いいですね。前の席はありますか？'),
    ('b', 'بله، صندلی شماره‌ی سه.', 'bale, sandali-ye shomāre-ye se.', 'はい、3番の席です。'),
  ]))

D.append(dict(id='museum', title='博物館{はくぶつかん}の受付{うけつけ}', icon='🏛️',
  cast={'a': ('m', '旅行者'), 'b': ('f', '受付の人')},
  lines=[
    ('a', 'سلام، بلیت ورودی برای خارجی‌ها چنده؟', 'salām, belit-e vorudi barāye khārejihā chande?', 'こんにちは、外国人{がいこくじん}の入場料{にゅうじょうりょう}はいくらですか？'),
    ('b', 'دویست تومن. دانشجو هستید؟', 'devist toman. dāneshju hastid?', '20万トマンです。学生{がくせい}さんですか？'),
    ('a', 'نه. عکس گرفتن آزاده؟', 'na. aks gereftan āzāde?', 'いいえ。写真{しゃしん}はとってもいいですか？'),
    ('b', 'بله، ولی بدون فلاش.', 'bale, vali bedun-e flāsh.', 'はい、でもフラッシュはなしで。'),
    ('a', 'تا ساعت چند بازه؟', "tā sā'at-e chand bāze?", '何時まで開{あ}いていますか？'),
    ('b', 'تا پنج عصر.', 'tā panj-e asr.', '夕方{ゆうがた}5時までです。'),
  ]))

D.append(dict(id='lost', title='かばんをなくした', icon='👜',
  cast={'a': ('f', '旅行者'), 'b': ('m', '警察官{けいさつかん}')},
  lines=[
    ('a', 'ببخشید، کیفم رو گم کردم.', 'bebakhshid, kifam ro gom kardam.', 'すみません、かばんをなくしました。'),
    ('b', 'کجا و کی؟', 'kojā o key?', 'どこで、いつですか？'),
    ('a', 'یه ساعت پیش، توی پارک ملت.', "ye sā'at pish, tu pārk-e mellat.", '1時間前、メッラト公園{こうえん}で。'),
    ('b', 'توش چی بود؟', 'tush chi bud?', '中に何が入っていましたか？'),
    ('a', 'پاسپورتم و یه کم پول.', 'pāsportam o ye kam pul.', 'パスポートと、少しのお金です。'),
    ('b', 'این فرم رو پر کنید. به سفارتتون هم خبر بدید.', 'in form ro por konid. be sefāratetun ham khabar bedid.', 'この用紙{ようし}に書いてください。大使館{たいしかん}にも知らせてください。'),
  ]))

D.append(dict(id='newfriend', title='公園{こうえん}で知り合う', icon='🌳',
  cast={'a': ('m', '日本人'), 'b': ('m', 'イランの大学生{だいがくせい}')},
  lines=[
    ('b', 'سلام! ببخشید، شما ژاپنی هستید؟', 'salām! bebakhshid, shomā zhāponi hastid?', 'こんにちは！すみません、日本の方ですか？'),
    ('a', 'بله. شما از کجا فهمیدید؟', 'bale. shomā az kojā fahmidid?', 'はい。どうしてわかったんですか？'),
    ('b', 'من انیمه خیلی دوست دارم! ژاپنی یاد می‌گیرم.', 'man anime kheyli dust dāram! zhāponi yād migiram.', 'アニメが大好きなんです！日本語を勉強{べんきょう}しています。'),
    ('a', 'چه جالب! منم فارسی یاد می‌گیرم.', 'che jāleb! manam fārsi yād migiram.', 'おもしろい！ぼくもペルシア語を勉強しています。'),
    ('b', 'پس بیا با هم تمرین کنیم!', 'pas biyā bā ham tamrin konim!', 'じゃあ、いっしょに練習{れんしゅう}しよう！'),
    ('a', 'عالیه! شماره‌ت رو بده.', 'āliye! shomārat ro bede.', 'いいね！電話{でんわ}番号{ばんごう}を教えて。'),
  ]))

D.append(dict(id='invite', title='食事{しょくじ}にさそわれる', icon='📞',
  cast={'a': ('f', '日本人'), 'b': ('f', 'イランの友達')},
  lines=[
    ('b', 'جمعه ناهار بیا خونه‌ی ما.', "jom'e nāhār biyā khune-ye mā.", '金曜日{きんようび}、うちにお昼を食べに来て。'),
    ('a', 'وای، زحمتتون می‌شه.', 'vāy, zahmatetun mishe.', 'わあ、ご迷惑{めいわく}になります。'),
    ('b', 'نه بابا، چه زحمتی! مامانم قورمه‌سبزی درست می‌کنه.', 'na bābā, che zahmati! māmānam ghormesabzi dorost mikone.', 'いやいや、ぜんぜん！母がゴルメサブズィーを作るよ。'),
    ('a', 'باشه، حتماً میام. چی بیارم؟', 'bāshe, hatman miyām. chi biyāram?', 'じゃあ、きっと行くね。何を持っていけばいい？'),
    ('b', 'هیچی، فقط خودت بیا.', 'hichi, faghat khodet biyā.', '何もいらない、来てくれるだけでいいよ。'),
  ],
  note='「何もいらない」と言われても、イランでは花{はな}やおかしを持っていくのがふつうです。'))

D.append(dict(id='weather', title='天気{てんき}の話', icon='☀️',
  cast={'a': ('m', '日本人'), 'b': ('m', 'ホテルの人')},
  lines=[
    ('b', 'امروز هوا خیلی گرمه، کلاه بذارید.', 'emruz havā kheyli garme, kolāh bezārid.', '今日はとても暑{あつ}いです。ぼうしをかぶってください。'),
    ('a', 'چند درجه‌ست؟', 'chand darajast?', '何度{なんど}ですか？'),
    ('b', 'چهل درجه. ظهر بیرون نرید.', 'chehel daraje. zohr birun narid.', '40度です。お昼は外に出ないでください。'),
    ('a', 'ژاپن تابستون شرجیه، اینجا خشکه.', 'zhāpon tābestun sharjiye, injā khoshke.', '日本の夏はむし暑いけど、ここはかわいていますね。'),
    ('b', 'آره، آب زیاد بخورید.', 'āre, āb ziyād bokhorid.', 'ええ、水をたくさん飲んでください。'),
  ]))

D.append(dict(id='nowruz', title='ノウルーズのあいさつ', icon='🌱',
  cast={'a': ('f', '日本人'), 'b': ('m', '近所{きんじょ}の人')},
  lines=[
    ('b', 'سلام، عیدتون مبارک!', 'salām, eydetun mobārak!', 'こんにちは、新年{しんねん}おめでとう！'),
    ('a', 'عید شما هم مبارک! سال نو مبارک!', 'eyd-e shomā ham mobārak! sāl-e no mobārak!', 'おめでとうございます！あけましておめでとう！'),
    ('b', 'صد سال به این سال‌ها!', 'sad sāl be in sālhā!', 'この年が百年もつづきますように！'),
    ('a', 'ممنون، همچنین!', 'mamnun, hamchenin!', 'ありがとう、あなたも！'),
    ('b', 'بفرمایید، این شیرینی عیده.', 'befarmāyid, in shirini-ye eyde.', 'どうぞ、お正月{しょうがつ}のおかしです。'),
  ],
  note='ノウルーズはイランの新年（3月20日ごろ、春{はる}のはじまり）です。'))

D.append(dict(id='cafe', title='カフェで', icon='☕',
  cast={'a': ('f', '日本人'), 'b': ('m', 'バリスタ')},
  lines=[
    ('b', 'سلام، چی میل دارید؟', 'salām, chi meyl dārid?', 'こんにちは、何になさいますか？'),
    ('a', 'یه لاته‌ی کوچیک، لطفاً.', 'ye lāte-ye kuchik, lotfan.', 'ラテのスモールをお願いします。'),
    ('b', 'با شیر معمولی یا شیر بادوم؟', 'bā shir-e ma\'muli yā shir-e bādum?', 'ふつうの牛乳{ぎゅうにゅう}とアーモンドミルク、どちらにしますか？'),
    ('a', 'معمولی. اینجا بخورم.', "ma'muli. injā bokhoram.", 'ふつうので。ここで飲みます。'),
    ('b', 'باشه. اسمتون؟', 'bāshe. esmetun?', 'わかりました。お名前は？'),
    ('a', 'هانا.', 'hānā.', 'ハナです。'),
  ]))

D.append(dict(id='phone', title='電話{でんわ}で予約{よやく}', icon='☎️',
  cast={'a': ('m', '日本人'), 'b': ('f', 'レストランの人')},
  lines=[
    ('b', 'الو، بفرمایید.', 'alo, befarmāyid.', 'もしもし、どうぞ。'),
    ('a', 'سلام، برای امشب یه میز برای چهار نفر می‌خواستم.', 'salām, barāye emshab ye miz barāye chahār nafar mikhāstam.', 'こんにちは、今夜{こんや}4人の席をお願いしたいのですが。'),
    ('b', 'ساعت چند؟', "sā'at-e chand?", '何時ですか？'),
    ('a', 'ساعت هشت.', "sā'at-e hasht.", '8時です。'),
    ('b', 'بله، هست. به چه اسمی؟', 'bale, hast. be che esmi?', 'はい、あいています。お名前は？'),
    ('a', 'سوزوکی. ممنون، خداحافظ.', 'suzuki. mamnun, khodāhāfez.', '鈴木{すずき}です。ありがとう、さようなら。'),
  ],
  note='「ミーハースタム（〜したかったのですが）」と過去形{かこけい}でたのむと、ていねいにきこえます。'))
