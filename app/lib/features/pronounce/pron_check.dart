// The pronunciation check «بگو و مقایسه کن» / 「まねして言う」 — what is measured and how (all on the device):
//  1) SOUNDS — the phone's speech recognizer writes what it understood; Japanese is turned into kana moras
//     (the reference's own mora list when VOICEVOX made it, else the app's dictionary reading) and Persian into
//     letters; the two sequences are aligned (edit distance) so each wrong / missing / extra mora or letter is shown.
//  2) LENGTH — the learner's recording is aligned with the reference recording (MFCC + DTW). For Japanese every
//     reference mora has real start/end times (VOICEVOX), so each mora's length is compared after taking the overall
//     speaking speed out: long vowels, small っ and ん must keep their full mora. Persian has no per-letter times, so
//     the reference is cut at its own energy dips (syllable-like parts) and those are compared.
//  3) PITCH — F0 of both recordings (YIN). Japanese: per-mora pitch in semitones; every rise/fall of the reference
//     accent (VOICEVOX accent phrases when available, else the reference's own pitch) must also rise/fall in the
//     take; devoiced vowels are checked for voicing. Persian: the pitch line plus which part is the most prominent
//     (stress) are compared.
// Honest limits: the recognizer writes WORDS (so a sound it could guess from context can be hidden), Persian short
// vowels and ezafe are not written so only the length/pitch parts and the AI can hear them, and ق/غ are one sound
// in today's standard Persian (the recognizer cannot tell them apart; it is not marked as an error).
import 'dart:math' as math;
import 'dart:typed_data';

import 'pron_dsp.dart';

// ------------------------------------------------------------------------------------------------ sounds

enum CellStatus { ok, wrong, missing, extra }

class SoundCell {
  const SoundCell(this.target, this.heard, this.status, {this.kind = ''});
  final String target; // '' for an extra
  final String heard; // '' for a missing
  final CellStatus status;
  /// ja: long | sokuon | n | ''  · fa: long_vowel | kh | qgh | ''
  final String kind;
}

const _smallKana = 'ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ';

String toHiragana(String s) => String.fromCharCodes([for (final r in s.runes) (r >= 0x30a1 && r <= 0x30f6) ? r - 0x60 : r]);

/// Kana → moras (hiragana); small ゃ… join the mora before; っ ん ー are moras of their own; anything else dropped.
List<String> kanaMoras(String kana) {
  final out = <String>[];
  for (final ch in toHiragana(kana).split('')) {
    final r = ch.runes.first;
    final isKana = (r >= 0x3041 && r <= 0x3096) || ch == 'ー';
    if (!isKana) continue;
    if (_smallKana.contains(ch) && out.isNotEmpty && ch != 'っ') {
      out[out.length - 1] = out.last + ch;
    } else {
      out.add(ch);
    }
  }
  return out;
}

const _vowelOf = {
  'あ': 'a', 'か': 'a', 'が': 'a', 'さ': 'a', 'ざ': 'a', 'た': 'a', 'だ': 'a', 'な': 'a', 'は': 'a', 'ば': 'a', 'ぱ': 'a', 'ま': 'a', 'や': 'a', 'ら': 'a', 'わ': 'a',
  'い': 'i', 'き': 'i', 'ぎ': 'i', 'し': 'i', 'じ': 'i', 'ち': 'i', 'ぢ': 'i', 'に': 'i', 'ひ': 'i', 'び': 'i', 'ぴ': 'i', 'み': 'i', 'り': 'i',
  'う': 'u', 'く': 'u', 'ぐ': 'u', 'す': 'u', 'ず': 'u', 'つ': 'u', 'づ': 'u', 'ぬ': 'u', 'ふ': 'u', 'ぶ': 'u', 'ぷ': 'u', 'む': 'u', 'ゆ': 'u', 'る': 'u',
  'え': 'e', 'け': 'e', 'げ': 'e', 'せ': 'e', 'ぜ': 'e', 'て': 'e', 'で': 'e', 'ね': 'e', 'へ': 'e', 'べ': 'e', 'ぺ': 'e', 'め': 'e', 'れ': 'e',
  'お': 'o', 'こ': 'o', 'ご': 'o', 'そ': 'o', 'ぞ': 'o', 'と': 'o', 'ど': 'o', 'の': 'o', 'ほ': 'o', 'ぼ': 'o', 'ぽ': 'o', 'も': 'o', 'よ': 'o', 'ろ': 'o', 'を': 'o',
};

String moraVowel(String m) {
  if (m.isEmpty) return '';
  final last = m.lastChar;
  if ('ゃ' == last || 'ャ' == last) return 'a';
  if ('ゅ' == last) return 'u';
  if ('ょ' == last) return 'o';
  return _vowelOf[m.substring(0, 1)] ?? '';
}

/// The Japanese special moras: long (ー, or a bare vowel that lengthens the one before: おう, えい, ああ…), small っ, ん.
String jaMoraKind(List<String> moras, int i) {
  final m = moras[i];
  if (m == 'っ') return 'sokuon';
  if (m == 'ん') return 'n';
  if (m == 'ー') return 'long';
  if (i > 0 && const {'あ', 'い', 'う', 'え', 'お'}.contains(m)) {
    final pv = moraVowel(moras[i - 1]);
    final v = _vowelOf[m];
    if (pv.isNotEmpty && (pv == v || (pv == 'e' && v == 'i') || (pv == 'o' && v == 'u'))) return 'long';
  }
  return '';
}

extension on String {
  String get lastChar => isEmpty ? '' : substring(length - 1);
}

/// Edit-distance alignment of two unit lists (substitution, deletion = missing, insertion = extra).
List<(String, String, CellStatus)> alignUnits(List<String> t, List<String> h, {bool Function(String, String)? same}) {
  final eq = same ?? (a, b) => a == b;
  final n = t.length, m = h.length;
  final d = List.generate(n + 1, (i) => List<int>.filled(m + 1, 0));
  for (var i = 0; i <= n; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= m; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= m; j++) {
      d[i][j] = math.min(math.min(d[i - 1][j] + 1, d[i][j - 1] + 1), d[i - 1][j - 1] + (eq(t[i - 1], h[j - 1]) ? 0 : 1));
    }
  }
  final out = <(String, String, CellStatus)>[];
  var i = n, j = m;
  while (i > 0 || j > 0) {
    if (i > 0 && j > 0 && d[i][j] == d[i - 1][j - 1] + (eq(t[i - 1], h[j - 1]) ? 0 : 1)) {
      out.add((t[i - 1], h[j - 1], eq(t[i - 1], h[j - 1]) ? CellStatus.ok : CellStatus.wrong));
      i--;
      j--;
    } else if (i > 0 && d[i][j] == d[i - 1][j] + 1) {
      out.add((t[i - 1], '', CellStatus.missing));
      i--;
    } else {
      out.add(('', h[j - 1], CellStatus.extra));
      j--;
    }
  }
  return out.reversed.toList();
}

/// Japanese: target moras vs the moras of what the recognizer wrote.
List<SoundCell> japaneseSounds(List<String> target, List<String> heard) {
  final al = alignUnits(target, heard, same: (a, b) => a == b || (a == 'ー' && b.length == 1 && _vowelOf.containsKey(b) && 'あいうえお'.contains(b)) || (b == 'ー' && 'あいうえお'.contains(a)));
  final out = <SoundCell>[];
  var ti = 0;
  for (final (t, h, s) in al) {
    final kind = s == CellStatus.extra ? '' : jaMoraKind(target, ti);
    if (s != CellStatus.extra) ti++;
    out.add(SoundCell(t, h, s, kind: kind));
  }
  return out;
}

// Persian letters (after spelling-only normalisation).
const _faHomophones = [
  {'ق', 'غ'},
  {'ح', 'ه'},
  {'ث', 'س', 'ص'},
  {'ذ', 'ز', 'ض', 'ظ'},
  {'ت', 'ط'},
  {'ا', 'آ', 'ع', 'ء', 'أ', 'إ'},
];

/// Persian text → letters (no spaces, ZWNJ, diacritics or punctuation; ي ك ة normalised).
List<String> faLetters(String s) {
  final t = s
      .replaceAll('ي', 'ی')
      .replaceAll('ى', 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll('ة', 'ه')
      .replaceAll('ۀ', 'ه')
      .replaceAll(RegExp(r'[\u064b-\u065f\u0670\u200c\u200d\u0640]'), '');
  return [for (final ch in t.split('')) if (RegExp(r'[\u0621-\u063a\u0641-\u064a\u067e\u0686\u0698\u06a9\u06af\u06cc\u0622]').hasMatch(ch)) ch];
}

bool faSameSound(String a, String b) => a == b || _faHomophones.any((g) => g.contains(a) && g.contains(b));

String faLetterKind(String t, String h) {
  if (t == 'خ' || h == 'خ') return 'kh';
  if (const {'ا', 'آ', 'و', 'ی'}.contains(t)) return 'long_vowel';
  if (t == 'ق' || t == 'غ') return 'qgh';
  return '';
}

/// Persian: target letters vs the letters of what the recognizer wrote (homophone spellings count as the same sound).
List<SoundCell> persianSounds(String target, String heard) {
  final al = alignUnits(faLetters(target), faLetters(heard), same: faSameSound);
  return [for (final (t, h, s) in al) SoundCell(t, h, s, kind: s == CellStatus.extra ? '' : faLetterKind(t, h))];
}

double? soundsScore(List<SoundCell> cells) {
  final target = cells.where((c) => c.status != CellStatus.extra).length;
  if (target == 0) return null;
  final ok = cells.where((c) => c.status == CellStatus.ok).length;
  final extra = cells.where((c) => c.status == CellStatus.extra).length;
  return (100 * math.max(0, ok - extra * 0.5) / target).clamp(0, 100).toDouble();
}

// ------------------------------------------------------------------------------------------------ acoustics

/// One measured part of the reference (a Japanese mora, or a Persian syllable-like part).
class PartTiming {
  PartTiming({required this.label, required this.refStart, required this.refEnd, required this.ratio, this.kind = '', this.refSt, this.userSt, this.refHigh, this.userDir, this.refDir, this.voicedUser = 0, this.voicedRef = 0, this.devoiced = false, this.prominenceRef = 0, this.prominenceUser = 0});
  final String label;
  final int refStart, refEnd; // reference frames (10 ms)
  /// learner length / reference length, with the overall speaking speed taken out (1 = same).
  final double ratio;
  final String kind; // ja: long | sokuon | n | '' · fa: ''
  final double? refSt, userSt; // median pitch, semitones from each speaker's own median
  final bool? refHigh; // Tokyo accent H/L (ja)
  /// pitch move INTO this part from the one before: 1 up, -1 down, 0 flat, null = not measurable
  final int? userDir, refDir;
  final double voicedUser, voicedRef; // fraction of voiced frames
  final bool devoiced; // the reference devoices this vowel (VOICEVOX)
  final double prominenceRef, prominenceUser; // fa: energy + pitch prominence (z-scores)
  bool lengthFlag = false;
  bool pitchFlag = false;
  bool voicingFlag = false;
  bool stressFlag = false;
}

class AcousticResult {
  AcousticResult({required this.parts, required this.refCurve, required this.userCurve, required this.length, required this.pitch, required this.refMs, required this.userMs, this.stress});
  final List<PartTiming> parts;
  /// semitones per reference frame (NaN = unvoiced); the learner's curve is mapped onto the reference time by DTW.
  final List<double> refCurve, userCurve;
  final double length; // 0..100
  final double pitch; // 0..100 (fa: pitch line and stress together)
  final double? stress; // fa only
  final int refMs, userMs;
}

int _dir(double? a, double? b, double thr) {
  if (a == null || b == null) return 2; // unknown marker
  final d = b - a;
  if (d > thr) return 1;
  if (d < -thr) return -1;
  return 0;
}

double _corr(List<double> a, List<double> b) {
  if (a.length < 3) return 0;
  final ma = a.reduce((x, y) => x + y) / a.length, mb = b.reduce((x, y) => x + y) / b.length;
  var sab = 0.0, saa = 0.0, sbb = 0.0;
  for (var i = 0; i < a.length; i++) {
    sab += (a[i] - ma) * (b[i] - mb);
    saa += (a[i] - ma) * (a[i] - ma);
    sbb += (b[i] - mb) * (b[i] - mb);
  }
  if (saa < 1e-9 || sbb < 1e-9) return 0;
  return sab / math.sqrt(saa * sbb);
}

/// Splits the reference into syllable-like parts at energy dips (Persian, no per-letter timings).
List<(int, int)> energySegments(Float64List e) {
  if (e.isEmpty) return const [];
  final sm = Float64List(e.length);
  for (var i = 0; i < e.length; i++) {
    var s = 0.0, n = 0;
    for (var k = i - 3; k <= i + 3; k++) {
      if (k >= 0 && k < e.length) {
        s += e[k];
        n++;
      }
    }
    sm[i] = s / n;
  }
  final peak = sm.reduce(math.max);
  final cuts = <int>[0];
  for (var i = 8; i < sm.length - 8; i++) {
    final isMin = sm[i] <= sm[i - 1] && sm[i] <= sm[i + 1];
    if (!isMin) continue;
    final left = sm.sublist(math.max(0, i - 12), i).reduce(math.max), right = sm.sublist(i + 1, math.min(sm.length, i + 13)).reduce(math.max);
    if (sm[i] < 0.6 * math.min(left, right) && math.min(left, right) > 0.12 * peak && i - cuts.last >= 8) cuts.add(i);
  }
  cuts.add(sm.length);
  return [for (var k = 0; k + 1 < cuts.length; k++) (cuts[k], cuts[k + 1])];
}

/// Compares the learner's take with the reference recording.
///  [refMoras]: VOICEVOX (kana, start ms, end ms) relative to the reference WAV (empty for Persian).
///  [accentHigh]: Tokyo H/L per mora when the VOICEVOX accent phrases line up with [refMoras].
///  [devoicedIdx]: moras VOICEVOX devoices.
AcousticResult compareTakes({
  required Float32List ref,
  required int refRate,
  required Float32List user,
  required int userRate,
  required String lang,
  List<(String, int, int)> refMoras = const [],
  List<bool>? accentHigh,
  Set<int> devoicedIdx = const {},
}) {
  final r16 = resample16k(ref, refRate), u16 = resample16k(user, userRate);
  final (rs, re) = speechBounds(r16);
  final (us, ue) = speechBounds(u16);
  final r = Float32List.sublistView(r16, rs, math.max(rs, re));
  final u = Float32List.sublistView(u16, us, math.max(us, ue));
  final rf = mfcc(r), uf = mfcc(u);
  final path = dtw(rf, uf);
  final map = refToUser(path, rf.length);
  final rF0 = smoothPitch(yinPitch(r)), uF0 = smoothPitch(yinPitch(u));
  final rMed = median([for (final v in rF0) if (v > 0) v]), uMed = median([for (final v in uF0) if (v > 0) v]);
  final speed = rf.isEmpty ? 1.0 : uf.length / rf.length;

  // curves on the reference time axis
  final refCurve = <double>[], userCurve = <double>[];
  for (var i = 0; i < rf.length; i++) {
    final rv = i < rF0.length ? rF0[i] : 0.0;
    refCurve.add(rv > 0 ? semitones(rv, rMed) : double.nan);
    final (a, b) = i < map.length ? map[i] : (0, 0);
    final vs = [for (var j = a; j <= b && j < uF0.length; j++) if (uF0[j] > 0) uF0[j]];
    userCurve.add(vs.isEmpty ? double.nan : semitones(median(vs), uMed));
  }

  // the parts: Japanese moras from VOICEVOX timings, Persian energy segments
  final offMs = rs / 16.0;
  final spans = <(String, int, int)>[];
  if (refMoras.isNotEmpty) {
    for (final (k, a, b) in refMoras) {
      final fa = ((a - offMs) / kFrameMs).round().clamp(0, rf.length), fb = ((b - offMs) / kFrameMs).round().clamp(0, rf.length);
      if (fb > fa) spans.add((k, fa, fb));
    }
  } else {
    final e = frameRms(r);
    for (final (a, b) in energySegments(e)) {
      spans.add(('', a, math.min(b, rf.length)));
    }
  }
  final moraKana = [for (final s in spans) toHiragana(s.$1)];
  final rEnergy = frameRms(r), uEnergy = frameRms(u);
  final parts = <PartTiming>[];
  double? prevR, prevU;
  bool? prevHigh;
  // per-part prominence (fa stress)
  final promR = <double>[], promU = <double>[];
  for (var k = 0; k < spans.length; k++) {
    final (label, a, b) = spans[k];
    // the learner's part runs from where DTW puts this mora's start to where it puts the next one's start, so the
    // parts tile the take without gaps (a voiced vowel the reference does not have still lands in a part)
    int startOf(int f) => f < map.length ? map[f].$1 : (map.isEmpty ? 0 : map.last.$2);
    final lo = startOf(a);
    final hi = k + 1 < spans.length ? math.max(lo, startOf(spans[k + 1].$2) - 1) : (map.isEmpty ? lo : map.last.$2); // the last part runs to the end of the take
    final uDur = hi < lo ? 0 : hi - lo + 1;
    final ratio = (b - a) == 0 ? 1.0 : (uDur / (b - a)) / (speed <= 0 ? 1 : speed);
    final rv = [for (var i = a; i < b && i < rF0.length; i++) if (rF0[i] > 0) rF0[i]];
    var uv = [for (var j = math.max(0, lo); j <= hi && j < uF0.length; j++) if (uF0[j] > 0) uF0[j]];
    final voicedU = uv.length;
    // a very short part: look one frame further on each side for its pitch (never for the voicing count)
    if (uv.length < 2) uv = [for (var j = math.max(0, lo - 1); j <= hi + 1 && j < uF0.length; j++) if (uF0[j] > 0) uF0[j]];
    final rSt = rv.length >= 2 ? semitones(median(rv), rMed) : null;
    final uSt = uv.length >= 2 ? semitones(median(uv), uMed) : null;
    final high = accentHigh != null && k < accentHigh.length ? accentHigh[k] : null;
    int? refDir, userDir;
    if (k > 0) {
      int rd;
      if (high != null && prevHigh != null) {
        rd = high == prevHigh ? 0 : (high ? 1 : -1);
      } else {
        rd = _dir(prevR, rSt, 1.0);
      }
      final ud = _dir(prevU, uSt, 0.8);
      refDir = rd == 2 ? null : rd;
      userDir = ud == 2 ? null : ud;
    }
    final kind = refMoras.isNotEmpty ? jaMoraKind(moraKana, k) : '';
    double mean(Float64List e, int x, int y) {
      if (y <= x) return 0;
      var s = 0.0;
      for (var i = x; i < y && i < e.length; i++) {
        s += e[i];
      }
      return s / (y - x);
    }

    promR.add(20 * math.log(mean(rEnergy, a, b) + 1e-6) / math.ln10 + (rSt ?? 0) * 0.5);
    promU.add(20 * math.log(mean(uEnergy, math.max(0, lo), hi + 1) + 1e-6) / math.ln10 + (uSt ?? 0) * 0.5);
    parts.add(PartTiming(
      label: label.isEmpty ? '' : toHiragana(label),
      refStart: a,
      refEnd: b,
      ratio: ratio,
      kind: kind,
      refSt: rSt,
      userSt: uSt,
      refHigh: high,
      refDir: refDir,
      userDir: userDir,
      voicedRef: (b - a) == 0 ? 0 : rv.length / (b - a),
      voicedUser: uDur == 0 ? 0 : voicedU / uDur,
      devoiced: devoicedIdx.contains(k),
    ));
    if (rSt != null) prevR = rSt;
    if (uSt != null) prevU = uSt;
    if (high != null) prevHigh = high;
  }

  // ---- length
  var lw = 0.0, ls = 0.0;
  for (final p in parts) {
    final special = p.kind.isNotEmpty;
    final w = special ? 2.0 : 1.0;
    final r = p.ratio <= 0 ? 0.01 : p.ratio;
    ls += w * math.max(0, 1 - (math.log(r) / math.ln2).abs() / 1.5);
    lw += w;
    if (special && r < 0.5) p.lengthFlag = true;
    if (!special && refMoras.isNotEmpty && r > 2.2 && (p.refEnd - p.refStart) >= 6) p.lengthFlag = true;
    if (refMoras.isEmpty && (r < 0.45 || r > 2.2)) p.lengthFlag = true;
    if (p.devoiced && p.voicedUser >= 0.3 && p.voicedRef < 0.25) p.voicingFlag = true; // a clear vowel in a mora the reference whispers
  }
  final length = lw == 0 ? 0.0 : 100 * ls / lw;

  // ---- pitch
  final pairsR = <double>[], pairsU = <double>[];
  for (var i = 0; i < refCurve.length; i++) {
    if (!refCurve[i].isNaN && !userCurve[i].isNaN) {
      pairsR.add(refCurve[i]);
      pairsU.add(userCurve[i]);
    }
  }
  final double contour = 100 * math.max(0.0, _corr(pairsR, pairsU)).toDouble();
  var moves = 0, kept = 0;
  for (final p in parts) {
    if (p.refDir == null || p.userDir == null || p.refDir == 0) continue;
    moves++;
    if (p.userDir == p.refDir) {
      kept++;
    } else {
      p.pitchFlag = true;
    }
  }
  double pitch;
  double? stress;
  if (lang == 'ja') {
    pitch = moves == 0 ? contour : 0.6 * (100 * kept / moves) + 0.4 * contour;
  } else {
    if (promR.length >= 3) {
      stress = 100 * math.max(0.0, _corr(promR, promU)).toDouble();
      // the reference's most prominent part must be among the learner's two most prominent
      final top = [for (var i = 0; i < promR.length; i++) i]..sort((a, b) => promR[b].compareTo(promR[a]));
      final topU = [for (var i = 0; i < promU.length; i++) i]..sort((a, b) => promU[b].compareTo(promU[a]));
      if (!topU.take(2).contains(top.first)) parts[top.first].stressFlag = true;
    }
    pitch = stress == null ? contour : 0.5 * contour + 0.5 * stress;
  }
  return AcousticResult(parts: parts, refCurve: refCurve, userCurve: userCurve, length: length.clamp(0, 100).toDouble(), pitch: pitch.clamp(0, 100).toDouble(), stress: stress, refMs: (r.length / 16).round(), userMs: (u.length / 16).round());
}

/// Overall score from the parts that could be measured (sounds 40%, length 30%, pitch 30%, re-weighted).
double? overallScore({double? sounds, double? length, double? pitch}) {
  var s = 0.0, w = 0.0;
  if (sounds != null) {
    s += 0.4 * sounds;
    w += 0.4;
  }
  if (length != null) {
    s += 0.3 * length;
    w += 0.3;
  }
  if (pitch != null) {
    s += 0.3 * pitch;
    w += 0.3;
  }
  return w == 0 ? null : s / w;
}
