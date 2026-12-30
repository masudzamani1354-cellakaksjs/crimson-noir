// Persian text preparation before any Persian voice (Piper, Edge, Gemini). It only fixes how the text is WRITTEN
// so the voice reads it right: Arabic ي/ك/ى → Persian ی/ک, tatweel removed, stray zero-width characters turned
// into the Persian half-space (ZWNJ) or removed, digits (Persian, Arabic-Indic, Latin) → Persian number words.
// It NEVER removes, masks or softens a word: profanity and everything else is passed through untouched, and Latin
// text (Finglish, English names) is kept as written. Harakat (ـَ ـِ ـُ, the ezafe kasra) are kept, because they
// tell the voice which vowel to say.
import 'package:flutter/widgets.dart' show StringCharacters;

const String zwnj = '\u200C';

final RegExp _persianLetters = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

/// True when [s] has Persian/Arabic-script letters.
bool hasPersian(String s) => _persianLetters.hasMatch(s);

String normalizeFaForTts(String input) {
  var s = input;
  // Arabic code points that Persian writes differently (same sound in Persian)
  s = s
      .replaceAll('\u064A', '\u06CC') // ي → ی
      .replaceAll('\u0649', '\u06CC') // ى → ی
      .replaceAll('\u0643', '\u06A9') // ك → ک
      .replaceAll('\u0640', ''); // tatweel ـ (only stretches the line)
  // presentation forms (copied from old PDFs) back to normal letters: the few common ones
  s = s.replaceAll('\uFEFB', 'لا').replaceAll('\uFEFC', 'لا');
  // zero-width space / joiner misuse → ZWNJ; ZWNJ next to a space or repeated is meaningless → removed
  s = s.replaceAll('\u200B', zwnj).replaceAll('\u200F', '').replaceAll('\u200E', '').replaceAll('\uFEFF', '');
  s = s.replaceAll(RegExp('$zwnj{2,}'), zwnj);
  s = s.replaceAll(RegExp('$zwnj(?=\\s)|(?<=\\s)$zwnj'), '');
  s = s.replaceAll(RegExp('^$zwnj|$zwnj\$'), '');
  // «۵۰٪» / «50%» → «پنجاه درصد» (the voice otherwise skips the sign or says it in English)
  s = s.replaceAllMapped(RegExp(r'([\d۰-۹٠-٩]+(?:[.٫][\d۰-۹٠-٩]+)?)\s*[%٪]'), (m) => '${m[1]} درصد');
  // clock times «۸:۳۰» / «08:30» → «هشت و سی دقیقه» (Edge otherwise says the colon or reads «۸» «۳۰» apart);
  // «۸:۰۰» → «هشت». Only an hour 0–24 and minutes 00–59 count as a time; anything else stays a number.
  s = s.replaceAllMapped(RegExp(r'(?<![\d۰-۹٠-٩:])([\d۰-۹٠-٩]{1,2})\s*:\s*([\d۰-۹٠-٩]{2})(?![\d۰-۹٠-٩:])'), (m) {
    final h = int.parse(_toAsciiDigits(m[1]!)), mi = int.parse(_toAsciiDigits(m[2]!));
    if (h > 24 || mi > 59) return m[0]!;
    return mi == 0 ? faNumberWords(h) : '${faNumberWords(h)} و ${faNumberWords(mi)} دقیقه';
  });
  // numbers → words (Persian)
  s = _numbersToWords(s);
  // «...» → «…» (one pause, not three dots read out), a dash between words → a comma pause
  s = s.replaceAll(RegExp(r'\.{3,}'), '…');
  s = s.replaceAll(RegExp(r'\s+[-–—]+\s+'), '، ');
  // Latin punctuation between Persian words → Persian forms, so the voice pauses and rises like in Persian
  // (a Latin «?» after Persian is often read flat; «،» «؛» «؟» get the right pause/intonation). Space after it.
  s = s.replaceAllMapped(RegExp(r'(?<=[\u0600-\u06FF\u200C])\s*([,;?])'), (m) => {',': '،', ';': '؛', '?': '؟'}[m[1]]!);
  s = s.replaceAllMapped(RegExp('([،؛؟!.])(?=[\u0600-\u06FF])'), (m) => '${m[1]} ');
  // collapse runs of spaces (never newlines: they are sentence breaks)
  s = s.replaceAll(RegExp(r'[ \t\u00A0]{2,}'), ' ');
  return s.trim();
}

const _faDigits = '۰۱۲۳۴۵۶۷۸۹';
const _arDigits = '٠١٢٣٤٥٦٧٨٩';

String _toAsciiDigits(String s) {
  final b = StringBuffer();
  for (final ch in s.characters) {
    final i = _faDigits.indexOf(ch);
    final j = _arDigits.indexOf(ch);
    b.write(i >= 0 ? '$i' : j >= 0 ? '$j' : ch);
  }
  return b.toString();
}

// a number: digits with optional thousands separators (, ٬) and an optional decimal part (. ٫ /)
final RegExp _num = RegExp(r'(?<![\d۰-۹٠-٩])([-−]?)([\d۰-۹٠-٩]{1,3}(?:[,٬][\d۰-۹٠-٩]{3})+|[\d۰-۹٠-٩]+)(?:([.٫])([\d۰-۹٠-٩]+))?(?![\d۰-۹٠-٩])');

String _numbersToWords(String s) => s.replaceAllMapped(_num, (m) {
      final neg = m[1]!.isNotEmpty;
      final intPart = _toAsciiDigits(m[2]!).replaceAll(RegExp('[,٬]'), '');
      final frac = m[4] == null ? null : _toAsciiDigits(m[4]!);
      // phone numbers, codes, «007»: a leading zero or more than 15 digits → digit by digit
      if (intPart.length > 1 && intPart.startsWith('0') || intPart.length > 15) {
        final digits = [for (final c in intPart.split('')) faNumberWords(int.parse(c))].join(' ');
        return '${neg ? 'منفی ' : ''}$digits${frac == null ? '' : ' ممیز ${[for (final c in frac.split('')) faNumberWords(int.parse(c))].join(' ')}'}';
      }
      var out = faNumberWords(int.parse(intPart));
      if (frac != null) {
        final f = frac.startsWith('0') ? [for (final c in frac.split('')) faNumberWords(int.parse(c))].join(' ') : faNumberWords(int.parse(frac));
        out = '$out ممیز $f';
      }
      return neg ? 'منفی $out' : out;
    });

const _ones = ['صفر', 'یک', 'دو', 'سه', 'چهار', 'پنج', 'شش', 'هفت', 'هشت', 'نه'];
const _teens = ['ده', 'یازده', 'دوازده', 'سیزده', 'چهارده', 'پانزده', 'شانزده', 'هفده', 'هجده', 'نوزده'];
const _tens = ['', '', 'بیست', 'سی', 'چهل', 'پنجاه', 'شصت', 'هفتاد', 'هشتاد', 'نود'];
const _hundreds = ['', 'صد', 'دویست', 'سیصد', 'چهارصد', 'پانصد', 'ششصد', 'هفتصد', 'هشتصد', 'نهصد'];
const _scales = ['', 'هزار', 'میلیون', 'میلیارد', 'تریلیون'];

String _below1000(int n) {
  final parts = <String>[];
  if (n >= 100) {
    parts.add(_hundreds[n ~/ 100]);
    n %= 100;
  }
  if (n >= 20) {
    parts.add(_tens[n ~/ 10]);
    n %= 10;
    if (n > 0) parts.add(_ones[n]);
  } else if (n >= 10) {
    parts.add(_teens[n - 10]);
  } else if (n > 0) {
    parts.add(_ones[n]);
  }
  return parts.join(' و ');
}

/// 0 … 999 999 999 999 999 in Persian words (۱۲۳ → «صد و بیست و سه», ۱۰۰۰ → «هزار»).
String faNumberWords(int n) {
  if (n == 0) return _ones[0];
  final groups = <int>[];
  while (n > 0) {
    groups.add(n % 1000);
    n ~/= 1000;
  }
  final parts = <String>[];
  for (var i = groups.length - 1; i >= 0; i--) {
    final g = groups[i];
    if (g == 0) continue;
    if (i == 0) {
      parts.add(_below1000(g));
    } else if (i == 1 && g == 1) {
      parts.add(_scales[1]); // «هزار», not «یک هزار»
    } else {
      parts.add('${_below1000(g)} ${_scales[i]}');
    }
  }
  return parts.join(' و ');
}

/// Splits Persian text for speaking at sentence ends (. ! ? ؟ … and newlines); each piece keeps its punctuation and
/// the pieces join back to exactly [text] (nothing dropped or changed). Pieces shorter than [minChars] are merged
/// with the next one so a voice never says a lone word with the wrong intonation.
List<String> splitFaSentences(String text, {int minChars = 24}) {
  final out = <String>[];
  final buf = StringBuffer();
  const enders = '.!?؟…\n';
  for (final ch in text.characters) {
    buf.write(ch);
    if (enders.contains(ch) && buf.toString().trim().length >= minChars) {
      out.add(buf.toString());
      buf.clear();
    }
  }
  if (buf.isNotEmpty) {
    if (out.isNotEmpty && buf.toString().trim().length < minChars) {
      out[out.length - 1] = out.last + buf.toString();
    } else {
      out.add(buf.toString());
    }
  }
  return out.where((p) => p.isNotEmpty).toList();
}
