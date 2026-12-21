// DSP building blocks for Crimson Noir's voice effects. Pure Dart (runs in an isolate on the phone and in
// tool/render_fx.dart in the sandbox). All functions take and return mono Float32List at a given rate.
import 'dart:math' as math;
import 'dart:typed_data';

const double _tau = 2 * math.pi;

/// RBJ biquad.
class Biquad {
  Biquad._(this.b0, this.b1, this.b2, this.a1, this.a2);
  final double b0, b1, b2, a1, a2;
  double _x1 = 0, _x2 = 0, _y1 = 0, _y2 = 0;

  factory Biquad.lowpass(double sr, double f, [double q = 0.707]) {
    final w = _tau * f / sr, c = math.cos(w), a = math.sin(w) / (2 * q);
    final a0 = 1 + a;
    return Biquad._((1 - c) / 2 / a0, (1 - c) / a0, (1 - c) / 2 / a0, -2 * c / a0, (1 - a) / a0);
  }
  factory Biquad.highpass(double sr, double f, [double q = 0.707]) {
    final w = _tau * f / sr, c = math.cos(w), a = math.sin(w) / (2 * q);
    final a0 = 1 + a;
    return Biquad._((1 + c) / 2 / a0, -(1 + c) / a0, (1 + c) / 2 / a0, -2 * c / a0, (1 - a) / a0);
  }
  factory Biquad.peak(double sr, double f, double gainDb, [double q = 1.0]) {
    final A = math.pow(10, gainDb / 40).toDouble();
    final w = _tau * f / sr, c = math.cos(w), a = math.sin(w) / (2 * q);
    final a0 = 1 + a / A;
    return Biquad._((1 + a * A) / a0, -2 * c / a0, (1 - a * A) / a0, -2 * c / a0, (1 - a / A) / a0);
  }
  factory Biquad.highShelf(double sr, double f, double gainDb) {
    final A = math.pow(10, gainDb / 40).toDouble();
    final w = _tau * f / sr, c = math.cos(w), s = math.sin(w);
    final al = s / 2 * math.sqrt(2);
    final sq = 2 * math.sqrt(A) * al;
    final a0 = (A + 1) - (A - 1) * c + sq;
    return Biquad._(A * ((A + 1) + (A - 1) * c + sq) / a0, -2 * A * ((A - 1) + (A + 1) * c) / a0, A * ((A + 1) + (A - 1) * c - sq) / a0,
        2 * ((A - 1) - (A + 1) * c) / a0, ((A + 1) - (A - 1) * c - sq) / a0);
  }
  factory Biquad.lowShelf(double sr, double f, double gainDb) {
    final A = math.pow(10, gainDb / 40).toDouble();
    final w = _tau * f / sr, c = math.cos(w), s = math.sin(w);
    final al = s / 2 * math.sqrt(2);
    final sq = 2 * math.sqrt(A) * al;
    final a0 = (A + 1) + (A - 1) * c + sq;
    return Biquad._(A * ((A + 1) - (A - 1) * c + sq) / a0, 2 * A * ((A - 1) - (A + 1) * c) / a0, A * ((A + 1) - (A - 1) * c - sq) / a0,
        -2 * ((A - 1) + (A + 1) * c) / a0, ((A + 1) + (A - 1) * c - sq) / a0);
  }

  double process(double x) {
    final y = b0 * x + b1 * _x1 + b2 * _x2 - a1 * _y1 - a2 * _y2;
    _x2 = _x1;
    _x1 = x;
    _y2 = _y1;
    _y1 = y;
    return y;
  }
}

Float32List filter(Float32List x, List<Biquad> chain) {
  final y = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    var v = x[i];
    for (final f in chain) {
      v = f.process(v);
    }
    y[i] = v;
  }
  return y;
}

Float32List bandpass(Float32List x, int sr, double lo, double hi, {int order = 2}) => filter(x, [
      for (var i = 0; i < order; i++) Biquad.highpass(sr.toDouble(), lo),
      for (var i = 0; i < order; i++) Biquad.lowpass(sr.toDouble(), hi),
    ]);

/// Pads with [seconds] of silence (room for reverb / echo tails).
Float32List pad(Float32List x, int sr, double seconds) {
  final y = Float32List(x.length + (seconds * sr).round());
  y.setAll(0, x);
  return y;
}

Float32List mix(Float32List a, Float32List b, double wetB, {double dryA = 1.0}) {
  final n = math.max(a.length, b.length);
  final y = Float32List(n);
  for (var i = 0; i < n; i++) {
    y[i] = (i < a.length ? a[i] * dryA : 0) + (i < b.length ? b[i] * wetB : 0);
  }
  return y;
}

Float32List gain(Float32List x, double g) {
  final y = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    y[i] = x[i] * g;
  }
  return y;
}

/// Peak-normalises to [targetDb] dBFS.
Float32List normalize(Float32List x, [double targetDb = -1.0]) {
  var p = 0.0;
  for (final v in x) {
    final a = v.abs();
    if (a > p) p = a;
  }
  if (p < 1e-6) return x;
  return gain(x, math.pow(10, targetDb / 20) / p);
}

/// Ring modulation with a sine carrier; [mixAmt] 1 = fully modulated.
Float32List ringMod(Float32List x, int sr, double hz, {double mixAmt = 1.0}) {
  final y = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    final m = math.sin(_tau * hz * i / sr);
    y[i] = x[i] * (1 - mixAmt) + x[i] * m * mixAmt;
  }
  return y;
}

/// Amplitude tremolo.
Float32List tremolo(Float32List x, int sr, double hz, double depth) {
  final y = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    y[i] = x[i] * (1 - depth * (0.5 + 0.5 * math.sin(_tau * hz * i / sr)));
  }
  return y;
}

/// Bit depth + sample-rate reduction.
Float32List bitcrush(Float32List x, int sr, {int bits = 8, int targetRate = 8000}) {
  final y = Float32List(x.length);
  final step = math.max(1, (sr / targetRate).round());
  final q = math.pow(2, bits - 1).toDouble();
  double hold = 0;
  for (var i = 0; i < x.length; i++) {
    if (i % step == 0) hold = (x[i] * q).round() / q;
    y[i] = hold;
  }
  return y;
}

/// Soft (tanh) saturation with pre-gain [drive].
Float32List saturate(Float32List x, double drive) {
  final y = Float32List(x.length);
  final norm = 1 / _tanh(drive);
  for (var i = 0; i < x.length; i++) {
    y[i] = _tanh(x[i] * drive) * norm;
  }
  return y;
}

/// Hard clip at [level] then rescale.
Float32List hardClip(Float32List x, double level) {
  final y = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    y[i] = x[i].clamp(-level, level) / level;
  }
  return y;
}

double _tanh(double v) {
  final e = math.exp(2 * v.clamp(-20.0, 20.0));
  return (e - 1) / (e + 1);
}

/// Feedback echo (delay in seconds).
Float32List echo(Float32List x, int sr, double delay, double feedback, double wet, {double tail = 1.5, double damp = 4000}) {
  final d = (delay * sr).round();
  final y = pad(x, sr, tail);
  final lp = Biquad.lowpass(sr.toDouble(), damp);
  final buf = Float32List(y.length);
  for (var i = 0; i < y.length; i++) {
    final delayed = i >= d ? buf[i - d] : 0.0;
    final inp = i < x.length ? x[i] : 0.0;
    buf[i] = inp + lp.process(delayed) * feedback;
    y[i] = inp + delayed * wet;
  }
  return y;
}

/// Freeverb-style reverb (8 combs + 4 allpasses), mono. [size] 0..1 room size, [damp] 0..1.
Float32List reverb(Float32List x, int sr, {double size = 0.7, double damp = 0.4, double wet = 0.35, double dry = 1.0, double tail = 2.0, double preDelay = 0.02, double lowCut = 200}) {
  final scale = sr / 44100.0;
  const combT = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617];
  const apT = [556, 441, 341, 225];
  final inp = pad(x, sr, tail);
  // keep the tail clear: no rumble into the tank
  final src = filter(inp, [Biquad.highpass(sr.toDouble(), lowCut)]);
  final pd = (preDelay * sr).round();
  final fb = 0.7 + 0.28 * size;
  final out = Float32List(inp.length);
  final combs = [for (final t in combT) Float32List((t * scale).round())];
  final ci = List<int>.filled(8, 0);
  final cf = List<double>.filled(8, 0);
  final aps = [for (final t in apT) Float32List((t * scale).round())];
  final ai = List<int>.filled(4, 0);
  for (var i = 0; i < inp.length; i++) {
    final v = (i >= pd ? src[i - pd] : 0.0) * 0.015;
    var acc = 0.0;
    for (var c = 0; c < 8; c++) {
      final b = combs[c];
      final o = b[ci[c]];
      cf[c] = o * (1 - damp) + cf[c] * damp;
      b[ci[c]] = v + cf[c] * fb;
      if (++ci[c] >= b.length) ci[c] = 0;
      acc += o;
    }
    for (var a = 0; a < 4; a++) {
      final b = aps[a];
      final o = b[ai[a]];
      b[ai[a]] = acc + o * 0.5;
      acc = o - acc;
      if (++ai[a] >= b.length) ai[a] = 0;
    }
    out[i] = inp[i] * dry + acc * wet;
  }
  return out;
}

/// Chorus / flanger: modulated delay line.
Float32List modDelay(Float32List x, int sr, {double baseMs = 15, double depthMs = 5, double rate = 0.8, double feedback = 0.0, double wet = 0.5, int voices = 2}) {
  final maxD = ((baseMs + depthMs) * sr / 1000).ceil() + 2;
  final buf = Float32List(maxD + 1);
  var w = 0;
  final y = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    var acc = 0.0;
    for (var v = 0; v < voices; v++) {
      final d = (baseMs + depthMs * math.sin(_tau * rate * i / sr + v * math.pi / voices)) * sr / 1000;
      var rp = w - d;
      while (rp < 0) {
        rp += buf.length;
      }
      final i0 = rp.floor() % buf.length, i1 = (i0 + 1) % buf.length;
      final f = rp - rp.floor();
      acc += buf[i0] * (1 - f) + buf[i1] * f;
    }
    acc /= voices;
    buf[w] = x[i] + acc * feedback;
    w = (w + 1) % buf.length;
    y[i] = x[i] + acc * wet;
  }
  return y;
}

/// Linear-interpolation resampling by [ratio] (output length = input length / ratio).
Float32List resample(Float32List x, double ratio) {
  final n = (x.length / ratio).floor();
  final y = Float32List(n);
  for (var i = 0; i < n; i++) {
    final p = i * ratio;
    final i0 = p.floor();
    final f = p - i0;
    final a = i0 < x.length ? x[i0] : 0.0;
    final b = i0 + 1 < x.length ? x[i0 + 1] : 0.0;
    y[i] = a * (1 - f) + b * f;
  }
  return y;
}

/// WSOLA time stretch: output is [factor] times as long, pitch unchanged.
Float32List timeStretch(Float32List x, int sr, double factor) {
  if ((factor - 1).abs() < 1e-3) return x;
  final win = (0.040 * sr).round() & ~1;
  final hop = win ~/ 2;
  final tol = (0.010 * sr).round();
  final outLen = (x.length * factor).round() + win;
  final y = Float32List(outLen);
  final wsum = Float32List(outLen);
  final w = Float32List(win);
  for (var i = 0; i < win; i++) {
    w[i] = 0.5 - 0.5 * math.cos(_tau * i / win);
  }
  var outPos = 0;
  var prevIn = 0;
  while (outPos + win < outLen) {
    final ideal = (outPos / factor).round();
    var best = ideal;
    if (outPos > 0) {
      // natural continuation of the previous frame
      final nat = prevIn + hop;
      var bestC = -1e30;
      for (var k = -tol; k <= tol; k += 2) {
        final c0 = ideal + k;
        if (c0 < 0 || c0 + win >= x.length) continue;
        var c = 0.0;
        for (var j = 0; j < hop; j += 2) {
          final a = nat + j < x.length ? x[nat + j] : 0.0;
          c += a * x[c0 + j];
        }
        if (c > bestC) {
          bestC = c;
          best = c0;
        }
      }
    }
    if (best + win >= x.length) break;
    for (var j = 0; j < win; j++) {
      y[outPos + j] += x[best + j] * w[j];
      wsum[outPos + j] += w[j];
    }
    prevIn = best;
    outPos += hop;
  }
  for (var i = 0; i < outLen; i++) {
    if (wsum[i] > 1e-3) y[i] /= wsum[i];
  }
  final n = math.min(outLen, (x.length * factor).round());
  return Float32List.sublistView(y, 0, n);
}

/// Pitch shift by [semitones] keeping duration (time-stretch then resample). Formants move with pitch,
/// which is exactly what giant / monster / chipmunk / fairy voices want.
Float32List pitchShift(Float32List x, int sr, double semitones) {
  if (semitones.abs() < 0.01) return x;
  final r = math.pow(2, semitones / 12).toDouble();
  final stretched = timeStretch(x, sr, r);
  final y = resample(stretched, r);
  return y;
}

/// Reverses each [chunkMs] slice (used for glitch); deterministic.
Float32List stutter(Float32List x, int sr, {double sliceMs = 70, int every = 5, int repeats = 2, int seed = 7}) {
  final slice = (sliceMs * sr / 1000).round();
  final out = <double>[];
  var k = 0;
  final rnd = math.Random(seed);
  for (var s = 0; s < x.length; s += slice) {
    final e = math.min(x.length, s + slice);
    final seg = x.sublist(s, e);
    final glitch = k % every == every - 1 && rnd.nextDouble() < 0.9;
    final times = glitch ? repeats + 1 : 1;
    for (var t = 0; t < times; t++) {
      out.addAll(seg);
    }
    k++;
  }
  return Float32List.fromList(out);
}

/// Deterministic low-level noise (hiss / crackle), added at [level] (linear).
Float32List addNoise(Float32List x, double level, {int seed = 3, double crackle = 0}) {
  final rnd = math.Random(seed);
  final y = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    var n = (rnd.nextDouble() * 2 - 1) * level;
    if (crackle > 0 && rnd.nextDouble() < crackle) n += (rnd.nextDouble() * 2 - 1) * 0.25;
    y[i] = x[i] + n;
  }
  return y;
}

/// 50/60 Hz mains hum.
Float32List hum(Float32List x, int sr, double hz, double level) {
  final y = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    y[i] = x[i] + level * (math.sin(_tau * hz * i / sr) + 0.3 * math.sin(_tau * 3 * hz * i / sr));
  }
  return y;
}

/// Vibrato (pitch wobble) via modulated delay, fully wet.
Float32List vibrato(Float32List x, int sr, double rate, double depthMs) {
  return modDelay(x, sr, baseMs: depthMs + 1, depthMs: depthMs, rate: rate, wet: 1.0, voices: 1).let((y) {
    // remove the dry part modDelay adds: y = x + wet*delayed → delayed = y - x
    final out = Float32List(y.length);
    for (var i = 0; i < y.length; i++) {
      out[i] = y[i] - x[i];
    }
    return out;
  });
}

/// Simple feed-forward compressor (peak, fast attack) to keep effects loud and clear.
Float32List compress(Float32List x, int sr, {double thresholdDb = -18, double ratio = 4, double attackMs = 3, double releaseMs = 80, double makeupDb = 6}) {
  final at = math.exp(-1 / (attackMs * sr / 1000));
  final rt = math.exp(-1 / (releaseMs * sr / 1000));
  var env = 0.0;
  final y = Float32List(x.length);
  final mk = math.pow(10, makeupDb / 20);
  for (var i = 0; i < x.length; i++) {
    final a = x[i].abs();
    env = a > env ? at * env + (1 - at) * a : rt * env + (1 - rt) * a;
    final db = 20 * math.log(env + 1e-9) / math.ln10;
    final over = db - thresholdDb;
    final g = over > 0 ? math.pow(10, -over * (1 - 1 / ratio) / 20) : 1.0;
    y[i] = x[i] * g * mk;
  }
  return y;
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
