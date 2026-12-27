// Japanese conjugation engine (lib/features/learn/conj/ja_conjugator.dart):
//  • every row of test/fixtures/ja_conj_reference.json.gz (made by an independent implementation,
//    japanese-verb-conjugator-v2, for all JLPT-list verbs it models; tools/academy/gen_conj_reference.py) matches;
//  • a hand-checked table for the classes that library does not model (ある, いらっしゃる…, 問う, くれる, 愛する,
//    信ずる), the compound/aspect forms and the い / な adjectives (standard textbook forms);
//  • every word of the bundled list conjugates into every applicable form without an error, deterministically.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/features/learn/conj/ja_conjugator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('matches the independent reference table (all JLPT verbs it models)', () {
    final j = jsonDecode(utf8.decode(gzip.decode(File('test/fixtures/ja_conj_reference.json.gz').readAsBytesSync()))) as Map;
    final words = (j['words'] as List).cast<Map>();
    expect(words.length, greaterThan(1300));
    var n = 0;
    final bad = <String>[];
    for (final w in words) {
      final word = JaWord(w['w'] as String, w['r'] as String, JaClass.parse(w['c'] as String)!);
      (w['f'] as Map).forEach((id, v) {
        n++;
        final r = conjugate(word, id as String);
        final want = JaForm((v as List)[0] as String, v[1] as String);
        if (r != want) bad.add('${word.surface} $id: got $r want $want');
      });
    }
    expect(n, greaterThan(25000));
    expect(bad, isEmpty, reason: bad.take(30).join('\n'));
  });

  // hand-checked: (surface, reading, class, form, surface, kana)
  const hand = <(String, String, String, String, String, String)>[
    // ある: negative ない; no potential
    ('有る', 'ある', 'godan_aru_neg', 'nai', 'ない', 'ない'),
    ('有る', 'ある', 'godan_aru_neg', 'nakatta', 'なかった', 'なかった'),
    ('有る', 'ある', 'godan_aru_neg', 'masu', '有ります', 'あります'),
    ('有る', 'ある', 'godan_aru_neg', 'te', '有って', 'あって'),
    ('有る', 'ある', 'godan_aru_neg', 'ba_neg', 'なければ', 'なければ'),
    // -aru honorific verbs
    ('いらっしゃる', 'いらっしゃる', 'godan_aru', 'masu', 'いらっしゃいます', 'いらっしゃいます'),
    ('いらっしゃる', 'いらっしゃる', 'godan_aru', 'imperative', 'いらっしゃい', 'いらっしゃい'),
    ('いらっしゃる', 'いらっしゃる', 'godan_aru', 'te', 'いらっしゃって', 'いらっしゃって'),
    ('いらっしゃる', 'いらっしゃる', 'godan_aru', 'nai', 'いらっしゃらない', 'いらっしゃらない'),
    ('おっしゃる', 'おっしゃる', 'godan_aru', 'masu', 'おっしゃいます', 'おっしゃいます'),
    ('くださる', 'くださる', 'godan_aru', 'imperative', 'ください', 'ください'),
    ('なさる', 'なさる', 'godan_aru', 'mashita', 'なさいました', 'なさいました'),
    ('なさる', 'なさる', 'godan_aru', 'ta', 'なさった', 'なさった'),
    // 問う / 請う
    ('問う', 'とう', 'godan_u_s', 'te', '問うて', 'とうて'),
    ('問う', 'とう', 'godan_u_s', 'ta', '問うた', 'とうた'),
    ('問う', 'とう', 'godan_u_s', 'nai', '問わない', 'とわない'),
    ('問う', 'とう', 'godan_u_s', 'masu', '問います', 'といます'),
    // くれる
    ('くれる', 'くれる', 'ichidan_kureru', 'imperative', 'くれ', 'くれ'),
    ('くれる', 'くれる', 'ichidan_kureru', 'te', 'くれて', 'くれて'),
    // 愛する (vs-s)
    ('愛する', 'あいする', 'suru_s', 'nai', '愛さない', 'あいさない'),
    ('愛する', 'あいする', 'suru_s', 'masu', '愛します', 'あいします'),
    ('愛する', 'あいする', 'suru_s', 'te', '愛して', 'あいして'),
    ('愛する', 'あいする', 'suru_s', 'potential', '愛せる', 'あいせる'),
    ('愛する', 'あいする', 'suru_s', 'passive', '愛される', 'あいされる'),
    // 信ずる (vz) on its 信じる forms
    ('信ずる', 'しんずる', 'zuru', 'nai', '信じない', 'しんじない'),
    ('信ずる', 'しんずる', 'zuru', 'te', '信じて', 'しんじて'),
    ('信ずる', 'しんずる', 'zuru', 'masu', '信じます', 'しんじます'),
    // aspect / modal compounds
    ('食べる', 'たべる', 'ichidan', 'te_iru', '食べている', 'たべている'),
    ('飲む', 'のむ', 'godan', 'chau', '飲んじゃう', 'のんじゃう'),
    ('書く', 'かく', 'godan', 'chau', '書いちゃう', 'かいちゃう'),
    ('読む', 'よむ', 'godan', 'toku', '読んどく', 'よんどく'),
    ('買う', 'かう', 'godan', 'toku', '買っとく', 'かっとく'),
    ('書く', 'かく', 'godan', 'te_aru', '書いてある', 'かいてある'),
    ('行く', 'いく', 'godan_iku', 'te_shimatta', '行ってしまった', 'いってしまった'),
    ('来る', 'くる', 'kuru', 'te_miru', '来てみる', 'きてみる'),
    ('する', 'する', 'suru', 'nakereba_naranai', 'しなければならない', 'しなければならない'),
    ('飲む', 'のむ', 'godan', 'causative_short', '飲ます', 'のます'),
    ('飲む', 'のむ', 'godan', 'caus_passive', '飲ませられる', 'のませられる'),
    ('飲む', 'のむ', 'godan', 'caus_passive_short', '飲まされる', 'のまされる'),
    ('話す', 'はなす', 'godan', 'caus_passive', '話させられる', 'はなさせられる'),
    ('食べる', 'たべる', 'ichidan', 'caus_passive', '食べさせられる', 'たべさせられる'),
    ('来る', 'くる', 'kuru', 'caus_passive', '来させられる', 'こさせられる'),
    ('する', 'する', 'suru', 'caus_passive', 'させられる', 'させられる'),
    ('来る', 'くる', 'kuru', 'potential_neg', '来られない', 'こられない'),
    ('泳ぐ', 'およぐ', 'godan', 'potential_neg', '泳げない', 'およげない'),
    ('待つ', 'まつ', 'godan', 'naide_kudasai', '待たないでください', 'またないでください'),
    ('見る', 'みる', 'ichidan', 'nasai', '見なさい', 'みなさい'),
    ('死ぬ', 'しぬ', 'godan', 'te', '死んで', 'しんで'),
    ('遊ぶ', 'あそぶ', 'godan', 'ta', '遊んだ', 'あそんだ'),
    ('降る', 'ふる', 'godan', 'sou', '降りそう', 'ふりそう'),
    // い adjectives
    ('高い', 'たかい', 'adj_i', 'nai', '高くない', 'たかくない'),
    ('高い', 'たかい', 'adj_i', 'ta', '高かった', 'たかかった'),
    ('高い', 'たかい', 'adj_i', 'nakatta', '高くなかった', 'たかくなかった'),
    ('高い', 'たかい', 'adj_i', 'te', '高くて', 'たかくて'),
    ('高い', 'たかい', 'adj_i', 'ba', '高ければ', 'たかければ'),
    ('高い', 'たかい', 'adj_i', 'adverb', '高く', 'たかく'),
    ('高い', 'たかい', 'adj_i', 'sou', '高そう', 'たかそう'),
    ('高い', 'たかい', 'adj_i', 'noun_sa', '高さ', 'たかさ'),
    ('高い', 'たかい', 'adj_i', 'desu_neg', '高くありません', 'たかくありません'),
    ('いい', 'いい', 'adj_ii', 'nai', 'よくない', 'よくない'),
    ('いい', 'いい', 'adj_ii', 'ta', 'よかった', 'よかった'),
    ('いい', 'いい', 'adj_ii', 'sou', 'よさそう', 'よさそう'),
    ('いい', 'いい', 'adj_ii', 'dict', 'いい', 'いい'),
    ('かっこいい', 'かっこいい', 'adj_ii', 'ta', 'かっこよかった', 'かっこよかった'),
    ('良い', 'よい', 'adj_ii', 'nai', '良くない', 'よくない'),
    // な adjectives
    ('静か', 'しずか', 'adj_na', 'dict', '静かだ', 'しずかだ'),
    ('静か', 'しずか', 'adj_na', 'nai', '静かじゃない', 'しずかじゃない'),
    ('静か', 'しずか', 'adj_na', 'ta', '静かだった', 'しずかだった'),
    ('静か', 'しずか', 'adj_na', 'te', '静かで', 'しずかで'),
    ('静か', 'しずか', 'adj_na', 'adverb', '静かに', 'しずかに'),
    ('静か', 'しずか', 'adj_na', 'attributive', '静かな', 'しずかな'),
    ('静か', 'しずか', 'adj_na', 'desu_neg', '静かではありません', 'しずかではありません'),
  ];

  test('hand-checked table: special classes, compounds, adjectives', () {
    final bad = <String>[];
    for (final (s, r, c, id, ws, wk) in hand) {
      final got = conjugate(JaWord(s, r, JaClass.parse(c)!), id);
      if (got != JaForm(ws, wk)) bad.add('$s $id: got $got want $ws ($wk)');
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('forms that do not exist are null, never invented', () {
    expect(conjugate(const JaWord('有る', 'ある', JaClass.godanAruNeg), 'potential'), isNull);
    expect(conjugate(const JaWord('食べる', 'たべる', JaClass.ichidan), 'causative_short'), isNull);
    expect(conjugate(const JaWord('話す', 'はなす', JaClass.godan), 'caus_passive_short'), isNull);
    expect(conjugate(const JaWord('高い', 'たかい', JaClass.adjI), 'masu'), isNull);
  });

  test('wrong class for the ending is refused', () {
    expect(() => conjugate(const JaWord('飲む', 'のむ', JaClass.ichidan), 'nai'), throwsA(isA<ConjugationError>()));
    expect(() => conjugate(const JaWord('食べ', 'たべ', JaClass.godan), 'nai'), throwsA(isA<ConjugationError>()));
    expect(possibleClasses('かえる'), containsAll([JaClass.godan, JaClass.ichidan]));
  });

  test('every bundled word conjugates in every applicable form, deterministically', () {
    final j = jsonDecode(File('assets/content/conj_words.json').readAsStringSync()) as Map;
    final words = (j['words'] as List).cast<Map>();
    expect(words.length, greaterThan(3000));
    var n = 0;
    for (final w in words) {
      final word = JaWord(w['w'] as String, w['r'] as String, JaClass.parse(w['c'] as String)!);
      final a = conjugateAll(word), b = conjugateAll(word);
      expect(a.map((e) => e.$2).toList(), b.map((e) => e.$2).toList());
      for (final (_, f) in a) {
        expect(f.kana, matches(RegExp(r'^[\u3041-\u309F\u30A0-\u30FFー]+$')), reason: '${word.surface}: ${f.kana}');
      }
      n += a.length;
    }
    expect(n, greaterThan(100000));
  });
}
