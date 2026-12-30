// Shared pieces of the course screens. Each side draws in its own language and direction only:
//   Persian side (learns Japanese): Persian UI, RTL; Japanese lines with exact romaji from the pack.
//   Japanese side (learns Persian): Japanese UI with furigana (RubyLabel), LTR; Persian lines RTL with checked Latin.
// Audio = the app's synthesized voices (VOICEVOX / Edge / Piper), always labelled as synthesized.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/cn_widgets.dart';
import '../study/dna_sheet.dart' show DnaButton;
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../learn/fa/fa_course_screen.dart' show faStyle;
import '../study/learn_widgets.dart' show LangSpeakButton;
import 'course_model.dart';
import 'course_store.dart';

bool courseJa(BuildContext c) => AppSide.of(c) == AppSide.ja;

/// Learner-language text: Japanese with furigana on the Japanese side, Persian (RTL) on the Persian side.
class LText extends StatelessWidget {
  const LText(this.text, {super.key, this.size = 14.5, this.weight = FontWeight.w500, this.color, this.align, this.maxLines});
  final String text;
  final double size;
  final FontWeight weight;
  final Color? color;
  final TextAlign? align;
  final int? maxLines;
  @override
  Widget build(BuildContext context) {
    if (courseJa(context)) {
      return RubyLabel(text, style: JaText.style(size: size, weight: weight, color: color ?? CN.text).copyWith(height: 1.55), textAlign: align, maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis);
    }
    // Persian-side UI line: any Persian letter makes the paragraph RTL, also when it opens with a quoted Japanese
    // word («ねこです。» یعنی «گربه است».), which would otherwise turn the whole sentence LTR.
    final hasFa = RegExp('[\u0600-\u06ff]').hasMatch(text);
    return BidiText(text, direction: hasFa ? TextDirection.rtl : null, style: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: size, fontWeight: weight, color: color ?? CN.text, height: 1.6), textAlign: align, maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis);
  }
}

/// Target-language line: Japanese + romaji (Persian side) or Persian (RTL) + Latin (Japanese side).
class TText extends StatelessWidget {
  const TText({super.key, required this.text, this.latin, this.size = 22, this.showLatin = true, this.center = false});
  final String text;
  final String? latin;
  final double size;
  final bool showLatin, center;
  @override
  Widget build(BuildContext context) {
    final ja = courseJa(context);
    // Target text, its reading and the meaning below all hug the screen's start side (left on the Japanese side,
    // right on the Persian side), so a Persian word on an LTR screen (or Japanese on an RTL one) is not split from
    // its reading and meaning.
    final align = center ? TextAlign.center : (ja ? TextAlign.left : TextAlign.right);
    // A Persian answer written in Latin letters (Finglish, «in ketāb ast.») reads LTR even on the Japanese side.
    final faScript = !ja || RegExp('[\u0600-\u06ff]').hasMatch(text) || !RegExp('[A-Za-z]').hasMatch(text);
    final main = ja
        ? (faScript
            ? Directionality(textDirection: TextDirection.rtl, child: Text(text, textAlign: align, style: faStyle(size)))
            : RomanText(text, textAlign: align, style: faStyle(size)))
        : Directionality(textDirection: TextDirection.ltr, child: Text(text, textAlign: align, style: JaText.style(size: size, weight: FontWeight.w700)));
    return Column(crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      main,
      if (showLatin && (latin ?? '').isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 2), child: RomanText(latin!, textAlign: align, style: TextStyle(fontSize: size * 0.6, color: CN.textDim, fontStyle: FontStyle.italic))),
    ]);
  }
}

/// Play button for a target-language line (Japanese: the app's Japanese voice; Persian: the free Persian voices).
class TSpeak extends StatelessWidget {
  const TSpeak(this.text, {super.key, this.size = 36});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) {
    if (VoiceService.maybe == null || text.trim().isEmpty) return const SizedBox.shrink();
    if (courseJa(context)) return LangSpeakButton(text, 'fa', size: size);
    return SpeakButton(size: size, request: () => SpeakRequest(text, key: 'course:$text'));
  }
}

/// Sentence DNA of a course line (ruby markup stripped): the sheet with every piece, its reading, role and the tree.
class TDna extends StatelessWidget {
  const TDna(this.text, {super.key, this.size = 30});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) => DnaButton(rubyBase(text), size: size);
}

/// «آهسته» / 「ゆっくり」: the app's slow-playback switch (0.72×), shown where learners listen.
class SlowToggle extends StatefulWidget {
  const SlowToggle({super.key});
  @override
  State<SlowToggle> createState() => _SlowToggleState();
}

class _SlowToggleState extends State<SlowToggle> {
  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    if (vs == null) return const SizedBox.shrink();
    final on = vs.prefs.slow;
    return FilterChip(
      key: const Key('course-slow'),
      selected: on,
      showCheckmark: false,
      avatar: Icon(Icons.slow_motion_video_rounded, size: 18, color: on ? CN.onPrimary : CN.textDim),
      label: LText(courseJa(context) ? 'ゆっくり' : 'آهسته', size: 12.5, color: on ? CN.onPrimary : CN.text),
      selectedColor: CN.primary,
      onSelected: (v) async {
        await vs.prefs.setSlow(v);
        if (mounted) setState(() {});
      },
    );
  }
}

/// One line saying the voice is synthesized (spec: never claim native-speaker recordings).
class SynthNote extends StatelessWidget {
  const SynthNote({super.key});
  @override
  Widget build(BuildContext context) => LText(
        courseJa(context) ? '声《こえ》は合成音声《ごうせいおんせい》です（ネイティブの録音《ろくおん》ではありません）。' : 'صداها ساخته‌شده (سنتز) هستند، نه ضبط گوینده‌ی بومی.',
        size: 11.5,
        color: CN.textFaint,
      );
}

/// A picture word with its credit (tap the ⓘ: author, licence, source).
class CourseImage extends StatelessWidget {
  const CourseImage({super.key, required this.id, required this.pack, this.size = 120});
  final String id;
  final CoursePack pack;
  final double size;
  @override
  Widget build(BuildContext context) {
    final meta = (pack.images[id] as Map?)?.cast<String, dynamic>();
    return Stack(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.asset('assets/course_img/$id.jpg', key: Key('course-img-$id'), width: size, height: size, fit: BoxFit.cover, cacheWidth: (size * 2).round(),
            errorBuilder: (_, _, _) => SizedBox(width: size, height: size)),
      ),
      if (meta != null)
        PositionedDirectional(
          end: 2,
          bottom: 2,
          child: InkWell(
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => AlertDialog(
                content: Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText('${meta['commons']}\n${meta['author']}\n${meta['licence']}\n${meta['source']}', style: const TextStyle(fontSize: 12.5)),
                ),
              ),
            ),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: CN.bg.withValues(alpha: 0.7), shape: BoxShape.circle),
              child: Icon(Icons.info_outline_rounded, size: 14, color: CN.textDim),
            ),
          ),
        ),
    ]);
  }
}

/// The page frame of a course screen in the side's direction.
Widget coursePage(BuildContext context, {required String title, required Widget body, List<Widget> actions = const [], Widget? bottom}) {
  final ja = courseJa(context);
  return Directionality(
    textDirection: ja ? TextDirection.ltr : TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: LText(title, size: 17, weight: FontWeight.w800, maxLines: 1), actions: actions),
      body: body,
      bottomNavigationBar: bottom,
    ),
  );
}

/// Asks the age group before the course starts (each side separately; stored on the device; Settings can change it).
Future<AgeGroup?> showAgeGate(BuildContext context, AppSide side) => showDialog<AgeGroup>(
      context: context,
      barrierDismissible: false,
      builder: (c) {
        final ja = side == AppSide.ja;
        return Directionality(
          textDirection: ja ? TextDirection.ltr : TextDirection.rtl,
          child: AlertDialog(
            key: const Key('course-age-gate'),
            title: LText(ja ? '年齢《ねんれい》を選《えら》んでください' : 'گروه سنی خود را انتخاب کنید', size: 17, weight: FontWeight.w800),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LText(
                ja
                    ? 'コースの内容《ないよう》を年齢《ねんれい》に合《あ》わせます。体《からだ》や健康《けんこう》のことはどの年齢《ねんれい》でも科学《かがく》の言葉《ことば》で学《まな》べます。悪口《わるくち》・恋愛《れんあい》などは14歳《さい》から、大人向《おとなむ》けの俗語《ぞくご》は18歳《さい》以上《いじょう》だけです。この選択《せんたく》はこの端末《たんまつ》だけに保存《ほぞん》され、設定《せってい》でいつでも変《か》えられます。'
                    : 'محتوای دوره متناسب با سن شما تنظیم می‌شود. بدن و سلامت برای همه با زبان علمی آموزش داده می‌شود؛ فحش، رابطه‌ی عاشقانه و مانند آن از ۱۴ سال، و اصطلاحات جنسی بزرگسالان فقط برای ۱۸ سال به بالا. این انتخاب فقط روی همین دستگاه ذخیره می‌شود و در تنظیمات هر وقت بخواهید عوض می‌شود.',
                size: 13,
                color: CN.textDim,
              ),
              const SizedBox(height: 12),
              for (final g in AgeGroup.values)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton(
                    key: Key('age-${g.name}'),
                    onPressed: () => Navigator.of(c).pop(g),
                    child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: LText(g.label(side), size: 15, weight: FontWeight.w700)),
                  ),
                ),
            ]),
          ),
        );
      },
    );

/// A small labelled progress bar.
class SkillBar extends StatelessWidget {
  const SkillBar({super.key, required this.label, required this.value, this.sub});
  final String label;
  final double value;
  final String? sub;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: LText(label, size: 13.5, weight: FontWeight.w700)),
            if (sub != null) LText(sub!, size: 12, color: CN.textDim),
          ]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: 8, backgroundColor: CN.line, color: value >= 0.8 ? CN.success : (value >= 0.6 ? CN.accent : CN.primary)),
          ),
        ]),
      );
}

String courseNum(BuildContext c, Object n) => courseJa(c) ? '$n' : faDigitsAlways(n);
