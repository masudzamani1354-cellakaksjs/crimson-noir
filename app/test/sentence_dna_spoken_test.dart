// Sentence DNA: while the sentence plays, the token being heard lights up (sentence card + its chip).
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/features/study/sentence_dna.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ja = '私は学生です。';
  const jaSpans = [(0, 1), (1, 2), (2, 4), (4, 6), (6, 7)];

  test('Japanese: the token under the voice position', () {
    final r = SpeakRequest(ja, key: 'learn:ja:neutral:$ja');
    expect(dnaSpokenRange(ja, jaSpans, Playback(key: r.key, playing: true, charPos: 0), r), (0, 1));
    expect(dnaSpokenRange(ja, jaSpans, Playback(key: r.key, playing: true, charPos: 3), r), (2, 4));
    expect(dnaSpokenRange(ja, jaSpans, Playback(key: r.key, playing: true, charPos: 5), r), (4, 6));
    // loading, no position yet
    expect(dnaSpokenRange(ja, jaSpans, Playback(key: r.key, loading: true), r), (-1, -1));
  });

  test('not this sentence, another key, or stopped → no highlight', () {
    final r = SpeakRequest(ja, key: 'k');
    expect(dnaSpokenRange(ja, jaSpans, const Playback(key: 'other', playing: true, charPos: 1), r), isNull);
    expect(dnaSpokenRange(ja, jaSpans, const Playback(key: 'k', charPos: 1), r), isNull);
    expect(dnaSpokenRange('別の文です。', jaSpans, const Playback(key: 'k', playing: true, charPos: 1), r), isNull);
    expect(dnaSpokenRange(ja, jaSpans, const Playback(key: 'k', playing: true, charPos: 1), null), isNull);
  });

  test('Persian: token span when known, else the spoken word from Edge word boundaries', () {
    const fa = 'من دانشجو هستم.';
    final r = SpeakRequest(fa, lang: 'fa', key: 'learn:fa:$fa');
    expect(dnaSpokenRange(fa, const [(0, 2), (3, 9), (10, 15)], Playback(key: r.key, playing: true, charPos: 3, charEnd: 9), r), (3, 9));
    expect(dnaSpokenRange(fa, const [], Playback(key: r.key, playing: true, charPos: 10, charEnd: 14), r), (10, 14));
    // the mini-player plays the same text with spaces around it
    final mp = SpeakRequest(' $fa ', lang: 'fa', key: 'mini');
    expect(dnaSpokenRange(fa, const [(0, 2), (3, 9)], Playback(key: 'mini', playing: true, charPos: 4, charEnd: 10), mp), (3, 9));
  });
}
