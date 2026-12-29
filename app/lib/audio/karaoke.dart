// Karaoke timing: which word (token) is being spoken at a playback position.
// Sources of timing, best first: VOICEVOX mora timings (bundled clips and the on-device engine), the phone
// TTS's word-progress callbacks (character offsets), or an estimate spread over the morae (Gemini audio).
import 'dart:math' as math;

/// Morae in a kana reading (small ゃゅょぁぃぅぇぉゎ join the previous kana).
int moraCount(String kana) {
  var n = 0;
  for (final r in kana.runes) {
    final c = String.fromCharCode(r);
    final isKana = (r >= 0x3041 && r <= 0x3096) || (r >= 0x30A1 && r <= 0x30FA) || c == 'ー';
    if (!isKana) continue;
    if ('ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ'.contains(c)) continue;
    n++;
  }
  return n;
}

/// One word of a sentence for highlighting: its text and reading (kana, may be empty for punctuation).
class KToken {
  const KToken(this.surface, this.romaji, this.kana);
  final String surface;
  final String romaji;
  final String kana;
}

/// Time span (ms) of each token, from mora timings ([text, start, end]). Tokens without kana get a zero span
/// at the current time. When the token morae and the audio morae disagree, spans are scaled proportionally.
List<(int, int)> tokenSpans(List<KToken> tokens, List<(String, int, int)> moras, {int? totalMs}) {
  final counts = [for (final t in tokens) moraCount(t.kana)];
  final total = counts.fold<int>(0, (a, b) => a + b);
  if (moras.isEmpty || total == 0) {
    return estimateSpans(tokens, totalMs ?? 0);
  }
  final out = <(int, int)>[];
  var used = 0;
  for (var i = 0; i < tokens.length; i++) {
    final c = counts[i];
    if (c == 0) {
      final t = used == 0 ? moras.first.$2 : moras[math.min(used, moras.length) - 1].$3;
      out.add((t, t));
      continue;
    }
    // map this token's morae onto the audio's morae proportionally
    final a = (used * moras.length / total).floor();
    final b = math.max(a + 1, ((used + c) * moras.length / total).round());
    out.add((moras[math.min(a, moras.length - 1)].$2, moras[math.min(b, moras.length) - 1].$3));
    used += c;
  }
  return out;
}

/// Spans spread over [totalMs] by morae (no timing information available).
List<(int, int)> estimateSpans(List<KToken> tokens, int totalMs, {int leadMs = 120, int tailMs = 200}) {
  final counts = [for (final t in tokens) math.max(moraCount(t.kana), t.kana.isEmpty && t.surface.trim().isNotEmpty && !_isPunct(t.surface) ? 2 : 0)];
  final total = counts.fold<int>(0, (a, b) => a + b);
  final usable = math.max(1, totalMs - leadMs - tailMs);
  var t = leadMs.toDouble();
  final out = <(int, int)>[];
  for (final c in counts) {
    final d = total == 0 ? 0.0 : usable * c / total;
    out.add((t.round(), (t + d).round()));
    t += d;
  }
  return out;
}

bool _isPunct(String s) => RegExp(r'^[\s、。！？!?…「」『』（）()・,.\-ー〜～]+$').hasMatch(s);

/// Index of the token being spoken at [posMs], or -1.
int activeToken(List<(int, int)> spans, int posMs) {
  for (var i = 0; i < spans.length; i++) {
    final (s, e) = spans[i];
    if (e > s && posMs >= s && posMs < e) return i;
  }
  return -1;
}

/// Token index containing character offset [charPos] of the joined surfaces (phone TTS progress).
int tokenAtChar(List<KToken> tokens, int charPos) {
  var off = 0;
  for (var i = 0; i < tokens.length; i++) {
    final len = tokens[i].surface.length;
    if (charPos >= off && charPos < off + len) return i;
    off += len;
  }
  return -1;
}

/// Segment (ja ⇄ fa alignment) that contains token [tokenIdx]; segments' ja strings concatenate to the text.
int segmentForToken(List<KToken> tokens, int tokenIdx, List<String> segmentsJa) {
  if (tokenIdx < 0 || segmentsJa.isEmpty) return -1;
  var charPos = 0;
  for (var i = 0; i < tokenIdx; i++) {
    charPos += tokens[i].surface.length;
  }
  var off = 0;
  for (var s = 0; s < segmentsJa.length; s++) {
    off += segmentsJa[s].length;
    if (charPos < off) return s;
  }
  return segmentsJa.length - 1;
}


/// Highlight timing correction (ms, user setting «همگام‌سازی هایلایت» / 「ハイライトの合わせ」): added to the player's
/// real position before choosing the word, so a phone whose audio output runs late or early can be matched by ear.
/// Positive = highlight earlier. Saved in shared preferences ('karaoke.offset_ms').
class KaraokeSync {
  KaraokeSync._();
  static int offsetMs = 0;
  static const int min = -400, max = 400;
}

/// Character offset being spoken in a piece of [charLen] characters at player position [posMs]: from the piece's
/// real mora timings when it has them (silence before the first mora and after the last is skipped), otherwise
/// spread over the audio minus the usual lead-in / tail silence. -1 before speech starts.
int pieceCharAt({required int posMs, required int durMs, required int charLen, List<(String, int, int)> moras = const [], int leadMs = 120, int tailMs = 200}) {
  if (charLen <= 0) return 0;
  if (moras.isNotEmpty) {
    if (posMs < moras.first.$2) return -1;
    var i = 0;
    while (i < moras.length && moras[i].$2 <= posMs) {
      i++;
    }
    final frac = (i - 1).clamp(0, moras.length - 1) / moras.length;
    return (frac * charLen).floor().clamp(0, charLen - 1);
  }
  if (posMs < leadMs) return -1;
  final usable = math.max(1, durMs - leadMs - tailMs);
  final frac = ((posMs - leadMs) / usable).clamp(0.0, 0.999);
  return (frac * charLen).floor();
}
