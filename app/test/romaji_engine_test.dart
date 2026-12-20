import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final engine = RomajiEngine.instance;

  setUpAll(() async {
    engine.useWorker = true; // exercise the background isolate like the app does
    await engine.warmUp();
  });

  tearDownAll(engine.dispose);

  Future<String> r(String ja) async => (await engine.convert(ja)).romaji;

  /// Every romaji line the result allows (one per combination of candidate readings). Words with
  /// several frequency-marked JMdict readings (今日 kyō / konnichi) are never decided offline, so
  /// the expected line must be one of these, not the default.
  Future<Set<String>> all(String ja) async {
    final res = await engine.convert(ja);
    var combos = <Map<int, String>>[{}];
    for (final i in res.ambiguousIndexes) {
      combos = [
        for (final c in combos)
          for (final cand in res.tokens[i].candidates) {...c, i: cand.reading},
      ];
    }
    return {for (final c in combos) res.romajiWith(c)};
  }

  group('required sentences (Modified Hepburn)', () {
    const cases = {
      '今日は東京へ行きます': 'kyō wa Tōkyō e ikimasu',
      '私を見て': 'watashi o mite',
      '学校': 'gakkō',
      '本を読んでいる': 'hon o yonde iru',
      '一人': 'hitori',
      '大人': 'otona',
      '昨日': 'kinō',
      'ちょっと待って': 'chotto matte',
      '金曜日': "kin'yōbi",
    };
    cases.forEach((ja, want) {
      test(ja, () async => expect(await all(ja), contains(want)));
    });
  });

  group('particles only by part of speech', () {
    test('は as a particle vs inside a word', () async {
      expect(await all('私は花火が好きです'), contains('watashi wa hanabi ga suki desu'));
    });
    test('へ particle vs へ in a word', () async {
      expect(await all('部屋へ行く'), contains('heya e iku'));
    });
    test('では / には', () async {
      expect(await r('ここでは'), 'koko dewa');
      expect(await all('日本には'), contains('Nihon niwa'));
    });
    test('greeting こんにちは', () async => expect(await r('こんにちは'), 'konnichiwa'));
  });

  group('sound rules', () {
    test('sokuon before ch', () async => expect(await r('マッチ'), 'matchi'));
    test('n apostrophe', () async {
      expect(await r('原因'), "gen'in");
      expect(await r('本屋'), "hon'ya");
    });
    test('n before b/m/p stays n', () async => expect(await r('散歩'), 'sanpo'));
    test('katakana long vowel mark', () async => expect(await r('コーヒー'), 'kōhī'));
    test('ou / oo / uu', () async {
      expect(await r('大阪'), 'Ōsaka');
      expect(await r('空気'), 'kūki');
    });
    test('ei stays ei, aa stays (morpheme boundary)', () async {
      expect(await r('先生'), 'sensei');
      expect(await r('場合'), 'baai');
    });
    test('godan verb keeps final u', () async {
      expect(await r('思う'), 'omou');
      expect(await all('言う'), contains('iu')); // JMdict also marks ゆう as frequent
    });
  });

  group('conjugation is read as written', () {
    test('ました', () async => expect(await r('行きました'), 'ikimashita'));
    test('volitional', () async => expect(await r('飲みましょう'), 'nomimashō'));
    test('causative-passive negative past', () async => expect(await r('食べさせられなかった'), 'tabesaserarenakatta'));
    test('copula is a separate word', () async => expect(await r('学生でした'), 'gakusei deshita'));
    test('adjective + desu', () async => expect(await r('高いです'), 'takai desu'));
  });

  group('numerals and counters from JMdict', () {
    test('二人', () async => expect(await r('二人'), 'futari'));
    test('三日', () async => expect(await r('三日'), 'mikka'));
    test('六本', () async => expect(await r('六本'), 'roppon'));
    test('二十歳', () async => expect(await r('二十歳'), 'hatachi'));
    test('arabic digits + counter', () async => expect(await r('1人'), 'hitori'));
    test('ambiguous 一日 keeps both JMdict readings', () async {
      final res = await engine.convert('一日');
      expect(res.hasUncertain, isFalse);
      expect(res.tokens.single.ambiguous, isTrue);
      expect(res.tokens.single.candidates.map((c) => c.romaji), ['ichinichi', 'tsuitachi']);
      expect(res.romaji, 'ichinichi/tsuitachi');
    });
  });

  group('names and punctuation', () {
    test('honorific suffix', () async => expect(await r('田中さん'), 'Tanaka-san'));
    test('sentence punctuation and brackets', () async {
      expect(await all('「おい！」と言った。'), contains('「oi!」 to itta.'));
    });
    test('multiple sentences and line breaks', () async {
      expect(await r('はい。いいえ、\n違います'), 'hai. iie,\nchigaimasu');
    });
    test('latin passes through; digit + counter uses the JMdict reading', () async {
      expect(await r('CDを2枚'), 'CD o nimai');
    });
    test('digits without a known compound stay digits', () async {
      expect(await r('2026年'), '2026 nen');
    });
  });

  group('uncertain tokens are never guessed', () {
    test('kanji with no dictionary reading is flagged and kept as written', () async {
      // 㐂 (U+3402) is not in IPADIC.
      final res = await engine.convert('㐂');
      expect(res.hasUncertain, isTrue);
      expect(res.tokens.first.uncertain, isTrue);
      expect(res.tokens.first.romaji, '㐂');
      expect(res.romaji, '[㐂?]');
    });
    test('unknown katakana is spelled from its kana (not a guess)', () async {
      final res = await engine.convert('ケンタッキーズ');
      expect(res.hasUncertain, isFalse);
      expect(res.romaji, 'kentakkīzu');
    });
    test('fallback dictionary fills a unique reading', () async {
      engine.fallbackLookup = (s) async => s == '㐂' ? ['き'] : [];
      final res = await engine.convert('㐂');
      engine.fallbackLookup = null;
      expect(res.hasUncertain, isFalse);
      expect(res.romaji, 'ki');
    });
  });

  test('long text is converted fully and in order', () async {
    final para = List.filled(200, '今日は東京へ行きます。').join();
    final res = await engine.convert(para);
    expect(res.romaji.split('wa Tōkyō e ikimasu.').length - 1, 200);
    expect(res.ambiguousIndexes.length, 200); // 今日 each time
  });

  group('kana helpers', () {
    test('romaji input -> hiragana', () {
      expect(romajiToHiragana('toukyou'), 'とうきょう');
      expect(romajiToHiragana('tōkyō'), 'とうきょう');
      expect(romajiToHiragana('konnichiwa'), 'こんにちわ');
      expect(romajiToHiragana("kin'youbi"), 'きんようび');
      expect(romajiToHiragana('gakkou'), 'がっこう');
      expect(romajiToHiragana('matcha'), 'まっちゃ');
      expect(romajiToHiragana('hon'), 'ほん');
      expect(romajiToHiragana('salam'), null);
    });
    test('fold', () => expect(foldRomaji("Kin'yōbi"), 'kinyobi'));
  });
}
