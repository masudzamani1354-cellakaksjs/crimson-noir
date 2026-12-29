// Persian text that lights up the word being heard while the app's voice reads THIS text (any screen, any play
// button: FaSpeakButton, slang, phrases, course, the mini-player's replay). Word timings come from Edge's own word
// boundaries (backend ≥ 1.7.6) or a syllable estimate (fa/fa_speech.dart); VoiceService reports the word as a
// range of the original text, so digits read as words or «می خواهم» read as one word still light the right word.
// Only the text that is playing follows the position ticks (PlaybackSelector), so long lists stay smooth.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../fa/fa_speech.dart' show faWordRangeAt;
import '../voice_service.dart';
import 'speak.dart';

/// The highlighted word of [text] in [pb], null when [text] is not being read. (-1, -1) = playing, no word yet.
@visibleForTesting
(int, int)? faKaraokeRange(String text, Playback pb, SpeakRequest? last) {
  if (last == null || last.lang != 'fa' || last.text != text || pb.key != last.key || !(pb.playing || pb.loading)) return null;
  if (pb.charPos < 0 || pb.charPos >= text.length) return (-1, -1);
  if (pb.charEnd > pb.charPos && pb.charEnd <= text.length) return (pb.charPos, pb.charEnd);
  final r = faWordRangeAt(text, pb.charPos);
  return r ?? (-1, -1);
}

class FaKaraokeText extends StatelessWidget {
  const FaKaraokeText(this.text, {super.key, required this.style, this.selectable = false, this.maxLines, this.overflow, this.textAlign});
  final String text;
  final TextStyle style;
  final bool selectable;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  static TextStyle highlight(TextStyle s) => s.copyWith(color: VoiceColors.onKaraoke, background: Paint()..color = VoiceColors.karaoke);

  Widget _plain() => selectable
      ? SelectableText(text, style: style, textAlign: textAlign, textDirection: TextDirection.rtl)
      : Text(text, style: style, maxLines: maxLines, overflow: overflow, textAlign: textAlign, textDirection: TextDirection.rtl);

  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    if (vs == null || text.isEmpty) return _plain();
    return PlaybackSelector<(int, int)?>(
      select: (pb) => faKaraokeRange(text, pb, vs.lastRequest),
      builder: (context, r) {
        if (r == null) return _plain();
        final (s, e) = r;
        final span = s < 0
            ? TextSpan(text: text, style: style)
            : TextSpan(style: style, children: [
                if (s > 0) TextSpan(text: text.substring(0, s)),
                TextSpan(text: text.substring(s, e), style: highlight(style)),
                if (e < text.length) TextSpan(text: text.substring(e)),
              ]);
        return selectable
            ? SelectableText.rich(span, textAlign: textAlign, textDirection: TextDirection.rtl, key: const Key('fa-karaoke-on'))
            : Text.rich(span, maxLines: maxLines, overflow: overflow, textAlign: textAlign, textDirection: TextDirection.rtl, key: const Key('fa-karaoke-on'));
      },
    );
  }
}

/// Default Persian text style (same as FaText).
TextStyle faKaraokeStyle({double size = 16, Color? color, FontWeight weight = FontWeight.w400}) =>
    TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: size, height: 1.9, color: color ?? CN.text, fontWeight: weight);
