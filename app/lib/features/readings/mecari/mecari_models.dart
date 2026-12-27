// Google Mecari results (furigana readings + pitch accent) as the app uses them.
//
// Two sources fill the same shape:
//   - bundled content (assets/db/mecari_content.json.gz, built offline by tools/mecari/precompute.py), and
//   - the on-device engine (libmecari_capi.so via dart:ffi, mecari_device.dart) for free text.
// Nothing here invents a reading: a token Mecari gave no reading stays null and is drawn without ruby, and a
// phrase whose accent is unknown is drawn without a pitch line.
import 'dart:convert';
import '../../../core/mode/app_side.dart';

/// One word (Mecari short unit) with its reading.
class MecariToken {
  const MecariToken(this.surface, this.reading, this.start, this.end);

  /// Exactly the text slice [start, end) (UTF-16 offsets).
  final String surface;

  /// Hiragana reading (traditional: は stays は), or null (punctuation / no answer).
  final String? reading;
  final int start, end;
}

/// One accent phrase: its kana and where the pitch falls.
class AccentPhrase {
  const AccentPhrase(this.start, this.end, this.kana, this.nucleus);
  final int start, end;
  final String kana;

  /// 0 = flat (heiban), n ≥ 1 = the pitch falls after mora n, -1 = unknown (draw no pitch).
  final int nucleus;

  List<String> get moras => splitMoras(kana);
  bool get known => nucleus >= 0;
}

class MecariAnalysis {
  const MecariAnalysis(this.text, this.tokens, this.phrases);
  final String text;
  final List<MecariToken> tokens;
  final List<AccentPhrase> phrases;

  bool get hasReadings => tokens.any((t) => t.reading != null);

  /// Compact form shared with tools/mecari/precompute.py: [[surface, reading|null, start, end]…], [[start, end, kana, nucleus]…].
  static MecariAnalysis fromCompact(String text, List<dynamic> v) {
    final toks = <MecariToken>[
      for (final t in (v[0] as List).cast<List>()) MecariToken(t[0] as String, t[1] as String?, t[2] as int, t[3] as int),
    ];
    final ph = <AccentPhrase>[
      for (final p in (v[1] as List).cast<List>()) AccentPhrase(p[0] as int, p[1] as int, p[2] as String, p[3] as int),
    ];
    return MecariAnalysis(text, toks, ph);
  }

  List<dynamic> toCompact() => [
        [for (final t in tokens) [t.surface, t.reading, t.start, t.end]],
        [for (final p in phrases) [p.start, p.end, p.kana, p.nucleus]],
      ];

  /// From the C ABI's mecari_engine_analyze JSON (MECARI_OUTPUT_JSON, abi v1). The same rules as precompute.py:
  /// special parts (silence, punctuation) carry no reading; a new phrase starts at `phrase_start`; the phrase
  /// nucleus is the mora offset of the part + its accent_type (first non-zero); a part without accent makes the
  /// phrase unknown.
  static MecariAnalysis fromCapiJson(String text, String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    final b2u = _byteToUtf16(text);
    int u(int byte) => byte >= 0 && byte < b2u.length ? b2u[byte] : text.length;
    final toks = <MecariToken>[];
    final phrases = <AccentPhrase>[];
    int? ps, pe;
    var kana = StringBuffer(), moras = 0, nucleus = 0;
    var known = true;
    void close() {
      final s0 = ps;
      if (s0 != null) phrases.add(AccentPhrase(s0, pe ?? s0, kana.toString(), known ? nucleus : -1));
    }

    for (final t in (j['tokens'] as List).cast<Map<String, dynamic>>()) {
      final s = u(t['orig_byte_begin'] as int), e = u(t['orig_byte_end'] as int);
      final parts = [
        for (final p in (t['pron_parts'] as List).cast<Map<String, dynamic>>())
          if (p['is_special'] != true && (p['pron'] as String? ?? '').isNotEmpty) p,
      ];
      toks.add(MecariToken(text.substring(s, e), parts.isEmpty ? null : parts.map((p) => p['pron'] as String).join(), s, e));
      for (final p in parts) {
        if (ps == null || p['phrase_start'] == true) {
          close();
          ps = s;
          kana = StringBuffer();
          moras = 0;
          nucleus = 0;
          known = true;
        }
        final pron = p['pron'] as String;
        final at = (p['accent_type'] as num?)?.toInt();
        if (p['has_accent'] != true || at == null) {
          known = false;
        } else if (at > 0 && nucleus == 0) {
          nucleus = moras + at;
        }
        kana.write(pron);
        moras += splitMoras(pron).length;
        pe = e;
      }
    }
    close();
    return MecariAnalysis(text, toks, phrases);
  }
}

/// UTF-8 byte offset → UTF-16 offset (length = byte length + 1).
List<int> _byteToUtf16(String s) {
  final out = <int>[];
  var u16 = 0;
  for (final r in s.runes) {
    final n = r < 0x80 ? 1 : r < 0x800 ? 2 : r < 0x10000 ? 3 : 4;
    for (var i = 0; i < n; i++) {
      out.add(u16);
    }
    u16 += r > 0xFFFF ? 2 : 1;
  }
  out.add(u16);
  return out;
}

const _smallKana = 'ゃゅょぁぃぅぇぉゎゕゖャュョァィゥェォヮヵヶ';

/// Splits kana into morae: small ゃゅょぁぃぅぇぉゎ join the previous kana; っ, ん and ー are morae of their own.
List<String> splitMoras(String kana) {
  final out = <String>[];
  for (final r in kana.runes) {
    final c = String.fromCharCode(r);
    if (_smallKana.contains(c) && out.isNotEmpty && c != 'ヵ' && c != 'ヶ') {
      out[out.length - 1] += c;
    } else {
      out.add(c);
    }
  }
  return out;
}

/// High (true) / low (false) per mora in Tokyo Japanese for [moraCount] morae with the fall after mora [nucleus]
/// (0 = flat). The first mora is low unless the accent is on it; with nucleus 0 every later mora is high.
List<bool> pitchPattern(int moraCount, int nucleus) {
  if (moraCount <= 0 || nucleus < 0) return const [];
  return [
    for (var i = 1; i <= moraCount; i++)
      if (nucleus == 1)
        i == 1
      else if (nucleus == 0)
        i > 1
      else
        i > 1 && i <= nucleus,
  ];
}

/// Persian name of an accent pattern (for screen readers and the legend).
String pitchNameFa(int moraCount, int nucleus) {
  if (nucleus < 0) return tr('آکسان نامعلوم', 'アクセント不明');
  if (nucleus == 0) return tr('هموار (هِیبان): بدون افت', '平板：下がらない');
  if (nucleus == 1) return trp('افت بعد از هجای اول (آتاماداکا)', '頭高：最初の拍《はく》のあとで下がる');
  if (nucleus >= moraCount) return trp('افت بعد از هجای آخر (اوداکا)', '尾高《おだか》：最後の拍《はく》のあとで下がる');
  return trp('افت بعد از هجای $nucleus (ناکاداکا)', '中高：$nucleus 拍《はく》目のあとで下がる');
}

// ------------------------------------------------------------------------------------------------- furigana

bool _isKanjiLike(int r) =>
    (r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF) || (r >= 0x20000 && r <= 0x2FFFF) || (r >= 0xF900 && r <= 0xFAFF) ||
    r == 0x3005 /* 々 */ || r == 0x3006 /* 〆 */ || r == 0x30F6 /* ヶ */ || r == 0x30F5 || (r >= 0x30 && r <= 0x39) || (r >= 0xFF10 && r <= 0xFF19);

bool _isKana(int r) => (r >= 0x3041 && r <= 0x3096) || (r >= 0x30A1 && r <= 0x30FA) || r == 0x30FC || r == 0x309D || r == 0x309E;

int _toHira(int r) => (r >= 0x30A1 && r <= 0x30F6) ? r - 0x60 : r;

/// True when [s] has a character that takes ruby (kanji, 々, digits).
bool needsRuby(String s) => s.runes.any(_isKanjiLike);

/// One piece of a token: base text and the ruby above it (null = no ruby).
typedef RubySeg = ({String base, String? ruby});

/// Splits a token into ruby pieces: the reading goes over each kanji run, kana in the surface (okurigana) gets
/// none. 取り消し + とりけし → 取[と] り 消[け] し. When the reading cannot be split in exactly one way, the whole
/// token gets the whole reading (Mecari's answer is kept, never re-guessed).
List<RubySeg> rubySegments(String surface, String? reading) {
  if (reading == null || reading.isEmpty || !needsRuby(surface)) return [(base: surface, ruby: null)];
  // runs: kanji-like (ruby) vs kana (literal); anything else → whole token
  final runs = <(bool, String)>[];
  for (final r in surface.runes) {
    final k = _isKanjiLike(r);
    if (!k && !_isKana(r)) return [(base: surface, ruby: reading)];
    final c = String.fromCharCode(r);
    if (runs.isNotEmpty && runs.last.$1 == k) {
      runs[runs.length - 1] = (k, runs.last.$2 + c);
    } else {
      runs.add((k, c));
    }
  }
  if (runs.length == 1) return [(base: surface, ruby: reading)];
  final read = reading.runes.map(_toHira).toList();
  final solutions = <List<String>>[];
  void search(int run, int pos, List<String> acc) {
    if (solutions.length > 1) return;
    if (run == runs.length) {
      if (pos == read.length) solutions.add(List.of(acc));
      return;
    }
    final (kanji, text) = runs[run];
    if (!kanji) {
      final lit = text.runes.map(_toHira).toList();
      if (pos + lit.length > read.length) return;
      for (var i = 0; i < lit.length; i++) {
        if (read[pos + i] != lit[i]) return;
      }
      acc.add('');
      search(run + 1, pos + lit.length, acc);
      acc.removeLast();
      return;
    }
    for (var end = pos + 1; end <= read.length; end++) {
      acc.add(String.fromCharCodes(read.sublist(pos, end)));
      search(run + 1, end, acc);
      acc.removeLast();
    }
  }

  search(0, 0, []);
  if (solutions.length != 1) return [(base: surface, ruby: reading)];
  final sol = solutions.single;
  return [
    for (var i = 0; i < runs.length; i++) (base: runs[i].$2, ruby: runs[i].$1 ? sol[i] : null),
  ];
}
