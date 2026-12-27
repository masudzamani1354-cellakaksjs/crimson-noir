// Crimson Noir's on-device voice effects (free, offline). Each effect is a chain of the DSP blocks in
// dsp.dart, tuned to stay intelligible: speech band kept, wet mixes moderate, output compressed and
// normalised to -1 dBFS. Pure Dart: runs in an isolate on the phone and in tool/render_fx.dart.
import 'dart:typed_data';

import 'dsp.dart';
import '../../core/mode/app_side.dart';

class VoiceEffect {
  const VoiceEffect(this.id, this._fa, this.group, this.run, {this.timeScale = 1.0});
  final String id;

  /// How much longer the speech part becomes (time stretch, stutter repeats); karaoke mora timings are
  /// multiplied by it so the highlight stays on the word being heard. Reverb tails do not count.
  final double timeScale;
  final String _fa;

  /// Name in the side's language.
  String get fa => loc(_fa);

  /// 'tech' | 'space' | 'creature' | 'magic' | 'mood'
  final String group;
  final Float32List Function(Float32List x, int sr) run;
}

Float32List _finish(Float32List x, int sr, {double comp = -20}) => normalize(compress(x, sr, thresholdDb: comp, ratio: 3, makeupDb: 4));

Float32List _clean(Float32List x, int sr) => filter(x, [Biquad.highpass(sr.toDouble(), 70)]);

final List<VoiceEffect> kVoiceEffects = [
  VoiceEffect('none', 'بدون افکت', 'mood', (x, sr) => x),
  // ───────── tech
  VoiceEffect('robot', 'ربات', 'tech', (x, sr) {
    var y = ringMod(_clean(x, sr), sr, 55, mixAmt: 0.85);
    y = modDelay(y, sr, baseMs: 6, depthMs: 0.2, rate: 0.1, feedback: 0.55, wet: 0.6, voices: 1);
    return _finish(filter(y, [Biquad.peak(sr.toDouble(), 1800, 5, 1.2)]), sr);
  }),
  VoiceEffect('electric', 'الکتریکی', 'tech', (x, sr) {
    var y = ringMod(_clean(x, sr), sr, 32, mixAmt: 0.6);
    y = saturate(y, 3.5);
    y = addNoise(y, 0.004, crackle: 0.0015, seed: 11);
    y = filter(y, [Biquad.highShelf(sr.toDouble(), 4000, 6)]);
    return _finish(y, sr);
  }),
  VoiceEffect('radio', 'بی‌سیم', 'tech', (x, sr) {
    var y = bandpass(_clean(x, sr), sr, 350, 2900);
    y = saturate(y, 4);
    y = addNoise(y, 0.012, seed: 5);
    // squelch click at the end
    final tail = Float32List((0.12 * sr).round());
    for (var i = 0; i < tail.length; i++) {
      tail[i] = (i * 7919 % 97 / 97.0 - 0.5) * 0.25 * (1 - i / tail.length);
    }
    return _finish(Float32List.fromList([...y, ...tail]), sr);
  }),
  VoiceEffect('pa', 'بلندگوی اعلام', 'tech', (x, sr) {
    var y = bandpass(_clean(x, sr), sr, 400, 4200);
    y = saturate(y, 2.2);
    y = echo(y, sr, 0.11, 0.35, 0.35, tail: 0.8, damp: 3000);
    y = reverb(y, sr, size: 0.6, wet: 0.18, tail: 0.8);
    return _finish(y, sr);
  }),
  VoiceEffect('phone', 'تلفن', 'tech', (x, sr) {
    var y = bandpass(_clean(x, sr), sr, 300, 3400);
    y = bitcrush(y, sr, bits: 10, targetRate: 8000);
    y = bandpass(y, sr, 300, 3400, order: 1);
    return _finish(y, sr);
  }),
  VoiceEffect('old_phone', 'تلفن قدیمی', 'tech', (x, sr) {
    // QA v2 (faster-whisper): 450–2600 Hz at 7 bit / 6 kHz took the low elderly voice to 50 % CER; a slightly wider
    // band and 8 bit / 7 kHz keep the old-receiver colour and the consonants.
    var y = bandpass(_clean(x, sr), sr, 380, 3000, order: 2);
    y = bitcrush(y, sr, bits: 8, targetRate: 7000);
    y = hum(y, sr, 50, 0.008);
    y = addNoise(y, 0.005, crackle: 0.0006, seed: 2);
    return _finish(bandpass(y, sr, 300, 3200, order: 1), sr);
  }),
  VoiceEffect('old_radio', 'رادیوی قدیمی', 'tech', (x, sr) {
    var y = bandpass(_clean(x, sr), sr, 420, 3000, order: 2);
    y = saturate(y, 2.0);
    y = addNoise(y, 0.007, crackle: 0.002, seed: 9);
    y = tremolo(y, sr, 0.7, 0.08);
    return _finish(y, sr);
  }),
  VoiceEffect('megaphone', 'مگافون', 'tech', (x, sr) {
    var y = bandpass(_clean(x, sr), sr, 650, 3600, order: 3);
    y = hardClip(gain(y, 3), 0.45);
    y = filter(y, [Biquad.peak(sr.toDouble(), 1500, 6, 1.5)]);
    return _finish(y, sr);
  }),
  VoiceEffect('ai', 'هوش مصنوعی', 'tech', (x, sr) {
    final base = _clean(x, sr);
    var y = mix(base, ringMod(base, sr, 140), 0.35);
    y = bitcrush(y, sr, bits: 12, targetRate: 16000);
    y = modDelay(y, sr, baseMs: 8, depthMs: 2, rate: 0.3, wet: 0.4);
    y = filter(y, [Biquad.highShelf(sr.toDouble(), 5000, 4)]);
    return _finish(y, sr);
  }),
  VoiceEffect('android', 'اندروید', 'tech', (x, sr) {
    var y = ringMod(_clean(x, sr), sr, 90, mixAmt: 0.5);
    y = modDelay(y, sr, baseMs: 3, depthMs: 0.5, rate: 0.2, feedback: 0.7, wet: 0.5, voices: 1);
    y = bitcrush(y, sr, bits: 11, targetRate: 12000);
    return _finish(y, sr);
  }),
  VoiceEffect('cyborg', 'سایبورگ', 'tech', (x, sr) {
    final base = _clean(x, sr);
    final metal = modDelay(ringMod(base, sr, 70), sr, baseMs: 5, depthMs: 0.1, rate: 0.1, feedback: 0.6, wet: 0.7, voices: 1);
    return _finish(mix(base, metal, 0.6, dryA: 0.7), sr);
  }),
  VoiceEffect('glitch', 'گلیچ', 'tech', (x, sr) {
    var y = stutter(_clean(x, sr), sr, sliceMs: 50, every: 9, repeats: 2);
    y = bitcrush(y, sr, bits: 10, targetRate: 11025);
    y = ringMod(y, sr, 400, mixAmt: 0.1);
    return _finish(y, sr);
    // timeScale: the stutter repeats ~90 % of every 9th 50 ms slice twice more (1 + 0.9 × 2 / 9 ≈ 1.2)
  }, timeScale: 1.2),
  VoiceEffect('hologram', 'هولوگرام', 'tech', (x, sr) {
    var y = filter(_clean(x, sr), [Biquad.highpass(sr.toDouble(), 250)]);
    y = modDelay(y, sr, baseMs: 2, depthMs: 1.5, rate: 0.5, feedback: 0.5, wet: 0.6);
    y = tremolo(y, sr, 9, 0.25);
    y = bitcrush(y, sr, bits: 12, targetRate: 14000);
    y = reverb(y, sr, size: 0.5, wet: 0.2, tail: 0.8);
    return _finish(y, sr);
  }),
  // ───────── spaces
  VoiceEffect('cave', 'غار', 'space', (x, sr) {
    var y = echo(_clean(x, sr), sr, 0.28, 0.35, 0.4, tail: 1.6, damp: 2500);
    y = reverb(y, sr, size: 0.92, damp: 0.5, wet: 0.35, tail: 2.5);
    return _finish(y, sr);
  }),
  VoiceEffect('echo', 'پژواک', 'space', (x, sr) => _finish(echo(_clean(x, sr), sr, 0.32, 0.45, 0.5, tail: 2.2), sr)),
  VoiceEffect('hall', 'سالن', 'space', (x, sr) => _finish(reverb(_clean(x, sr), sr, size: 0.8, damp: 0.35, wet: 0.3, tail: 2.2, preDelay: 0.03), sr)),
  VoiceEffect('stadium', 'استادیوم', 'space', (x, sr) {
    var y = bandpass(_clean(x, sr), sr, 200, 6000, order: 1);
    y = echo(y, sr, 0.14, 0.22, 0.4, tail: 1.2, damp: 3000);
    y = reverb(y, sr, size: 0.97, damp: 0.6, wet: 0.27, tail: 3.0, preDelay: 0.05);
    return _finish(y, sr);
  }),
  VoiceEffect('underwater', 'زیر آب', 'space', (x, sr) {
    var y = filter(_clean(x, sr), [Biquad.lowpass(sr.toDouble(), 700, 0.9), Biquad.lowpass(sr.toDouble(), 900)]);
    y = vibrato(y, sr, 1.6, 2.5);
    y = reverb(y, sr, size: 0.6, damp: 0.8, wet: 0.25, tail: 1.0);
    return _finish(y, sr, comp: -24);
  }),
  VoiceEffect('space_station', 'ایستگاه فضایی', 'space', (x, sr) {
    var y = bandpass(_clean(x, sr), sr, 300, 3800);
    y = modDelay(y, sr, baseMs: 1.5, depthMs: 1.2, rate: 0.25, feedback: 0.6, wet: 0.6, voices: 1);
    y = addNoise(y, 0.005, seed: 21);
    y = reverb(y, sr, size: 0.75, wet: 0.22, tail: 1.5);
    return _finish(y, sr);
  }),
  // ───────── creatures
  VoiceEffect('monster', 'هیولا', 'creature', (x, sr) {
    // QA v2: −7 st with heavy saturation buried the low elderly voice (55 % CER); −6 st, lighter drive.
    var y = pitchShift(_clean(x, sr), sr, -6);
    y = saturate(filter(y, [Biquad.lowShelf(sr.toDouble(), 250, 5), Biquad.peak(sr.toDouble(), 2200, 3)]), 2.0);
    y = reverb(y, sr, size: 0.5, wet: 0.15, tail: 0.8);
    return _finish(y, sr);
  }),
  VoiceEffect('giant', 'غول', 'creature', (x, sr) {
    var y = pitchShift(timeStretch(_clean(x, sr), sr, 1.12), sr, -8);
    y = filter(y, [Biquad.lowShelf(sr.toDouble(), 200, 5), Biquad.peak(sr.toDouble(), 2500, 4)]);
    y = reverb(y, sr, size: 0.85, wet: 0.2, tail: 2.0);
    return _finish(y, sr);
  }, timeScale: 1.12),
  VoiceEffect('tiny', 'کوچولو / سنجابی', 'creature', (x, sr) => _finish(pitchShift(timeStretch(_clean(x, sr), sr, 0.92), sr, 8), sr), timeScale: 0.92),
  VoiceEffect('demon', 'شیطان', 'creature', (x, sr) {
    // QA (faster-whisper): the old mix (-12 st layer in front, wet 0.3) took male lines to 65 % CER. The -5 st
    // voice now leads and the saturated octave sits underneath, so the words stay clear.
    final base = _clean(x, sr);
    final low = saturate(pitchShift(base, sr, -12), 2.2);
    var y = mix(pitchShift(base, sr, -5), low, 0.35);
    y = reverb(y, sr, size: 0.75, damp: 0.6, wet: 0.2, tail: 1.5);
    return _finish(y, sr);
  }),
  VoiceEffect('alien', 'بیگانه', 'creature', (x, sr) {
    var y = pitchShift(_clean(x, sr), sr, 3);
    y = ringMod(y, sr, 620, mixAmt: 0.35);
    y = modDelay(y, sr, baseMs: 2, depthMs: 1.8, rate: 2.5, feedback: 0.5, wet: 0.6, voices: 1);
    return _finish(y, sr);
  }),
  VoiceEffect('ghost', 'روح', 'creature', (x, sr) {
    var y = pitchShift(_clean(x, sr), sr, -2);
    y = filter(y, [Biquad.highpass(sr.toDouble(), 220)]);
    y = tremolo(vibrato(y, sr, 4.5, 0.5), sr, 3, 0.2);
    y = reverb(y, sr, size: 0.95, damp: 0.3, wet: 0.38, dry: 0.75, tail: 3.0, preDelay: 0.06);
    return _finish(y, sr);
  }),
  VoiceEffect('villain', 'شرور', 'creature', (x, sr) {
    var y = pitchShift(_clean(x, sr), sr, -3);
    y = saturate(filter(y, [Biquad.lowShelf(sr.toDouble(), 180, 4), Biquad.lowpass(sr.toDouble(), 6000)]), 1.8);
    y = reverb(y, sr, size: 0.7, damp: 0.7, wet: 0.2, tail: 1.5);
    return _finish(y, sr);
  }),
  // ───────── magic
  VoiceEffect('fairy', 'پری', 'magic', (x, sr) {
    var y = pitchShift(_clean(x, sr), sr, 6);
    y = modDelay(y, sr, baseMs: 12, depthMs: 4, rate: 1.2, wet: 0.5, voices: 3);
    y = filter(y, [Biquad.highShelf(sr.toDouble(), 6000, 5)]);
    y = reverb(y, sr, size: 0.85, damp: 0.2, wet: 0.3, tail: 2.0);
    return _finish(y, sr);
  }),
  VoiceEffect('angel', 'فرشته', 'magic', (x, sr) {
    final base = _clean(x, sr);
    var y = mix(base, pitchShift(base, sr, 12), 0.35);
    y = modDelay(y, sr, baseMs: 18, depthMs: 5, rate: 0.6, wet: 0.5, voices: 3);
    y = reverb(y, sr, size: 0.95, damp: 0.25, wet: 0.4, tail: 3.0, preDelay: 0.04);
    return _finish(y, sr);
  }),
  VoiceEffect('dream', 'رؤیا', 'magic', (x, sr) {
    var y = filter(_clean(x, sr), [Biquad.lowpass(sr.toDouble(), 5000)]);
    y = modDelay(y, sr, baseMs: 20, depthMs: 8, rate: 0.35, wet: 0.6, voices: 3);
    y = reverb(y, sr, size: 0.93, damp: 0.5, wet: 0.45, tail: 3.0, preDelay: 0.05);
    return _finish(y, sr);
  }),
  VoiceEffect('whisper_asmr', 'نجوای ای‌اس‌ام‌آر', 'magic', (x, sr) {
    var y = filter(_clean(x, sr), [Biquad.highpass(sr.toDouble(), 180), Biquad.highShelf(sr.toDouble(), 5000, 6), Biquad.peak(sr.toDouble(), 250, -3)]);
    y = compress(y, sr, thresholdDb: -28, ratio: 6, makeupDb: 10);
    y = addNoise(y, 0.002, seed: 4);
    return normalize(y, -2);
  }),
  VoiceEffect('idol', 'آیدل دیجیتال', 'magic', (x, sr) => idolFx(x, sr)),
  VoiceEffect('wizard', 'جادوگر', 'magic', (x, sr) {
    var y = pitchShift(_clean(x, sr), sr, -1);
    y = mix(y, echo(y, sr, 0.18, 0.4, 0.5, tail: 1.2), 0.5);
    y = reverb(y, sr, size: 0.88, damp: 0.4, wet: 0.35, tail: 2.2);
    return _finish(y, sr);
  }),
];

/// The "virtual idol" polish: a touch brighter, doubled and lightly quantised (vocaloid-like sheen).
Float32List idolFx(Float32List x, int sr) {
  var y = filter(_clean(x, sr), [Biquad.highShelf(sr.toDouble(), 3500, 5), Biquad.peak(sr.toDouble(), 300, -3)]);
  y = modDelay(y, sr, baseMs: 9, depthMs: 1.2, rate: 0.9, wet: 0.35, voices: 2);
  y = mix(y, bitcrush(y, sr, bits: 12, targetRate: 22050), 0.25, dryA: 0.85);
  y = reverb(y, sr, size: 0.55, damp: 0.3, wet: 0.14, tail: 0.9);
  return _finish(y, sr);
}

/// Small emotion/age colourings used by voices.json ("dsp" fields).
Float32List emotionFx(String id, Float32List x, int sr) {
  switch (id) {
    case 'tremble':
      return tremolo(vibrato(x, sr, 6.5, 0.35), sr, 7, 0.18);
    case 'breath':
      return normalize(compress(filter(x, [Biquad.highShelf(sr.toDouble(), 4500, 5)]), sr, thresholdDb: -26, ratio: 4, makeupDb: 6), -2);
    case 'wobble':
      return vibrato(x, sr, 1.3, 1.6);
    case 'aged':
      return tremolo(vibrato(filter(x, [Biquad.lowpass(sr.toDouble(), 7000)]), sr, 5.2, 0.45), sr, 5.2, 0.1);
    case 'idol':
      return idolFx(x, sr);
    default:
      return x;
  }
}

/// Product of the time scales of an effect chain ('emotion:*' colourings keep the timing).
double effectTimeScale(Iterable<String> chain) {
  var k = 1.0;
  for (final id in chain) {
    if (!id.startsWith('emotion:')) k *= effectById(id)?.timeScale ?? 1.0;
  }
  return k;
}

/// Mora timings [text, startMs, endMs] after an effect chain that changes the speech length.
List<(String, int, int)> scaleMoras(List<(String, int, int)> moras, double k) =>
    k == 1.0 ? moras : [for (final m in moras) (m.$1, (m.$2 * k).round(), (m.$3 * k).round())];

VoiceEffect? effectById(String id) {
  for (final e in kVoiceEffects) {
    if (e.id == id) return e;
  }
  return null;
}

const Map<String, String> kEffectGroupsFa = {
  'tech': 'فناوری',
  'space': 'فضا و مکان',
  'creature': 'موجودات',
  'magic': 'جادویی',
  'mood': 'حالت',
};
