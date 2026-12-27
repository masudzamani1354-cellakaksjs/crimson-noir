// «مکالمه» without limits (2026-12-27): the pure parts, kept free of widgets so they are unit-tested.
//  • TurnWindow      — the few hundred turns the screen holds; older/newer pages come from the store on scroll.
//  • buildConvContext — what the model sees: the rolling summary (made by the model every few turns) + the last turns.
//  • splitForConverse — long text → sentence-boundary pieces sent one after another (no user-facing length limit).
//  • wavSegments      — a long recording → ≤ ~50 s pieces cut in the quietest moment near each boundary.
//  • nextPacificMidnight / quotaNoticeFa — when Gemini's free daily quota comes back, said honestly in Persian.
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'conversation_store.dart';
import '../../core/mode/app_side.dart';

// ───────────────────────── window ─────────────────────────

/// A bounded, bidirectionally paged window over one session's turns (oldest first). Appending thousands of turns
/// never grows it beyond [cap]; scrolling back loads older pages and drops the newest ones (and the other way).
class TurnWindow {
  TurnWindow(this.store, this.sessionId, {this.cap = 240, this.page = 60}) : assert(cap >= 2 * page);
  final ConversationStore store;
  final int sessionId;
  final int cap, page;
  final List<ConvTurn> items = [];
  bool hasOlder = false;

  /// Newer turns exist in the store beyond [items] (the user scrolled far back).
  bool hasNewer = false;
  bool _loading = false;

  Future<void> openLatest() async {
    final got = await store.turnsBefore(sessionId, limit: page);
    items
      ..clear()
      ..addAll(got);
    hasOlder = got.length == page;
    hasNewer = false;
  }

  /// Loads one older page. Returns how many turns were added at the start.
  Future<int> loadOlder() async {
    if (_loading || !hasOlder || items.isEmpty) return 0;
    _loading = true;
    try {
      final got = await store.turnsBefore(sessionId, beforeId: items.first.id, limit: page);
      items.insertAll(0, got);
      hasOlder = got.length == page;
      if (items.length > cap) {
        items.removeRange(cap, items.length);
        hasNewer = true;
      }
      return got.length;
    } finally {
      _loading = false;
    }
  }

  /// Loads one newer page (after the user scrolled back). Returns how many turns were added at the end.
  Future<int> loadNewer() async {
    if (_loading || !hasNewer || items.isEmpty) return 0;
    _loading = true;
    try {
      final got = await store.turnsAfter(sessionId, afterId: items.last.id, limit: page);
      items.addAll(got);
      hasNewer = got.length == page;
      _trimStart();
      return got.length;
    } finally {
      _loading = false;
    }
  }

  void _trimStart() {
    if (items.length > cap) {
      items.removeRange(0, items.length - cap);
      hasOlder = true;
    }
  }

  /// A new turn (already stored). When the window is scrolled back, it first jumps to the latest page.
  Future<void> append(ConvTurn t) async {
    if (hasNewer) {
      await openLatest();
      if (items.isEmpty || items.last.id != t.id) items.add(t);
    } else {
      items.add(t);
    }
    _trimStart();
  }

  void replace(ConvTurn t) {
    final i = items.indexWhere((x) => x.id == t.id);
    if (i >= 0) items[i] = t;
  }

  void clear() {
    items.clear();
    hasOlder = false;
    hasNewer = false;
  }
}

// ───────────────────────── memory ─────────────────────────

class ConvContext {
  ConvContext({required this.context, required this.summary, this.summaryUpdate, this.foldUpto});

  /// The last turns, verbatim: [{who: me|them, text}].
  final List<Map<String, String>> context;

  /// The rolling summary (plus older turns not summarized yet, as short lines).
  final String summary;

  /// Turns to fold into an updated summary in this request ({previous, turns}), or null.
  final Map<String, dynamic>? summaryUpdate;

  /// Id of the last turn folded by [summaryUpdate]; the answer's `summary` is stored with it.
  final int? foldUpto;

  Map<String, dynamic> toBody() => {
    'context': context,
    if (summary.isNotEmpty) 'summary': summary,
    if (summaryUpdate != null) 'summary_update': summaryUpdate,
  };
}

const convRecentTurns = 8, convFoldAt = 6, convFoldMax = 24, convTurnChars = 600, convSummaryMax = 4000;

Map<String, String> _line(ConvTurn t, [int max = convTurnChars]) {
  final s = t.contextText;
  return {'who': t.mine ? 'me' : 'them', 'text': s.length > max ? s.substring(0, max) : s};
}

/// The model's view of a session of any length: the summary of everything older, the last [convRecentTurns] turns
/// verbatim, and — once [convFoldAt] turns have dropped out of the recent window without being summarized — a request
/// to fold them (at most [convFoldMax] per request) into a new summary. Turns waiting to be folded are still sent as
/// short lines, so the model is never blind to any part of the conversation.
Future<ConvContext> buildConvContext(ConversationStore store, ConvSession s) async {
  final recent = await store.turnsBefore(s.id, limit: convRecentTurns);
  final firstRecent = recent.isEmpty ? 1 << 62 : recent.first.id;
  final waiting = await store.countBetween(s.id, afterId: s.summaryUpto, beforeId: firstRecent);
  Map<String, dynamic>? update;
  int? foldUpto;
  var after = s.summaryUpto;
  if (waiting >= convFoldAt) {
    final fold = await store.turnsBetween(s.id, afterId: s.summaryUpto, beforeId: firstRecent, limit: convFoldMax);
    update = {'previous': s.summary, 'turns': [for (final t in fold) _line(t)]};
    foldUpto = fold.last.id;
    after = foldUpto;
  }
  final rest = await store.turnsBetween(s.id, afterId: after, beforeId: firstRecent, limit: 20);
  final buf = StringBuffer(update == null ? s.summary : '');
  if (rest.isNotEmpty) {
    if (buf.isNotEmpty) buf.write('\n');
    buf.write('Earlier turns not summarized yet:');
    for (final t in rest) {
      final l = _line(t, 200);
      buf.write('\n${l['who'] == 'me' ? 'Tourist' : 'Japanese person'}: ${l['text']}');
    }
  }
  var summary = buf.toString();
  if (summary.length > convSummaryMax) summary = summary.substring(summary.length - convSummaryMax);
  return ConvContext(context: [for (final t in recent) _line(t)], summary: summary, summaryUpdate: update, foldUpto: foldUpto);
}

// ───────────────────────── long text ─────────────────────────

const _terminators = '.!?。！？؟…‥';
const _closers = '」』）)"”’»]】〉》〕';
const _clauseBreaks = '、，,،;؛：:';

/// Splits [text] into pieces of at most [max] characters at sentence ends (then clause breaks, then spaces), in
/// order. Concatenating the pieces gives back the trimmed text exactly.
List<String> splitForConverse(String text, {int max = 1000}) {
  final t = text.trim();
  if (t.length <= max) return t.isEmpty ? const [] : [t];
  // 1) sentences (each keeps its terminator, closers and the following whitespace)
  final sentences = <String>[];
  final cur = StringBuffer();
  for (var i = 0; i < t.length; i++) {
    final ch = t[i];
    cur.write(ch);
    final ends = ch == '\n' || (_terminators.contains(ch) && (ch != '.' || i + 1 >= t.length || RegExp(r'\s').hasMatch(t[i + 1])));
    if (!ends) continue;
    while (i + 1 < t.length && (_terminators.contains(t[i + 1]) || _closers.contains(t[i + 1]))) {
      cur.write(t[++i]);
    }
    while (i + 1 < t.length && RegExp(r'\s').hasMatch(t[i + 1])) {
      cur.write(t[++i]);
    }
    sentences.add(cur.toString());
    cur.clear();
  }
  if (cur.isNotEmpty) sentences.add(cur.toString());
  // 2) a sentence longer than max: at the last clause break, else the last space, else a hard cut
  final pieces = <String>[];
  for (var s in sentences) {
    while (s.length > max) {
      var cut = -1;
      for (var j = max - 1; j > max ~/ 3; j--) {
        if (_clauseBreaks.contains(s[j])) {
          cut = j + 1;
          break;
        }
      }
      if (cut < 0) {
        for (var j = max - 1; j > max ~/ 3; j--) {
          if (s[j] == ' ' || s[j] == '\u3000') {
            cut = j + 1;
            break;
          }
        }
      }
      if (cut < 0) cut = max;
      pieces.add(s.substring(0, cut));
      s = s.substring(cut);
    }
    if (s.isNotEmpty) pieces.add(s);
  }
  // 3) pack greedily
  final out = <String>[];
  final b = StringBuffer();
  for (final p in pieces) {
    if (b.length + p.length > max && b.isNotEmpty) {
      out.add(b.toString());
      b.clear();
    }
    b.write(p);
  }
  if (b.isNotEmpty) out.add(b.toString());
  return out;
}

/// One answer from several pieces of one long input (text pieces or audio segments), in order. The alignment
/// segments still cover `japanese` exactly.
Map<String, dynamic> mergeConverseParts(List<Map<String, dynamic>> parts) {
  if (parts.length == 1) return parts.first;
  String join(String k, String sep) => parts.map((p) => (p[k] as String? ?? '').trim()).where((x) => x.isNotEmpty).join(sep);
  final kana = parts.map((p) => p['japanese_kana'] as String? ?? '').toList();
  final notes = <String>[];
  final warnings = <String>[];
  for (final p in parts) {
    for (final n in (p['notes_fa'] as List? ?? const [])) {
      if (notes.length < 3 && !notes.contains(n)) notes.add(n as String);
    }
    for (final w in (p['warnings_fa'] as List? ?? const [])) {
      if (!warnings.contains(w)) warnings.add(w as String);
    }
  }
  final japanese = parts.map((p) => p['japanese'] as String? ?? '').join();
  final segments = <Map<String, dynamic>>[];
  for (final p in parts) {
    final segs = ((p['segments'] as List?) ?? const []).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
    final ja = p['japanese'] as String? ?? '';
    if (segs.map((s) => s['ja'] ?? '').join() == ja && segs.isNotEmpty) {
      segments.addAll(segs);
    } else if (ja.isNotEmpty) {
      segments.add({'ja': ja, 'fa': p['persian'] ?? '', 'en': p['english'] ?? ''});
    }
  }
  return {
    ...parts.last,
    'transcript': join('transcript', ' '),
    'detected': parts.first['detected'],
    'japanese': japanese,
    'japanese_kana': kana.every((k) => k.isNotEmpty) ? kana.join() : '',
    'persian': join('persian', ' '),
    'english': join('english', ' '),
    'segments': segments,
    'variants': const [],
    'notes_fa': notes,
    'warnings_fa': warnings,
    'parts': parts.length,
  };
}

/// Cache key of one request body (sha1 of its JSON; audio included).
String converseCacheKey(Map<String, dynamic> body) => 'x:${sha1.convert(utf8.encode(jsonEncode(body)))}';

/// Looser key: the same words in the same direction, whatever the context (offline fallback only).
String converseLooseKey(String from, String to, String text) => 'l:${sha1.convert(utf8.encode('$from|$to|${text.trim()}'))}';

// ───────────────────────── long recordings ─────────────────────────

class WavInfo {
  WavInfo(this.dataOffset, this.dataLength, this.sampleRate, this.channels, this.bits);
  final int dataOffset, dataLength, sampleRate, channels, bits;
  int get frameBytes => channels * bits ~/ 8;
  double get seconds => dataLength / (sampleRate * frameBytes);
}

/// RIFF/WAVE header of a PCM file, or null.
WavInfo? parseWav(Uint8List b) {
  if (b.length < 44 || String.fromCharCodes(b.sublist(0, 4)) != 'RIFF' || String.fromCharCodes(b.sublist(8, 12)) != 'WAVE') return null;
  final bd = ByteData.sublistView(b);
  var off = 12;
  int? rate, ch, bits, fmt;
  while (off + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(off, off + 4));
    var size = bd.getUint32(off + 4, Endian.little);
    if (id == 'fmt ' && off + 24 <= b.length) {
      fmt = bd.getUint16(off + 8, Endian.little);
      ch = bd.getUint16(off + 10, Endian.little);
      rate = bd.getUint32(off + 12, Endian.little);
      bits = bd.getUint16(off + 22, Endian.little);
    } else if (id == 'data') {
      // a recorder stopped abruptly may leave 0 / 0xFFFFFFFF here: take the rest of the file
      if (size == 0 || off + 8 + size > b.length) size = b.length - off - 8;
      if (fmt != 1 || rate == null || ch == null || bits != 16) return null;
      return WavInfo(off + 8, size - size % (ch * 2), rate, ch, bits!);
    }
    off += 8 + size + (size.isOdd ? 1 : 0);
  }
  return null;
}

/// Byte ranges (inside the data chunk) of ≤ [maxSeconds] pieces of a 16-bit PCM WAV, each cut at the quietest
/// 100 ms within the last [searchSeconds] before the limit, so a word is rarely split. One range when short.
List<(int, int)> wavSegments(Uint8List wav, WavInfo w, {double maxSeconds = 50, double searchSeconds = 8}) {
  final fb = w.frameBytes;
  final total = w.dataLength ~/ fb;
  final maxF = (maxSeconds * w.sampleRate).round();
  if (total <= maxF) return [(w.dataOffset, w.dataOffset + total * fb)];
  final bd = ByteData.sublistView(wav);
  final win = (0.1 * w.sampleRate).round();
  final step = (0.05 * w.sampleRate).round();
  double energy(int frame) {
    var sum = 0;
    final stride = win > 400 ? win ~/ 400 : 1; // sampled: cheap even for long files
    var n = 0;
    for (var f = frame; f < frame + win && f < total; f += stride) {
      sum += bd.getInt16(w.dataOffset + f * fb, Endian.little).abs();
      n++;
    }
    return n == 0 ? 0 : sum / n;
  }

  final out = <(int, int)>[];
  var start = 0;
  while (total - start > maxF) {
    final hi = start + maxF - win;
    final lo = start + maxF - (searchSeconds * w.sampleRate).round();
    var best = hi, bestE = double.infinity;
    for (var f = hi; f >= lo && f > start; f -= step) {
      final e = energy(f);
      if (e < bestE) {
        bestE = e;
        best = f;
      }
    }
    final cut = best + win ~/ 2;
    out.add((w.dataOffset + start * fb, w.dataOffset + cut * fb));
    start = cut;
  }
  out.add((w.dataOffset + start * fb, w.dataOffset + total * fb));
  return out;
}

/// A standalone WAV file of one range from [wavSegments].
Uint8List wavSlice(Uint8List wav, WavInfo w, (int, int) range) {
  final len = range.$2 - range.$1;
  final out = Uint8List(44 + len);
  final bd = ByteData.sublistView(out);
  out.setRange(0, 4, 'RIFF'.codeUnits);
  bd.setUint32(4, 36 + len, Endian.little);
  out.setRange(8, 16, 'WAVEfmt '.codeUnits);
  bd.setUint32(16, 16, Endian.little);
  bd.setUint16(20, 1, Endian.little);
  bd.setUint16(22, w.channels, Endian.little);
  bd.setUint32(24, w.sampleRate, Endian.little);
  bd.setUint32(28, w.sampleRate * w.frameBytes, Endian.little);
  bd.setUint16(32, w.frameBytes, Endian.little);
  bd.setUint16(34, 16, Endian.little);
  out.setRange(36, 40, 'data'.codeUnits);
  bd.setUint32(40, len, Endian.little);
  out.setRange(44, 44 + len, wav, range.$1);
  return out;
}

// ───────────────────────── quota ─────────────────────────

/// US Pacific offset from UTC at [utc]: −7 h in daylight time (2nd Sunday of March 10:00 UTC → 1st Sunday of
/// November 09:00 UTC), −8 h otherwise.
Duration pacificOffset(DateTime utc) {
  final y = utc.year;
  DateTime nthSunday(int month, int n) {
    var d = DateTime.utc(y, month, 1);
    while (d.weekday != DateTime.sunday) {
      d = d.add(const Duration(days: 1));
    }
    return d.add(Duration(days: 7 * (n - 1)));
  }

  final start = nthSunday(3, 2).add(const Duration(hours: 10));
  final end = nthSunday(11, 1).add(const Duration(hours: 9));
  return !utc.isBefore(start) && utc.isBefore(end) ? const Duration(hours: -7) : const Duration(hours: -8);
}

/// When Gemini's free daily quotas reset: the next midnight in US Pacific time (UTC).
DateTime nextPacificMidnight([DateTime? now]) {
  final utc = (now ?? DateTime.now()).toUtc();
  final local = utc.add(pacificOffset(utc));
  final midnightLocal = DateTime.utc(local.year, local.month, local.day + 1);
  var r = midnightLocal.subtract(pacificOffset(utc));
  r = midnightLocal.subtract(pacificOffset(r)); // the offset at midnight itself (DST change days)
  return r;
}

String _faDigits(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return s.replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]);
}

/// «ساعت ۱۱:۳۰ امروز/فردا» on the phone's clock.
String faClock(DateTime at, {DateTime? now}) {
  final l = at.toLocal();
  final n = (now ?? DateTime.now()).toLocal();
  final hh = l.hour.toString().padLeft(2, '0'), mm = l.minute.toString().padLeft(2, '0');
  final today = l.year == n.year && l.month == n.month && l.day == n.day;
  return _faDigits(tr('ساعت $hh:$mm ${today ? 'امروز' : 'فردا'}', '${today ? '今日' : '明日'} $hh:$mm'));
}

/// The honest notice when every online model is out of today's free quota.
String quotaNoticeFa(DateTime resetAt, {DateTime? now}) =>
    trp('سهمیه‌ی رایگان امروزِ همه‌ی مدل‌های آنلاین (Gemini و Gemma) تمام شده است؛ حدود ${faClock(resetAt, now: now)} (به وقت گوشی شما) دوباره باز می‌شود. '
    'تا آن موقع ترجمه‌ی تازه‌ی آنلاین ممکن نیست. آنچه همین حالا بدون اینترنت و بدون سهمیه کار می‌کند: جمله‌هایی که قبلاً ترجمه شده‌اند از حافظه‌ی گوشی، '
    'جستجوی واژه در واژه‌نامه‌ی آفلاین، و پخش صدای جمله‌های قبلی (ژاپنی با VOICEVOX روی دستگاه، فارسی با Piper اگر بسته‌اش نصب باشد).', 'オンラインのモデル（Gemini と Gemma）の今日の無料回数が全部終わりました。${jaClock(resetAt)}ごろ（端末《たんまつ》の時刻）にまた使えます。それまで新しいオンライン翻訳《ほんやく》はできません。今インターネットも回数も使わずにできること：前に訳した文（端末《たんまつ》の記録）、オフライン辞書で単語をさがす、前の文の声を聞く（日本語は端末《たんまつ》の VOICEVOX、ペルシア語はパックがあれば Piper）。');
