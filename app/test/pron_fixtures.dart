// Generated fixture recordings for the pronunciation tests: harmonic "vowels" (fixed harmonic weights per vowel,
// a known F0 glide, smooth 8 ms edges), noise bursts for consonants, silence. Deterministic (fixed seed).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crimson_noir/audio/dsp/wav.dart';
import 'package:crimson_noir/features/pronounce/pron_dsp.dart';

class Seg {
  const Seg(this.ms, this.f0a, this.f0b, this.kind, {this.amp = 0.35});
  final double ms, f0a, f0b;
  /// a i u e o (voiced), 'noise' (consonant burst), '' (silence)
  final String kind;
  final double amp;
}

const _weights = {
  'a': [1.0, 0.9, 0.8, 0.5, 0.3, 0.2, 0.1],
  'i': [1.0, 0.15, 0.1, 0.1, 0.5, 0.6, 0.4],
  'u': [1.0, 0.6, 0.15, 0.05, 0.05, 0.1, 0.05],
  'e': [1.0, 0.5, 0.3, 0.6, 0.4, 0.15, 0.1],
  'o': [1.0, 0.95, 0.3, 0.1, 0.05, 0.05, 0.02],
};

Float32List fixture(List<Seg> segs, {int rate = kSr, int seed = 7}) {
  final rnd = math.Random(seed);
  final out = <double>[];
  var phase = 0.0;
  for (final s in segs) {
    final n = (s.ms * rate / 1000).round();
    final edge = math.min(n ~/ 2, (0.008 * rate).round());
    for (var i = 0; i < n; i++) {
      final env = i < edge ? i / edge : (i >= n - edge ? (n - 1 - i) / edge : 1.0);
      double v = 0;
      if (s.kind == 'noise') {
        v = (rnd.nextDouble() * 2 - 1) * 0.12 * env;
      } else if (s.kind.isNotEmpty) {
        final f = s.f0a + (s.f0b - s.f0a) * i / math.max(1, n - 1);
        phase += 2 * math.pi * f / rate;
        final w = _weights[s.kind]!;
        for (var h = 0; h < w.length; h++) {
          v += w[h] * math.sin(phase * (h + 1));
        }
        v *= s.amp / 3 * env;
      }
      out.add(v);
    }
  }
  return Float32List.fromList(out);
}

/// コ ー ヒ ー: (k)o o (h)i i, H L L L. [scale] stretches time, [f0] scales pitch.
List<Seg> jaMoras({double scale = 1.0, double f0 = 1.0}) => [
      Seg(30 * scale, 0, 0, 'noise'),
      Seg(100 * scale, 225 * f0, 220 * f0, 'o'),
      Seg(130 * scale, 190 * f0, 175 * f0, 'o'),
      Seg(30 * scale, 0, 0, 'noise'),
      Seg(100 * scale, 172 * f0, 170 * f0, 'i'),
      Seg(130 * scale, 168 * f0, 160 * f0, 'i'),
    ];

/// The reference and its VOICEVOX-like mora timings (ms from the WAV start).
(Float32List, List<(String, int, int)>) jaRef() {
  final x = fixture([const Seg(100, 0, 0, ''), ...jaMoras(), const Seg(100, 0, 0, '')]);
  return (x, const [('コ', 100, 230), ('ー', 230, 360), ('ヒ', 360, 490), ('ー', 490, 620)]);
}

/// Three syllable-like parts with dips between them; the part [stressAt] is louder and higher.
Float32List faFixture({required int stressAt, double f0 = 1.0, double scale = 1.0}) {
  final vowels = ['a', 'e', 'a'];
  final segs = <Seg>[const Seg(100, 0, 0, '')];
  for (var k = 0; k < 3; k++) {
    final st = k == stressAt;
    segs
      ..add(Seg(35 * scale, 0, 0, 'noise'))
      ..add(Seg(150 * scale, (st ? 240 : 185) * f0, (st ? 230 : 180) * f0, vowels[k], amp: st ? 0.6 : 0.22))
      ..add(Seg(40 * scale, 0, 0, ''));
  }
  segs.add(const Seg(100, 0, 0, ''));
  return fixture(segs);
}

Uint8List wavOf(Float32List x, {int rate = kSr}) => encodeWav(Pcm(x, rate));
