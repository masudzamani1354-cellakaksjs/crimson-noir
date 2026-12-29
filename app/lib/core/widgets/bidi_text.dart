// Bidi isolation for mixed Persian / Japanese / Latin text — the one helper every screen (and the academy after
// its merge) uses instead of hand-picking a Directionality.
//
// The bugs it prevents:
//   • a Japanese label inside an RTL box: 「？あなたの言葉はどちらですか」 (the ？ jumps to the wrong end);
//   • a Finglish/romaji line inside an RTL card: "!bāshe, mersi" / ".na, nemikhām";
//   • a Persian phrase inside a Japanese sentence: «「 قابل نداره」» (brackets and spaces reorder).
//
// Rules:
//   1. A paragraph reads in the direction of its first strong letter ([textDirOf]): Persian → RTL, kana/kanji/Latin → LTR.
//   2. Inside it, every run of the OTHER direction is wrapped in an isolate (RLI…PDI for Persian, LRI…PDI for
//      Latin/Japanese), so it is laid out as one unit and the surrounding punctuation stays where it was typed.
//      Trailing sentence punctuation (。？！) is left outside the run: it belongs to the outer sentence. An ASCII . or !
//      right after a Persian run inside an LTR paragraph is the Persian sentence's own and goes inside it.
//   3. Latin romanization (romaji, Finglish) is always LTR: [RomanText].
//
// API:
//   bidiIsolate(s, base: dir)  — the string with isolates added (invisible; strip with [stripBidi] for copy/compare)
//   BidiText(s)                — a Text that picks its direction from the content and isolates embedded runs
//   RomanText(s)               — a Text that is always LTR (romaji, Finglish, IPA)
//   textDirOf(s)               — in core/mode/app_side.dart
import 'package:flutter/material.dart';

import '../mode/app_side.dart';

const String kLRI = '\u2066', kRLI = '\u2067', kFSI = '\u2068', kPDI = '\u2069';

bool _rtl(int r) => (r >= 0x0590 && r <= 0x08ff) || (r >= 0xfb1d && r <= 0xfdff) || (r >= 0xfe70 && r <= 0xfefc);

bool _ltr(int r) =>
    (r >= 0x41 && r <= 0x5a) ||
    (r >= 0x61 && r <= 0x7a) ||
    (r >= 0xc0 && r <= 0x24f && r != 0xd7 && r != 0xf7) || // Latin with macrons/accents (ā ī ū š č ž …)
    (r >= 0x1e00 && r <= 0x1eff) ||
    (r >= 0x3040 && r <= 0x30ff && r != 0x30fb && r != 0x30fc && r != 0x30a0) || // kana (not the neutral ・ ー ゠)
    (r >= 0x3400 && r <= 0x9fff) || // kanji
    (r >= 0xf900 && r <= 0xfaff) ||
    r == 0x3005; // 々

bool _digit(int r) => (r >= 0x30 && r <= 0x39) || (r >= 0x6f0 && r <= 0x6f9) || (r >= 0x660 && r <= 0x669);

/// Characters that may sit INSIDE a run without ending it (spaces, joiners, digits, in-word punctuation).
bool _inner(int r, bool rtlRun) {
  if (r == 0x20 || r == 0x200c || r == 0x200d || r == 0xa0) return true; // space, ZWNJ, ZWJ, nbsp
  if ((r >= 0x30 && r <= 0x39) || (r >= 0x6f0 && r <= 0x6f9) || (r >= 0x660 && r <= 0x669)) return true;
  if (rtlRun) return r == 0x060c || r == 0x061b || r == 0x2d || r == 0x2010; // ، ؛ -
  return r == 0x27 || r == 0x2019 || r == 0x2d || r == 0x2c || r == 0x30fc || r == 0x30fb || r == 0x3001; // ' ’ - , ー ・ 、
}

/// [s] with every run whose direction is opposite to [base] wrapped in an isolate.
String bidiIsolate(String s, {required TextDirection base}) {
  final rs = s.runes.toList();
  final otherIsRtl = base == TextDirection.ltr;
  bool starts(int r) => otherIsRtl ? _rtl(r) : _ltr(r);
  final out = StringBuffer();
  var i = 0;
  var changed = false;
  while (i < rs.length) {
    if (!starts(rs[i])) {
      out.writeCharCode(rs[i]);
      i++;
      continue;
    }
    // extend over same-direction letters and inner characters; end on the last letter of the run
    var j = i, lastStrong = i;
    while (j < rs.length && (starts(rs[j]) || (otherIsRtl && rs[j] >= 0x64b && rs[j] <= 0x652) || _inner(rs[j], otherIsRtl))) {
      if (starts(rs[j]) || (otherIsRtl && rs[j] >= 0x64b && rs[j] <= 0x652)) lastStrong = j;
      // digits glued to the run's last letter are part of the word: «N5», «N5-01», «MP3», «درس۵» (not «5N»)
      if (_digit(rs[j]) && (j == lastStrong + 1 || (j == lastStrong + 2 && rs[j - 1] == 0x2d))) lastStrong = j;
      j++;
    }
    // A Persian sentence's own full stop / exclamation mark (ASCII; Japanese text uses 。！) belongs to the Persian
    // run when it ends the line or a word: «…به دوستم زنگ زدم.» keeps its «.» at the Persian sentence's left end.
    if (otherIsRtl && lastStrong + 1 < rs.length && (rs[lastStrong + 1] == 0x2e || rs[lastStrong + 1] == 0x21)) {
      final after = lastStrong + 2 < rs.length ? rs[lastStrong + 2] : -1;
      if (after == -1 || after == 0x0a || after == 0x20 || after == 0x3000 || (_ltr(after) && after > 0x3000) || after == 0x300d || after == 0xff09) {
        lastStrong++;
      }
    }
    out.write(otherIsRtl ? kRLI : kLRI);
    for (var k = i; k <= lastStrong; k++) {
      out.writeCharCode(rs[k]);
    }
    out.write(kPDI);
    changed = true;
    i = lastStrong + 1;
  }
  return changed ? out.toString() : s;
}

/// [s] without bidi controls (for copying, comparing, tests).
String stripBidi(String s) => s.replaceAll(RegExp('[\u2066-\u2069\u200e\u200f\u202a-\u202e]'), '');

/// A Text that takes its direction from its content and isolates embedded runs of the other direction.
class BidiText extends StatelessWidget {
  const BidiText(this.text, {super.key, this.style, this.maxLines, this.overflow, this.textAlign, this.direction, this.softWrap});
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final bool? softWrap;

  /// Forces the paragraph direction (default: from the first strong letter).
  final TextDirection? direction;

  /// The text as shown, without the invisible isolates: for semantics and tests.
  String get plain => text;

  @override
  Widget build(BuildContext context) {
    final dir = direction ?? textDirOf(text);
    return Text(
      bidiIsolate(text, base: dir),
      textDirection: dir,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
      softWrap: softWrap,
      semanticsLabel: text,
    );
  }
}

/// Latin romanization (romaji, Finglish): always laid out LTR, also inside an RTL card, so "bāshe, mersi!" keeps
/// its "!" at the end.
class RomanText extends StatelessWidget {
  const RomanText(this.text, {super.key, this.style, this.maxLines, this.overflow, this.textAlign});
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  @override
  Widget build(BuildContext context) => Text(
        bidiIsolate(text, base: TextDirection.ltr),
        textDirection: TextDirection.ltr,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
        semanticsLabel: text,
      );
}
