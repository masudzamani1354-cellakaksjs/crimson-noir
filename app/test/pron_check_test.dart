// The pronunciation check's measuring parts, on generated fixture recordings (harmonic "vowels" with known pitch,
// lengths and a consonant-like noise burst; 16 kHz WAV like the mic writes). No engine, no microphone, no network.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crimson_noir/audio/dsp/wav.dart';
import 'package:crimson_noir/features/pronounce/pron_check.dart';
import 'package:crimson_noir/features/pronounce/pron_dsp.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pron_fixtures.dart';

void main() {
  group('DSP', () {
    test('YIN finds the pitch of a voiced tone (adult and child range)', () {
      for (final hz in [110.0, 220.0, 330.0]) {
        final x = fixture([Seg(400, hz, hz, 'a')]);
        final f0 = yinPitch(x);
        final voiced = [for (final v in f0) if (v > 0) v];
        expect(voiced.length, greaterThan(20));
        expect(median(voiced), closeTo(hz, hz * 0.03), reason: '$hz Hz');
      }
    });
    test('silence is unvoiced and trimmed', () {
      final x = fixture([Seg(300, 0, 0, ''), Seg(300, 200, 200, 'o'), Seg(300, 0, 0, '')]);
      final (a, b) = speechBounds(x);
      expect(a / kSr, closeTo(0.25, 0.06));
      expect(b / kSr, closeTo(0.65, 0.06));
      expect(yinPitch(Float32List(8000)).every((v) => v == 0), isTrue);
    });
    test('resample keeps the pitch (VOICEVOX 24 kHz → 16 kHz)', () {
      final x24 = fixture([Seg(400, 200, 200, 'a')], rate: 24000);
      final f0 = yinPitch(resample16k(x24, 24000));
      expect(median([for (final v in f0) if (v > 0) v]), closeTo(200, 6));
    });
    test('DTW path is monotonic and covers both ends', () {
      final a = mfcc(fixture([Seg(200, 200, 200, 'a'), Seg(200, 200, 200, 'i')]));
      final b = mfcc(fixture([Seg(300, 180, 180, 'a'), Seg(150, 180, 180, 'i')]));
      final p = dtw(a, b);
      expect(p.first, (0, 0));
      expect(p.last, (a.length - 1, b.length - 1));
      for (var k = 1; k < p.length; k++) {
        expect(p[k].$1 >= p[k - 1].$1 && p[k].$2 >= p[k - 1].$2, isTrue);
      }
    });
    test('WAV round trip (what the recorder writes)', () {
      final x = fixture([Seg(200, 200, 200, 'a')]);
      final back = decodeWav(encodeWav(Pcm(x, kSr)));
      expect(back.sampleRate, kSr);
      expect(back.samples.length, x.length);
    });
  });

  group('sounds (recognizer text)', () {
    test('kana → moras: small kana join, っ ん ー are moras', () {
      expect(kanaMoras('きょうはがっこう'), ['きょ', 'う', 'は', 'が', 'っ', 'こ', 'う']);
      expect(kanaMoras('コーヒー'), ['こ', 'ー', 'ひ', 'ー']);
      expect(kanaMoras('しんぶん'), ['し', 'ん', 'ぶ', 'ん']);
    });
    test('special moras are recognised', () {
      final m = kanaMoras('とうきょう');
      expect(jaMoraKind(m, 1), 'long'); // おう
      expect(jaMoraKind(kanaMoras('きって'), 1), 'sokuon');
      expect(jaMoraKind(kanaMoras('ほん'), 1), 'n');
      expect(jaMoraKind(kanaMoras('おばあさん'), 2), 'long');
      expect(jaMoraKind(kanaMoras('おばさん'), 2), '');
    });
    test('Japanese: shows exactly which mora was wrong / missing', () {
      // おばあさん said as おばさん (the long vowel dropped) and きって as きて
      final c = japaneseSounds(kanaMoras('おばあさん'), kanaMoras('おばさん'));
      final missing = c.where((x) => x.status == CellStatus.missing).toList();
      expect(missing.length, 1);
      expect(missing.single.target, 'あ');
      expect(missing.single.kind, 'long');
      final k = japaneseSounds(kanaMoras('きって'), kanaMoras('きて'));
      expect(k.firstWhere((x) => x.status == CellStatus.missing).kind, 'sokuon');
      final w = japaneseSounds(kanaMoras('かんじ'), kanaMoras('がんじ'));
      expect(w.first.status, CellStatus.wrong);
      expect(w.first.heard, 'が');
      expect(soundsScore(japaneseSounds(kanaMoras('すし'), kanaMoras('すし'))), 100);
      // ー and a written-out vowel are the same sound
      expect(japaneseSounds(kanaMoras('コーヒー'), kanaMoras('こおひい')).every((x) => x.status == CellStatus.ok), isTrue);
    });
    test('Persian: letters aligned, long vowels and خ named, homophone spellings are not errors', () {
      final c = persianSounds('خانه', 'هانه');
      expect(c.first.status, CellStatus.wrong);
      expect(c.first.kind, 'kh');
      final v = persianSounds('کتاب', 'کتب');
      final miss = v.firstWhere((x) => x.status == CellStatus.missing);
      expect(miss.target, 'ا');
      expect(miss.kind, 'long_vowel');
      // ق/غ, ح/ه, ث/س/ص … are one sound in today's standard Persian
      expect(persianSounds('قوری', 'غوری').every((x) => x.status == CellStatus.ok), isTrue);
      expect(persianSounds('صبح بخیر', 'سبح به خیر').where((x) => x.status != CellStatus.ok && x.status != CellStatus.extra), isEmpty);
      // ي/ك and the ZWNJ are spelling only
      expect(persianSounds('می‌روم', 'ميروم').every((x) => x.status == CellStatus.ok), isTrue);
    });
  });

  group('length and pitch against the reference (Japanese)', () {
    // コーヒー with a fall after the first mora (H L L L), 100 ms silence around it
    final ref = jaRef();
    test('a good take by another (lower, slower) voice: no flags, high scores', () {
      final user = fixture([Seg(150, 0, 0, ''), ...jaMoras(scale: 1.2, f0: 0.72), Seg(150, 0, 0, '')]);
      final r = compareTakes(ref: ref.$1, refRate: kSr, user: user, userRate: kSr, lang: 'ja', refMoras: ref.$2, accentHigh: const [true, false, false, false]);
      expect(r.parts.length, 4);
      expect(r.parts.where((p) => p.lengthFlag), isEmpty, reason: [for (final p in r.parts) p.ratio.toStringAsFixed(2)].join(' '));
      expect(r.parts.where((p) => p.pitchFlag), isEmpty);
      expect(r.length, greaterThan(75));
      expect(r.pitch, greaterThan(70));
    });
    test('long vowel cut short is flagged at that mora (length), and lowers the length score', () {
      final bad = fixture([
        const Seg(100, 0, 0, ''),
        const Seg(30, 0, 0, 'noise'),
        const Seg(100, 225, 220, 'o'),
        const Seg(25, 190, 180, 'o'), // ー: 25 ms instead of 130
        const Seg(30, 0, 0, 'noise'),
        const Seg(100, 172, 170, 'i'),
        const Seg(130, 168, 160, 'i'),
        const Seg(100, 0, 0, ''),
      ]);
      final good = fixture([const Seg(150, 0, 0, ''), ...jaMoras(scale: 1.0, f0: 1.0), const Seg(150, 0, 0, '')]);
      final rb = compareTakes(ref: ref.$1, refRate: kSr, user: bad, userRate: kSr, lang: 'ja', refMoras: ref.$2, accentHigh: const [true, false, false, false]);
      final rg = compareTakes(ref: ref.$1, refRate: kSr, user: good, userRate: kSr, lang: 'ja', refMoras: ref.$2, accentHigh: const [true, false, false, false]);
      expect(rb.parts[1].kind, 'long');
      expect(rb.parts[1].lengthFlag, isTrue, reason: [for (final p in rb.parts) p.ratio.toStringAsFixed(2)].join(' '));
      expect([for (final p in rb.parts) if (p.lengthFlag) p.label], ['ー']);
      expect(rb.length, lessThan(rg.length - 10));
    });
    test('the pitch rising where the accent falls is flagged at that mora and lowers the pitch score', () {
      // same lengths, but コ low and ー high (the accent says H → L)
      final bad = fixture([
        const Seg(150, 0, 0, ''),
        const Seg(30, 0, 0, 'noise'),
        const Seg(100, 150, 150, 'o'),
        const Seg(130, 210, 215, 'o'),
        const Seg(30, 0, 0, 'noise'),
        const Seg(100, 212, 210, 'i'),
        const Seg(130, 208, 205, 'i'),
        const Seg(150, 0, 0, ''),
      ]);
      final good = fixture([const Seg(150, 0, 0, ''), ...jaMoras(scale: 1.0, f0: 1.0), const Seg(150, 0, 0, '')]);
      final rb = compareTakes(ref: ref.$1, refRate: kSr, user: bad, userRate: kSr, lang: 'ja', refMoras: ref.$2, accentHigh: const [true, false, false, false]);
      final rg = compareTakes(ref: ref.$1, refRate: kSr, user: good, userRate: kSr, lang: 'ja', refMoras: ref.$2, accentHigh: const [true, false, false, false]);
      expect(rb.parts[1].refDir, -1);
      expect(rb.parts[1].userDir, 1);
      expect(rb.parts[1].pitchFlag, isTrue);
      expect(rb.parts.where((p) => p.lengthFlag), isEmpty);
      expect(rb.pitch, lessThan(rg.pitch - 20));
      expect(overallScore(sounds: 100, length: rb.length, pitch: rb.pitch)!, lessThan(overallScore(sounds: 100, length: rg.length, pitch: rg.pitch)!));
    });
    test('a devoiced vowel said fully voiced is noted (す between voiceless consonants, as in すき)', () {
      // reference: [s] + whispered u (noise only) + [k] + i ; the take: [s] + a VOICED u + [k] + i
      final r0 = fixture([const Seg(100, 0, 0, ''), const Seg(110, 0, 0, 'noise'), const Seg(30, 0, 0, ''), const Seg(30, 0, 0, 'noise'), const Seg(150, 200, 190, 'i'), const Seg(100, 0, 0, '')]);
      final u0 = fixture([const Seg(100, 0, 0, ''), const Seg(60, 0, 0, 'noise'), const Seg(80, 190, 190, 'u'), const Seg(30, 0, 0, ''), const Seg(30, 0, 0, 'noise'), const Seg(150, 200, 190, 'i'), const Seg(100, 0, 0, '')]);
      final r = compareTakes(ref: r0, refRate: kSr, user: u0, userRate: kSr, lang: 'ja', refMoras: const [('ス', 100, 240), ('キ', 240, 420)], devoicedIdx: const {0});
      expect(r.parts[0].devoiced, isTrue);
      expect(r.parts[0].voicingFlag, isTrue, reason: 'voiced ${r.parts[0].voicedUser}');
      expect(r.parts[1].voicingFlag, isFalse);
      // the same take said with a whispered u: no note
      final ok = compareTakes(ref: r0, refRate: kSr, user: r0, userRate: kSr, lang: 'ja', refMoras: const [('ス', 100, 240), ('キ', 240, 420)], devoicedIdx: const {0});
      expect(ok.parts[0].voicingFlag, isFalse);
    });
  });

  group('Persian: syllable-like parts, stress', () {
    test('stress on the wrong part is flagged; the reference is cut at its energy dips', () {
      final ref = faFixture(stressAt: 2);
      final good = faFixture(stressAt: 2, f0: 0.8, scale: 1.1);
      final bad = faFixture(stressAt: 0);
      final rg = compareTakes(ref: ref, refRate: kSr, user: good, userRate: kSr, lang: 'fa');
      final rb = compareTakes(ref: ref, refRate: kSr, user: bad, userRate: kSr, lang: 'fa');
      expect(rg.parts.length, 3);
      expect(rg.parts.any((p) => p.stressFlag), isFalse);
      expect(rb.parts[2].stressFlag, isTrue);
      expect(rb.stress!, lessThan(rg.stress!));
      expect(rb.pitch, lessThan(rg.pitch));
    });
  });

  test('overall score uses only what was measured', () {
    expect(overallScore(), isNull);
    expect(overallScore(sounds: 80), 80);
    expect(overallScore(length: 50, pitch: 100), 75);
    expect(overallScore(sounds: 100, length: 0, pitch: 0)!, closeTo(40, 1e-9));
    expect(math.max(0, 1), 1);
  });
}
