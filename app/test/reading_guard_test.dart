// Readings before speech: the correction dictionary + Mecari readings → the kana an engine cannot misread,
// and the comparison used to decide whether Open JTalk's own reading is right.
import 'dart:io';

import 'package:crimson_noir/audio/reading_guard.dart';
import 'package:crimson_noir/features/readings/mecari/mecari_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final dict = ReadingCorrections.parse(File('assets/voice/reading_corrections.json').readAsStringSync());

  test('the correction dictionary is well formed (kanji surface, hiragana reading, unique)', () {
    expect(dict.entries.length, greaterThan(10));
    final seen = <String>{};
    for (final e in dict.entries) {
      expect(seen.add(e.surface), isTrue, reason: 'duplicate ${e.surface}');
      expect(RegExp(r'[\u3400-\u9FFF々]').hasMatch(e.surface), isTrue, reason: e.surface);
      expect(RegExp(r'^[\u3041-\u3096ー]+$').hasMatch(e.kana), isTrue, reason: '${e.surface} → ${e.kana}');
    }
  });

  test('dictionary corrections win over Mecari; kana words and particles stay as written', () {
    // a Mecari analysis that misreads 大人 (だいにん) and reads the rest right
    const text = '大人は東京へ行く。';
    const a = MecariAnalysis(text, [
      MecariToken('大人', 'だいにん', 0, 2),
      MecariToken('は', 'は', 2, 3),
      MecariToken('東京', 'とうきょう', 3, 5),
      MecariToken('へ', 'へ', 5, 6),
      MecariToken('行く', 'いく', 6, 8),
      MecariToken('。', null, 8, 9),
    ], []);
    final p = ReadingGuard.plan(text, mecari: a, corrections: dict);
    expect(p.complete, isTrue);
    expect(p.kanaText, 'おとなはとうきょうへいく。');
    expect(p.expected, 'おとなはとうきょうへいく。');
    expect(p.corrected, 2); // 大人, 東京
  });

  test('a kanji word without any known reading: not complete, nothing invented', () {
    const text = '彼は怒った';
    final p = ReadingGuard.plan(text, corrections: dict);
    expect(p.complete, isFalse);
    expect(p.expected, isNull);
    expect(p.kanaText, text);
    expect(ReadingGuard.kanaOnly('こんにちは、せかい！'), isTrue);
    expect(ReadingGuard.kanaOnly('今日は'), isFalse);
  });

  test('reading comparison: long vowels and particle spellings equal; consonants and morae count', () {
    expect(sameReading('とうきょう', 'トーキョー'), isTrue);
    expect(sameReading('わたしは', 'ワタシワ'), isTrue);
    expect(sameReading('がっこうへいく', 'ガッコーエイク'), isTrue);
    expect(sameReading('ほんをよむ', 'ホンオヨム'), isTrue);
    expect(sameReading('せんせい', 'センセー'), isTrue);
    expect(sameReading('こえ', 'ゴエ'), isFalse);
    expect(sameReading('おこりだした', 'イカリダシタ'), isFalse);
    expect(sameReading('じゅっぷん', 'ジュウプン'), isFalse);
    expect(queryReading({
      'accent_phrases': [
        {'moras': [{'text': 'ト'}, {'text': 'ー'}, {'text': 'キョ'}, {'text': 'ー'}]},
      ],
    }), 'トーキョー');
  });
}
