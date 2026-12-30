// The «درس‌ها و آزمون‌ها» block of the Academy tab: one card per new section. Kept in its own file so the hub
// (features/home/academy_hub_screen.dart) only adds one line.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/widgets/ruby_label.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'learn_routes.dart';
import 'learn_sides.dart';
import '../../core/mode/app_side.dart';

class LearnHubEntry {
  const LearnHubEntry(this.route, this.glyph, this.title, this.subtitle);
  final String route, glyph, title, subtitle;
}

const kLearnHubEntries = [
  LearnHubEntry('/learn/particles', 'は', 'حروف اضافه (助詞)', 'は، が، を، に، で… با کاربرد، مقایسه، اشتباه‌های رایج و تمرین'),
  LearnHubEntry('/learn/verbs', '活', 'فعل‌ها و زمان‌ها', 'صرف‌کننده‌ی همه‌ی فعل‌ها و صفت‌ها، درس زمان و نمود، تمرین صرف'),
  LearnHubEntry('/learn/keigo', '敬', 'کِیگو (زبان احترام)', 'تِینِیگو، سونکِیگو، کنجوگو؛ فعل‌های ویژه، جمله‌های اداری، تمرین'),
  LearnHubEntry('/learn/culture', '橋', 'پل فرهنگی', 'ایران و ژاپن کنار هم: تعارف، صدا زدن، آداب؛ و دانشنامه‌ی غذا و طب سنتی، با منبع'),
  LearnHubEntry('/learn/exams', '試', 'آزمون‌های مرحله‌ای و JLPT', 'N5 تا N1: واژه، گرامر، درک مطلب، شنیداری؛ زمان‌دار با نمره'),
];

class LearnHubSection extends StatelessWidget {
  const LearnHubSection({super.key, this.start = 0});
  final int start;
  @override
  Widget build(BuildContext context) {
    var i = start;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.school_rounded, size: 20, color: CN.accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('درس‌ها و آزمون‌ها', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: CN.accentText)),
              Text('حروف اضافه، فعل، کیگو، فرهنگ، ضرب‌المثل و آزمون', style: TextStyle(fontSize: 12, color: CN.textFaint)),
            ]),
          ),
        ]),
      ).stagger(i++),
      for (final e in kLearnHubEntries.where((e) => kLearnScreens.containsKey(e.route)))
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: PressableCard(
            key: Key('learn-${e.route.split('/').last}'),
            onTap: () => context.push(e.route),
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: CN.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: CN.primary.withValues(alpha: 0.3)),
                ),
                child: Text(e.glyph, style: JaText.style(size: 32, weight: FontWeight.w700, color: CN.primary)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(e.subtitle, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
                ]),
              ),
              Icon(forwardChevron, color: CN.textDim),
            ]),
          ),
        ).stagger(i++),
    ]);
  }
}

/// The Japanese-speaker side's Academy block (Japanese UI): its own features only (learn_sides.dart, side 'ja').
/// Placed by the side-aware Academy hub; never shown together with [LearnHubSection].
class LearnHubSectionJa extends StatelessWidget {
  const LearnHubSectionJa({super.key, this.start = 0});
  final int start;
  @override
  Widget build(BuildContext context) {
    var i = start;
    final fs = [for (final f in learnFeaturesFor('ja')) if (f.ready && kLearnScreens.containsKey(f.route)) f];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
          child: Row(children: [
            Icon(Icons.school_rounded, size: 22, color: CN.accent),
            const SizedBox(width: 10),
            Expanded(child: RubyLabel('ペルシア語《ご》を学《まな》ぶ', style: JaText.style(size: 19, weight: FontWeight.w900, color: CN.accentText).copyWith(height: 1.5))),
          ]),
        ).stagger(i++),
        for (final f in fs)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: PressableCard(
              key: Key('learnja-${f.route.split('/').last}'),
              onTap: () => context.push(f.route),
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(
                  width: 64,
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(18), border: Border.all(color: CN.primary.withValues(alpha: 0.3))),
                  child: Text(f.glyph, style: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: f.glyph.characters.length > 2 ? 18 : 30, fontWeight: FontWeight.w700, color: CN.primary)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    RubyLabel(f.title, style: JaText.style(size: 16.5, weight: FontWeight.w800).copyWith(height: 1.5)),
                    const SizedBox(height: 2),
                    RubyLabel(f.subtitle, style: JaText.style(size: 12.5, color: CN.textDim).copyWith(height: 1.5)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: CN.textDim),
              ]),
            ),
          ).stagger(i++),
      ]),
    );
  }
}
