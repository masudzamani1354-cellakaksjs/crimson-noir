# Dialect / related-language examples for the Japanese-speaker side (Persian course), added 2026-12-29.
# ONLY forms printed in the cited source: Wikivoyage phrasebooks (data/course/sources/*.wiki snapshots) and the
# English Wikipedia articles' example tables (snapshots data/course/sources/wp_*.wiki). Readings of the dialect forms
# are the source's own Latin spelling (dia_r), never added by us; the standard Persian line has a checked Latin reading.
# Luri and Kermani: the sources read give no example → no items (the app shows "no source yet").
WV_AZ = 'https://en.wikivoyage.org/wiki/Azerbaijani_phrasebook (rev. 5143710, CC BY-SA 4.0)'
WV_KU = 'https://en.wikivoyage.org/wiki/Kurdish_phrasebook (rev. 5433261, CC BY-SA 4.0)'
WP_GI = 'https://en.wikipedia.org/wiki/Gilaki_language (rev. 1392968337, CC BY-SA 4.0)'
WP_MZ = 'https://en.wikipedia.org/wiki/Mazanderani_language (rev. 1392244643, CC BY-SA 4.0)'
JT = ('ژاپنی', '日本人{にほんじん}の旅行者{りょこうしゃ}')
LOC = ('اهل محل', '地元{じもと}の人{ひと}')


def L(who, spk, t, m, std=None, std_l=None, src=None, ai=False):
    d = {'who': who, 'spk': spk, 't': t, 'r': None, 'm': m, 'src': src, 'ai': ai}
    if std:
        d['std'], d['std_l'] = std, std_l
    return d


EXTRA = {
 'azerbaijani': dict(
   about='トルコ語{ご}の仲間{なかま}（テュルク諸語{しょご}）で、ペルシア語{ご}とは系統{けいとう}がまったくちがう言語{げんご}です。イランでは主{おも}にペルシア文字{もじ}で書{か}かれますが、ここの例{れい}はウィキボヤージュの会話{かいわ}集{しゅう}（アゼルバイジャン共和国{きょうわこく}の標準語{ひょうじゅんご}、ラテン文字{もじ}）からそのまま取{と}りました。イランのアゼルバイジャン語{ご}とは発音{はつおん}や言葉{ことば}が少{すこ}しちがうことがあります。',
   items=[dict(std='سلام', std_l='salām', dia='Salam', dia_r='Salam', m='こんにちは', src=WV_AZ),
          dict(std='حالت چطوره؟', std_l='hālet chetore?', dia='Necəsən?', dia_r='Necəsən?', m='元気{げんき}？（親{した}しい相手{あいて}に）', src=WV_AZ),
          dict(std='من خوبم، ممنون.', std_l='man khubam, mamnun.', dia='Mən yaxşıyam, təşəkkürlər.', dia_r='Mən yaxşıyam, təşəkkürlər.', m='元気{げんき}です、ありがとう。', src=WV_AZ),
          dict(std='اسم شما چیست؟', std_l='esm-e shomā chist?', dia='Sizin adınız nədir?', dia_r='Sizin adınız nədir?', m='お名前{なまえ}は何{なん}ですか。（ていねい）', src=WV_AZ),
          dict(std='خیلی ممنون.', std_l='kheyli mamnun.', dia='Çox sağ olun.', dia_r='Çox sağ olun.', m='どうもありがとう。', src=WV_AZ),
          dict(std='ببخشید.', std_l='bebakhshid.', dia='Bağışlayın.', dia_r='Bağışlayın.', m='すみません。', src=WV_AZ),
          dict(std='بله / نه', std_l='bale / na', dia='Bəli / Xeyr', dia_r='Bəli / Xeyr', m='はい／いいえ（ていねい）', src=WV_AZ),
          dict(std='خداحافظ', std_l='khodāhāfez', dia='Sağolun', dia_r='Sağolun', m='さようなら', src=WV_AZ)],
   dialogues=[dict(title='はじめてのあいさつ（会話{かいわ}集{しゅう}の文{ぶん}だけで作{つく}った会話{かいわ}）', note='どの文{ぶん}もウィキボヤージュの会話{かいわ}集{しゅう}にある形{かたち}そのままです（名前{なまえ}だけ入{い}れかえ）。',
                   sources=[WV_AZ], lines=[
       L('A', LOC, 'Salam.', 'こんにちは。', 'سلام.', 'salām.', WV_AZ),
       L('B', JT, 'Salam. Necəsiniz?', 'こんにちは。お元気{げんき}ですか。', 'سلام. حال شما چطور است؟', 'salām. hāl-e shomā chetor ast?', WV_AZ),
       L('A', LOC, 'Mən yaxşıyam, təşəkkürlər. Sizin adınız nədir?', '元気{げんき}です、ありがとう。お名前{なまえ}は？', 'من خوبم، ممنون. اسم شما چیست؟', 'man khubam, mamnun. esm-e shomā chist?', WV_AZ),
       L('B', JT, 'Mənim adım Yuki.', '私{わたし}の名前{なまえ}はユキです。', 'اسم من یوکی است.', 'esm-e man yuki ast.', WV_AZ),
       L('A', LOC, 'Çox şadam.', 'はじめまして（とてもうれしいです）。', 'خوشبختم.', 'khoshbakhtam.', WV_AZ),
       L('B', JT, 'Sağolun.', 'さようなら。', 'خداحافظ.', 'khodāhāfez.', WV_AZ)])],
   sources=[WV_AZ]),
 'kurdish': dict(
   about='ペルシア語{ご}と同{おな}じイラン語派{ごは}ですが、別{べつ}の言語{げんご}です。大{おお}きくクルマンジー（北部{ほくぶ}）、ソラニー（中部{ちゅうぶ}）、南部{なんぶ}クルド語{ご}などに分{わ}かれ、イランではソラニーと南部{なんぶ}クルド語{ご}が多{おお}く、北西部{ほくせいぶ}ではクルマンジーも話{はな}されます。ここの例{れい}はウィキボヤージュのクルド語{ご}会話{かいわ}集{しゅう}（クルマンジー、ラテン文字{もじ}）からそのまま取{と}りました。',
   items=[dict(std='سلام!', std_l='salām!', dia='Silav!', dia_r='Silav!', m='こんにちは！', src=WV_KU),
          dict(std='روز بخیر!', std_l='ruz bekheyr!', dia='Rojbaş!', dia_r='Rojbaş!', m='こんにちは（よい一日{いちにち}を）！', src=WV_KU),
          dict(std='حالت چطور است؟', std_l='hālet chetor ast?', dia='Tu çawa yî?', dia_r='Tu çawa yî?', m='元気{げんき}？', src=WV_KU),
          dict(std='من خوبم، ممنون.', std_l='man khubam, mamnun.', dia='Ez baş im, spas.', dia_r='Ez baş im, spas.', m='元気{げんき}です、ありがとう。', src=WV_KU),
          dict(std='اسمت چیست؟', std_l='esmet chist?', dia='Navê te çi ye?', dia_r='Navê te çi ye?', m='名前{なまえ}は何{なに}？', src=WV_KU),
          dict(std='خوشبختم.', std_l='khoshbakhtam.', dia='Gelek kêfxweş bûm.', dia_r='Gelek kêfxweş bûm.', m='お会{あ}いできてうれしいです。', src=WV_KU),
          dict(std='لطفاً.', std_l='lotfan.', dia='Ji kerema xwe.', dia_r='Ji kerema xwe.', m='どうぞ／お願{ねが}いします。', src=WV_KU),
          dict(std='ممنون.', std_l='mamnun.', dia='Spas.', dia_r='Spas.', m='ありがとう。', src=WV_KU),
          dict(std='می‌کند', std_l='mikonad', dia='dike', dia_r='di-k-e', m='する（三{さん}人称{にんしょう}）。ペルシア語{ご}の⟪می|mi⟫にあたる部分{ぶぶん}がdiになります。', src=WP_GI)],
   dialogues=[dict(title='はじめてのあいさつ（会話{かいわ}集{しゅう}の文{ぶん}だけで作{つく}った会話{かいわ}）', note='どの文{ぶん}もウィキボヤージュの会話{かいわ}集{しゅう}にある形{かたち}そのままです（名前{なまえ}だけ入{い}れかえ）。',
                   sources=[WV_KU], lines=[
       L('A', LOC, 'Silav!', 'こんにちは！', 'سلام!', 'salām!', WV_KU),
       L('B', JT, 'Silav! Tu çawa yî?', 'こんにちは！元気{げんき}？', 'سلام! حالت چطور است؟', 'salām! hālet chetor ast?', WV_KU),
       L('A', LOC, 'Ez baş im, spas. Navê te çi ye?', '元気{げんき}だよ、ありがとう。名前{なまえ}は？', 'من خوبم، ممنون. اسمت چیست؟', 'man khubam, mamnun. esmet chist?', WV_KU),
       L('B', JT, 'Navê min Yuki ye.', '私{わたし}の名前{なまえ}はユキです。', 'اسم من یوکی است.', 'esm-e man yuki ast.', WV_KU),
       L('A', LOC, 'Gelek kêfxweş bûm.', 'お会{あ}いできてうれしいです。', 'خوشبختم.', 'khoshbakhtam.', WV_KU),
       L('B', JT, 'Spas.', 'ありがとう。', 'ممنون.', 'mamnun.', WV_KU)])],
   sources=[WV_KU]),
 'gilaki': dict(
   about='ペルシア語{ご}の方言{ほうげん}ではなく、別{べつ}の言語{げんご}です（北西{ほくせい}イラン語群{ごぐん}のカスピ海{かい}グループ）。子音{しいん}はペルシア語{ご}とほぼ同{おな}じで、母音{ぼいん}がちがいます。下{した}の例{れい}はウィキペディアの表{ひょう}（ラシュトの西{にし}ギラキ語{ご}、発音{はつおん}記号{きごう}）からそのまま取{と}りました。会話{かいわ}の出典{しゅってん}はまだありません。',
   items=[dict(std='کتاب', std_l='ketāb', dia='kitab', dia_r='ki.tab', m='本{ほん}（ペルシア語{ご}のeがiになる例{れい}）', src=WP_GI),
          dict(std='سیب', std_l='sib', dia='seb', dia_r='seb', m='りんご（ペルシア語{ご}のiがeになる例{れい}）', src=WP_GI),
          dict(std='من', std_l='man', dia='mən', dia_r='mən', m='わたし', src=WP_GI),
          dict(std='می‌کند', std_l='mikonad', dia='kune', dia_r='ku-n-e', m='する（三{さん}人称{にんしょう}）。ペルシア語{ご}の⟪می|mi⟫を使{つか}わず、語幹{ごかん}に-n-をつけます。', src=WP_GI),
          dict(std='می‌خورد', std_l='mikhorad', dia='xone', dia_r='xo-n-e', m='食{た}べる（三{さん}人称{にんしょう}）', src=WP_GI),
          dict(std='می‌رود', std_l='miravad', dia='šune', dia_r='šu-n-e', m='行{い}く（三{さん}人称{にんしょう}）', src=WP_GI),
          dict(std='خوردم', std_l='khordam', dia='buxúrdəm', dia_r='buxúrdəm', m='食{た}べた（わたしは）', src=WP_GI)],
   sources=[WP_GI]),
 'mazandarani': dict(
   about='ギラキ語{ご}と近{ちか}い別{べつ}の言語{げんご}です（カスピ海{かい}グループ）。後置{こうち}詞{し}を使{つか}うなど、ペルシア語{ご}とちがう点{てん}が多{おお}くあります。下{した}の例{れい}はウィキペディアの本文{ほんぶん}と表{ひょう}からそのまま取{と}りました。会話{かいわ}の出典{しゅってん}はまだありません。',
   items=[dict(std='دخترم', std_l='dokhtaram', dia='me dəter', dia_r='me dəter', m='わたしの娘{むすめ}（所有{しょゆう}の言葉{ことば}が前{まえ}に来{く}る）', src=WP_MZ),
          dict(std='یک دختر', std_l='yek dokhtar', dia='a-tā kijā', dia_r='a-tā kijā', m='ひとりの女{おんな}の子{こ}', src=WP_MZ),
          dict(std='می‌کند', std_l='mikonad', dia='karne', dia_r='kar-n-e', m='する（三{さん}人称{にんしょう}）', src=WP_GI),
          dict(std='می‌خورد', std_l='mikhorad', dia='xarne', dia_r='xar-n-e', m='食{た}べる（三{さん}人称{にんしょう}）', src=WP_GI),
          dict(std='می‌رود', std_l='miravad', dia='šone', dia_r='šo-n-e', m='行{い}く（三{さん}人称{にんしょう}）', src=WP_GI)],
   sources=[WP_MZ, WP_GI]),
 'luri': dict(about='南西{なんせい}イラン語群{ごぐん}に属{ぞく}する、ペルシア語{ご}と近{ちか}い別{べつ}の言語{げんご}です（ロル語{ご}。中部{ちゅうぶ}ロル語{ご}・バフティヤーリー・南部{なんぶ}ロル語{ご}に分{わ}かれます）。読{よ}んだ出典{しゅってん}（ウィキペディア）には例文{れいぶん}がないため、例{れい}はのせていません。', sources=[]),
 'kermani': dict(about='ケルマーンの話{はな}し言葉{ことば}です。例{れい}がのっている確{たし}かな出典{しゅってん}をまだ読{よ}んでいないため、例{れい}はのせていません（推測{すいそく}しません）。', sources=[]),
}
