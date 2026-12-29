import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../features/readings/reading_widgets.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../romaji/romaji_engine.dart';
import '../../audio/widgets/fa_speak.dart';
import '../../audio/widgets/fa_karaoke.dart';
import '../mode/app_side.dart';
import 'ruby_label.dart';

/// Japanese text: always LTR, Noto Sans JP, selectable.
class JaText extends StatelessWidget {
  const JaText(
    this.text, {
    super.key,
    this.size = 18,
    this.weight = FontWeight.w500,
    this.color,
    this.selectable = true,
    this.maxLines,
  });
  final String text;
  final double size;
  final FontWeight weight;
  final Color? color;
  final bool selectable;
  final int? maxLines;

  static TextStyle style({double size = 18, FontWeight weight = FontWeight.w500, Color? color}) => TextStyle(
    fontFamily: CN.jaFont,
    fontFamilyFallback: const [CN.faFont],
    fontSize: size,
    height: 1.75,
    fontWeight: weight,
    color: color ?? CN.text,
    letterSpacing: 0.4,
  );

  @override
  Widget build(BuildContext context) {
    final st = style(size: size, weight: weight, color: color);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: double.infinity,
        child: selectable
            ? SelectableText(text, style: st, textAlign: TextAlign.left, maxLines: maxLines)
            : Text(
                text,
                style: st,
                textAlign: TextAlign.left,
                maxLines: maxLines,
                overflow: maxLines != null ? TextOverflow.ellipsis : null,
              ),
      ),
    );
  }
}

/// Process-wide memo of romaji conversions (the engine is on-device; this only avoids recomputing).
class RomajiMemo {
  static final Map<String, Future<RomajiResult>> _m = {};

  /// The converter (overridable in tests). Defaults to the on-device engine.
  static Future<RomajiResult> Function(String japanese) converter = RomajiEngine.instance.convert;

  static Future<RomajiResult> of(String ja) {
    final hit = _m.remove(ja);
    if (hit != null) return _m[ja] = hit; // most recently used last
    if (_m.length >= maxEntries) _m.remove(_m.keys.first); // drop the oldest, not everything at once
    final f = converter(ja);
    _m[ja] = f;
    // a failed conversion (engine still starting, isolate restarted) must not stick for the whole session
    f.then((_) {}, onError: (Object _) {
      if (identical(_m[ja], f)) _m.remove(ja);
    });
    return f;
  }

  static const maxEntries = 400;

  @visibleForTesting
  static int get length => _m.length;

  static void clear() => _m.clear();
}

/// Romaji line directly under Japanese text: bold, Pearl White, LTR, independently selectable.
/// Tokens the engine is not sure about are shown in crimson with a dotted underline — never guessed.
/// Words with several dictionary readings show ALL of them (AmbiguousRomajiLine): the one chosen from
/// the sentence first and highlighted, the rest in smaller gold; tap one for its own meanings.
class RomajiText extends StatelessWidget {
  const RomajiText(this.japanese, {super.key, this.size = 15, this.showLegend = true, this.autoResolve = true});
  final String japanese;
  final double size;
  final bool showLegend;

  /// Ask the server which reading fits (cached; nothing is asked offline).
  final bool autoResolve;

  static TextStyle style(double size) => TextStyle(
    fontFamily: CN.faFont,
    fontFamilyFallback: const [CN.jaFont],
    fontSize: size,
    fontWeight: FontWeight.w700,
    color: CN.text,
    height: 1.7,
    letterSpacing: 0.6,
    wordSpacing: 2,
  );

  @override
  Widget build(BuildContext context) {
    if (japanese.trim().isEmpty) return const SizedBox.shrink();
    return FutureBuilder<RomajiResult>(
      future: RomajiMemo.of(japanese),
      builder: (context, snap) {
        if (snap.hasError) {
          return Text(tr('روماجی محاسبه نشد', 'ローマ字を計算できませんでした'), style: TextStyle(color: CN.primaryText.withValues(alpha: 0.9), fontSize: 12));
        }
        final r = snap.data;
        if (r == null) {
          return Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              height: size * 1.3,
              width: double.infinity,
              margin: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(color: CN.text.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(6)),
            ),
          );
        }
        if (r.tokens.any((t) => t.ambiguous)) {
          return AmbiguousRomajiLine(japanese: japanese, result: r, size: size, showLegend: showLegend, autoResolve: autoResolve);
        }
        final base = style(size);
        final spans = <InlineSpan>[];
        if (r.tokens.isEmpty) {
          spans.add(TextSpan(text: r.romaji, style: base));
        } else {
          var prev = '';
          for (final t in r.tokens) {
            if (t.surface.trim().isEmpty) {
              // whitespace token: keep explicit line breaks only
              if (t.surface.contains('\n')) {
                spans.add(TextSpan(text: '\n', style: base));
                prev = '\n';
              }
              continue;
            }
            final piece = t.uncertain ? '${t.surface}?' : t.romaji;
            if (piece.isEmpty) continue;
            if (prev.isNotEmpty && needsRomajiSpace(prev, piece)) spans.add(TextSpan(text: ' ', style: base));
            spans.add(
              TextSpan(
                text: piece,
                style: t.uncertain
                    ? base.copyWith(
                        fontFamily: CN.jaFont,
                        color: CN.primary,
                        decoration: TextDecoration.underline,
                        decorationStyle: TextDecorationStyle.dotted,
                        decorationColor: CN.primary,
                      )
                    : base,
              ),
            );
            prev = piece;
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Directionality(
              textDirection: TextDirection.ltr,
              child: SelectableText.rich(TextSpan(children: spans), textAlign: TextAlign.left),
            ),
            if (r.hasUncertain && showLegend)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: RubyLabel(
                  tr('بخش‌های قرمز خوانش قطعی ندارند؛ حدس زده نشده‌اند.', '赤い部分は読みが決まっていません。推測《すいそく》はしていません。'),
                  style: TextStyle(fontSize: 11, color: CN.primaryText.withValues(alpha: 0.85)),
                ),
              ),
          ],
        );
      },
    );
  }

}

/// Space between two romaji pieces? (none before closing punctuation or after an opening bracket)
bool needsRomajiSpace(String a, String b) {
  if (a.isEmpty || b.isEmpty) return false;
  if (a.endsWith('\n')) return false;
  // Latin words with a hyphen stay joined (Wi-Fi, T-shirt), as they are written.
  if (b == '-' || a.endsWith('-')) return false;
  const noSpaceBefore = '.,!?;:)]」』、。！？…~·»>';
  if (noSpaceBefore.contains(b[0])) return false;
  if ('([「『«<'.contains(a[a.length - 1])) return false;
  return true;
}

/// Japanese with its romaji directly underneath, and (when the voice service runs) the turquoise speaker with
/// karaoke highlighting while it plays. [speak]: false for the plain two lines.
class JaWithRomaji extends StatelessWidget {
  const JaWithRomaji(this.japanese, {super.key, this.jaSize = 19, this.romajiSize = 15, this.speak = true});
  final String japanese;
  final double jaSize;
  final double romajiSize;
  final bool speak;
  @override
  Widget build(BuildContext context) {
    if (speak && VoiceService.maybe != null && japanese.trim().isNotEmpty && japanese.length <= 400) {
      return KaraokeBlock(japanese: japanese, jaSize: jaSize, romajiSize: romajiSize);
    }
    return JaWithRomajiPlain(japanese, jaSize: jaSize, romajiSize: romajiSize);
  }
}

class JaWithRomajiPlain extends StatelessWidget {
  const JaWithRomajiPlain(this.japanese, {super.key, this.jaSize = 19, this.romajiSize = 15});
  final String japanese;
  final double jaSize;
  final double romajiSize;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      JaText(japanese, size: jaSize),
      const SizedBox(height: 2),
      RomajiText(japanese, size: romajiSize),
    ],
  );
}

/// Persian text block (RTL, selectable).
class FaText extends StatelessWidget {
  const FaText(this.text, {super.key, this.size = 16, this.color, this.weight = FontWeight.w400, this.speak = true});
  final String text;
  final double size;
  final Color? color;
  final FontWeight weight;

  /// Persian play button beside the text (fa_speak.dart); audio only on tap.
  final bool speak;
  @override
  Widget build(BuildContext context) {
    // the word being heard lights up while this text is read aloud (fa_karaoke.dart)
    final t = FaKaraokeText(
      text,
      selectable: true,
      style: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: size, height: 1.9, color: color ?? CN.text, fontWeight: weight),
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SizedBox(
        width: double.infinity,
        child: speak && VoiceService.maybe != null && text.trim().isNotEmpty
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: t), const SizedBox(width: 4), FaSpeakButton(text, size: size < 15 ? 26 : 30)])
            : t,
      ),
    );
  }
}

/// Splits Japanese text into sentences (keeps the terminal punctuation).
List<String> splitJapaneseSentences(String text) {
  final out = <String>[];
  final buf = StringBuffer();
  const enders = '。！？!?…';
  for (final ch in text.characters) {
    if (ch == '\n') {
      if (buf.toString().trim().isNotEmpty) out.add(buf.toString().trim());
      buf.clear();
      continue;
    }
    buf.write(ch);
    if (enders.contains(ch)) {
      out.add(buf.toString().trim());
      buf.clear();
    } else if ((ch == '」' || ch == '』') && out.isNotEmpty && buf.toString().trim() == ch) {
      // A closing quote right after a sentence ender belongs to the previous sentence.
      out[out.length - 1] = out.last + ch;
      buf.clear();
    }
  }
  if (buf.toString().trim().isNotEmpty) out.add(buf.toString().trim());
  return out.where((s) => s.isNotEmpty).toList();
}

/// Splits into paragraphs on blank lines / line breaks.
List<String> splitParagraphs(String text) =>
    text.split(RegExp(r'\n\s*\n|\r\n\s*\r\n|\n')).map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
