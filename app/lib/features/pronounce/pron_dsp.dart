// Signal processing for the pronunciation check, all on the device (pure Dart, no plugin):
//  • resample16k — any WAV rate (VOICEVOX 24 kHz, Piper 22.05 kHz, the mic 16 kHz) → 16 kHz.
//  • trimSilence — drops the quiet start and end (energy relative to the loudest frame).
//  • yinPitch    — F0 per 10 ms frame with the YIN method (de Cheveigné & Kawahara 2002): difference function,
//                  cumulative-mean normalisation, absolute threshold, parabolic refinement. 0 = unvoiced.
//  • mfcc        — 12 mel-cepstral coefficients per 10 ms frame (25 ms Hamming window, 26 mel bands), mean-normalised;
//                  what the two recordings are aligned on.
//  • dtw         — dynamic time warping between the reference and the learner's frames → the frame-to-frame path.
// Limits (said in the UI too): a quiet room and a clear take are needed; YIN can halve/double the pitch on creaky or
// whispered voice; DTW aligns on sound shape, so a very different sentence still gets "aligned" (the transcript
// match catches that).
import 'dart:math' as math;
import 'dart:typed_data';

const int kSr = 16000;
const int kHop = 160; // 10 ms
const int kWin = 400; // 25 ms
const double kFrameMs = 10;

Float32List resample16k(Float32List x, int rate) {
  if (rate == kSr || x.isEmpty) return x;
  final n = (x.length * kSr / rate).floor();
  final out = Float32List(n);
  final step = rate / kSr;
  for (var i = 0; i < n; i++) {
    final t = i * step;
    final k = t.floor();
    final f = t - k;
    final a = x[math.min(k, x.length - 1)], b = x[math.min(k + 1, x.length - 1)];
    out[i] = a + (b - a) * f;
  }
  return out;
}

/// Frame energies (RMS per 10 ms hop over a 25 ms window).
Float64List frameRms(Float32List x) {
  final n = x.length < kWin ? 0 : 1 + (x.length - kWin) ~/ kHop;
  final out = Float64List(n);
  for (var f = 0; f < n; f++) {
    var s = 0.0;
    final o = f * kHop;
    for (var i = 0; i < kWin; i++) {
      final v = x[o + i];
      s += v * v;
    }
    out[f] = math.sqrt(s / kWin);
  }
  return out;
}

/// (start sample, end sample) of the spoken part: frames above 6% of the loudest frame's RMS (and above a floor),
/// with 50 ms kept on each side.
(int, int) speechBounds(Float32List x) {
  final e = frameRms(x);
  if (e.isEmpty) return (0, x.length);
  final peak = e.reduce(math.max);
  final thr = math.max(peak * 0.06, 0.004);
  var a = 0, b = e.length - 1;
  while (a < e.length && e[a] < thr) {
    a++;
  }
  while (b > a && e[b] < thr) {
    b--;
  }
  if (a >= e.length) return (0, 0);
  final s = math.max(0, (a - 5) * kHop);
  final t = math.min(x.length, (b + 5) * kHop + kWin);
  return (s, t);
}

/// YIN F0 per 10 ms frame, Hz (0 = unvoiced). [minHz]/[maxHz] cover adult and child voices.
Float64List yinPitch(Float32List x0, {double minHz = 65, double maxHz = 520, double threshold = 0.15}) {
  final tauMax = (kSr / minHz).ceil();
  final tauMin = (kSr / maxHz).floor();
  const w = 480; // 30 ms integration window
  // one value per 10 ms hop of the WHOLE signal (the same frames as [frameRms]/[mfcc]): pad the end with silence so
  // the last syllable gets its pitch too
  final frames = x0.length < kWin ? 0 : 1 + (x0.length - kWin) ~/ kHop;
  final x = Float32List(frames == 0 ? 0 : (frames - 1) * kHop + w + tauMax + 1)..setRange(0, math.min(x0.length, frames == 0 ? 0 : (frames - 1) * kHop + w + tauMax + 1), x0);
  final n = frames;
  final out = Float64List(n);
  final d = Float64List(tauMax + 1);
  final e = frameRms(x0);
  final peak = e.isEmpty ? 0.0 : e.reduce(math.max);
  for (var f = 0; f < n; f++) {
    final o = f * kHop;
    // quiet frames are unvoiced
    final fe = f < e.length ? e[f] : 0.0;
    if (fe < math.max(peak * 0.05, 0.003)) continue;
    d[0] = 0;
    for (var tau = 1; tau <= tauMax; tau++) {
      var s = 0.0;
      for (var j = 0; j < w; j++) {
        final diff = x[o + j] - x[o + j + tau];
        s += diff * diff;
      }
      d[tau] = s;
    }
    // cumulative mean normalised difference
    var run = 0.0;
    var best = -1;
    final cm = Float64List(tauMax + 1)..[0] = 1;
    for (var tau = 1; tau <= tauMax; tau++) {
      run += d[tau];
      cm[tau] = run == 0 ? 1 : d[tau] * tau / run;
    }
    for (var tau = tauMin; tau <= tauMax; tau++) {
      if (cm[tau] < threshold) {
        while (tau + 1 <= tauMax && cm[tau + 1] < cm[tau]) {
          tau++;
        }
        best = tau;
        break;
      }
    }
    if (best < 0) continue;
    // parabolic interpolation around the minimum
    var t = best.toDouble();
    if (best > 1 && best < tauMax) {
      final a = cm[best - 1], b = cm[best], c = cm[best + 1];
      final den = a - 2 * b + c;
      if (den.abs() > 1e-12) t = best + 0.5 * (a - c) / den;
    }
    out[f] = kSr / t;
  }
  return out;
}

/// Removes single-frame octave jumps and isolated voiced/unvoiced blips (median of 5 over voiced neighbours).
Float64List smoothPitch(Float64List f0) {
  final out = Float64List.fromList(f0);
  for (var i = 0; i < f0.length; i++) {
    if (f0[i] <= 0) continue;
    final win = [for (var k = i - 2; k <= i + 2; k++) if (k >= 0 && k < f0.length && f0[k] > 0) f0[k]]..sort();
    if (win.length < 2) {
      out[i] = 0; // an isolated voiced frame is noise
      continue;
    }
    out[i] = win[win.length ~/ 2];
  }
  return out;
}

// ------------------------------------------------------------------------------------------------ MFCC

void _fft(Float64List re, Float64List im) {
  final n = re.length;
  for (var i = 1, j = 0; i < n; i++) {
    var bit = n >> 1;
    for (; j & bit != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      var t = re[i];
      re[i] = re[j];
      re[j] = t;
      t = im[i];
      im[i] = im[j];
      im[j] = t;
    }
  }
  for (var len = 2; len <= n; len <<= 1) {
    final ang = -2 * math.pi / len;
    final wr = math.cos(ang), wi = math.sin(ang);
    for (var i = 0; i < n; i += len) {
      var cr = 1.0, ci = 0.0;
      for (var k = 0; k < len ~/ 2; k++) {
        final ar = re[i + k], ai = im[i + k];
        final br = re[i + k + len ~/ 2] * cr - im[i + k + len ~/ 2] * ci;
        final bi = re[i + k + len ~/ 2] * ci + im[i + k + len ~/ 2] * cr;
        re[i + k] = ar + br;
        im[i + k] = ai + bi;
        re[i + k + len ~/ 2] = ar - br;
        im[i + k + len ~/ 2] = ai - bi;
        final nr = cr * wr - ci * wi;
        ci = cr * wi + ci * wr;
        cr = nr;
      }
    }
  }
}

double _mel(double hz) => 2595 * math.log(1 + hz / 700) / math.ln10;
double _hz(double mel) => 700 * (math.pow(10, mel / 2595) - 1);

List<Float64List>? _melBank;
List<Float64List> _bank() {
  if (_melBank != null) return _melBank!;
  const nfft = 512, bands = 26;
  final lo = _mel(60), hi = _mel(7600);
  final pts = [for (var i = 0; i < bands + 2; i++) _hz(lo + (hi - lo) * i / (bands + 1)) * nfft / kSr];
  return _melBank = [
    for (var b = 0; b < bands; b++)
      Float64List.fromList([
        for (var k = 0; k <= nfft ~/ 2; k++)
          k < pts[b] || k > pts[b + 2] ? 0 : (k <= pts[b + 1] ? (k - pts[b]) / (pts[b + 1] - pts[b]) : (pts[b + 2] - k) / (pts[b + 2] - pts[b + 1])),
      ]),
  ];
}

/// 12 MFCCs per frame (c1..c12), mean-normalised over the utterance.
List<Float64List> mfcc(Float32List x) {
  const nfft = 512, nc = 12;
  final bank = _bank();
  final n = x.length < kWin ? 0 : 1 + (x.length - kWin) ~/ kHop;
  final ham = Float64List.fromList([for (var i = 0; i < kWin; i++) 0.54 - 0.46 * math.cos(2 * math.pi * i / (kWin - 1))]);
  final out = <Float64List>[];
  final re = Float64List(nfft), im = Float64List(nfft);
  final logE = Float64List(bank.length);
  for (var f = 0; f < n; f++) {
    final o = f * kHop;
    for (var i = 0; i < nfft; i++) {
      if (i < kWin) {
        final prev = o + i > 0 ? x[o + i - 1] : 0.0;
        re[i] = (x[o + i] - 0.97 * prev) * ham[i];
      } else {
        re[i] = 0;
      }
      im[i] = 0;
    }
    _fft(re, im);
    for (var b = 0; b < bank.length; b++) {
      var s = 0.0;
      final w = bank[b];
      for (var k = 0; k <= nfft ~/ 2; k++) {
        if (w[k] == 0) continue;
        s += w[k] * (re[k] * re[k] + im[k] * im[k]);
      }
      logE[b] = math.log(s + 1e-10);
    }
    final c = Float64List(nc);
    for (var k = 1; k <= nc; k++) {
      var s = 0.0;
      for (var b = 0; b < bank.length; b++) {
        s += logE[b] * math.cos(math.pi * k * (b + 0.5) / bank.length);
      }
      c[k - 1] = s;
    }
    out.add(c);
  }
  if (out.isEmpty) return out;
  final mean = Float64List(nc);
  for (final c in out) {
    for (var k = 0; k < nc; k++) {
      mean[k] += c[k] / out.length;
    }
  }
  for (final c in out) {
    for (var k = 0; k < nc; k++) {
      c[k] -= mean[k];
    }
  }
  return out;
}

// ------------------------------------------------------------------------------------------------ DTW

/// DTW path (reference frame, learner frame), start to end. Steps (1,0) (0,1) (1,1).
List<(int, int)> dtw(List<Float64List> a, List<Float64List> b) {
  final n = a.length, m = b.length;
  if (n == 0 || m == 0) return const [];
  double dist(Float64List p, Float64List q) {
    var s = 0.0;
    for (var k = 0; k < p.length; k++) {
      final d = p[k] - q[k];
      s += d * d;
    }
    return math.sqrt(s);
  }

  final cost = List.generate(n, (_) => Float64List(m));
  for (var i = 0; i < n; i++) {
    for (var j = 0; j < m; j++) {
      final d = dist(a[i], b[j]);
      if (i == 0 && j == 0) {
        cost[i][j] = d;
      } else {
        var best = double.infinity;
        if (i > 0) best = math.min(best, cost[i - 1][j]);
        if (j > 0) best = math.min(best, cost[i][j - 1]);
        if (i > 0 && j > 0) best = math.min(best, cost[i - 1][j - 1]);
        cost[i][j] = d + best;
      }
    }
  }
  final path = <(int, int)>[];
  var i = n - 1, j = m - 1;
  path.add((i, j));
  while (i > 0 || j > 0) {
    if (i == 0) {
      j--;
    } else if (j == 0) {
      i--;
    } else {
      final d = cost[i - 1][j - 1], u = cost[i - 1][j], l = cost[i][j - 1];
      if (d <= u && d <= l) {
        i--;
        j--;
      } else if (u <= l) {
        i--;
      } else {
        j--;
      }
    }
    path.add((i, j));
  }
  return path.reversed.toList();
}

/// For each reference frame, the learner frames DTW matched to it (min, max).
List<(int, int)> refToUser(List<(int, int)> path, int refFrames) {
  final lo = List<int>.filled(refFrames, 1 << 30), hi = List<int>.filled(refFrames, -1);
  for (final (i, j) in path) {
    if (i >= refFrames) continue;
    lo[i] = math.min(lo[i], j);
    hi[i] = math.max(hi[i], j);
  }
  return [for (var i = 0; i < refFrames; i++) (hi[i] < 0 ? 0 : lo[i], math.max(hi[i], 0))];
}

double median(Iterable<double> v) {
  final l = v.toList()..sort();
  if (l.isEmpty) return 0;
  return l.length.isOdd ? l[l.length ~/ 2] : (l[l.length ~/ 2 - 1] + l[l.length ~/ 2]) / 2;
}

/// Hz → semitones relative to [ref] Hz.
double semitones(double hz, double ref) => hz <= 0 || ref <= 0 ? 0 : 12 * math.log(hz / ref) / math.ln2;
