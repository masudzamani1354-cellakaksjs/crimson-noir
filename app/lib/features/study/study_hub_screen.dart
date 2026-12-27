// «ابزارهای یادگیری» / 学習ツール — the six learning tools in one place, for both directions, plus today's flashcard
// review. Opened from the Academy tab (and from a translation's sentence actions).
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'learn_core.dart';
import 'learn_widgets.dart';
import 'review_reminder.dart';
import 'srs.dart';

class LearnTool {
  const LearnTool(this.id, this.glyphFa, this.fa, this.ja, this.subFa, this.subJa, {this.glyphJa});
  final String id, glyphFa, fa, ja, subFa, subJa;

  /// The Japanese-speaker side's glyph when the twin tool differs (furigana ↔ Persian harakat).
  final String? glyphJa;
  String get glyph => LearnPrefs.side.value == LearnerSide.ja ? (glyphJa ?? glyphFa) : glyphFa;
}

const kLearnTools = [
  LearnTool('split', '対', 'ترجمه‌ی دوتکه', '対訳ビュー', 'جمله‌به‌جمله کنار ترجمه؛ هر واژه با معادلش روشن می‌شود', '一文ずつ並べて、単語と訳語を対応表示'),
  // twins: furigana (Persian side, reads Japanese) ↔ Persian harakat + Finglish (Japanese side, reads Persian)
  LearnTool('furigana', 'ふ', 'فوریگانا ساز', 'ペルシア語の母音記号（ハラカート）', 'هیراگانا بالای کانجی، روی گوشی و بدون اینترنت؛ هیچ خوانشی حدس زده نمی‌شود', 'ペルシア語の文に、確かめた母音記号とローマ字読みをつけます', glyphJa: 'اَ'),
  LearnTool('deep', '深', 'معنای عمیق', '深い意味', 'چرا این‌طور می‌گویند، چه حسی دارد، کجا اشتباه فهمیده می‌شود', 'なぜそう言うのか、ニュアンス、誤解しやすい点'),
  LearnTool('cards', '札', 'کارت‌های مرور', '単語カード', 'واژه‌های لمس‌شده خودکار کارت می‌شوند؛ مرور با SM-2', 'タップした単語が自動でカードに。SM-2で復習'),
  LearnTool('tone', '調', 'آزمایشگاه لحن', 'トーンラボ', 'یک جمله در لحن‌های رسمی، عاشقانه، سرد، بی‌ادب، ادبی و…', '同じ文をいろいろな文体で'),
  LearnTool('dna', '核', 'دی‌ان‌ای جمله', '文のDNA', 'همه‌ی تکه‌ها، ساخت فعل، معنای پنهان و درخت جمله', 'すべての部品、動詞の組み立て、隠れた意味、文の木'),
];

class StudyHubScreen extends StatelessWidget {
  const StudyHubScreen({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<LearnerSide>(
        valueListenable: LearnPrefs.side,
        builder: (context, side, _) => Scaffold(
          appBar: AppBar(title: Text(L.t('ابزارهای یادگیری', '学習ツール'))),
          body: ListView(
            padding: cnPagePadding(context, top: 8),
            children: [
              const SizedBox(height: 12),
              enter(const SrsTodayCard(), 0),
              const SizedBox(height: 12),
              LayoutBuilder(builder: (context, c) {
                final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 600 ? 2 : 1);
                final w = (c.maxWidth - (cols - 1) * 12) / cols;
                return Wrap(spacing: 12, runSpacing: 12, children: [
                  for (final (i, t) in kLearnTools.indexed) SizedBox(width: w, child: enter(_ToolCard(tool: t), i + 1)),
                ]);
              }),
            ],
          ),
        ),
      );
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.tool});
  final LearnTool tool;
  @override
  Widget build(BuildContext context) => PressableCard(
        key: Key('learn-tool-${tool.id}'),
        onTap: () => context.push(tool.id == 'cards' ? '/study/review' : '/study/${tool.id}'),
        child: Row(children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: CN.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: CN.primary.withValues(alpha: 0.3)),
            ),
            child: Text(tool.glyph, style: JaText.style(size: 28, weight: FontWeight.w700, color: CN.primaryText)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(L.t(tool.fa, tool.ja), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(L.t(tool.subFa, tool.subJa), style: TextStyle(fontSize: 12, color: CN.textDim)),
            ]),
          ),
          Icon(forwardChevron, color: CN.textDim),
        ]),
      );
}

/// Today's reviews: due now, done today vs goal, streak; review / list / settings.
class SrsTodayCard extends StatefulWidget {
  const SrsTodayCard({super.key});
  @override
  State<SrsTodayCard> createState() => _SrsTodayCardState();
}

class _SrsTodayCardState extends State<SrsTodayCard> {
  SrsStore? _s;
  bool? _notify;

  @override
  void initState() {
    super.initState();
    SrsStore.open().then((s) {
      if (mounted) setState(() => _s = s);
    }, onError: (_) {});
    ReviewReminder.I.allowed().then((v) {
      if (mounted) setState(() => _notify = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const SkeletonCard(lines: 2);
    return ListenableBuilder(
      listenable: Listenable.merge([s, SrsPrefs.autoAdd, SrsPrefs.reminders, SrsPrefs.dailyGoal]),
      builder: (context, _) {
        final due = s.dueCount(lang: LearnPrefs.side.value.target);
        final today = s.reviewedToday();
        final goal = SrsPrefs.dailyGoal.value;
        return Container(
          key: const Key('srs-today'),
          padding: const EdgeInsets.all(16),
          decoration: CN.card(radius: 22, glow: due > 0 ? CN.accent : null),
          child: Material(type: MaterialType.transparency, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              SizedBox(
                width: 54,
                height: 54,
                child: Stack(alignment: Alignment.center, children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: (today / goal).clamp(0.0, 1.0)),
                    duration: CN.slow,
                    builder: (c, v, _) => CircularProgressIndicator(value: v, strokeWidth: 5, color: CN.accent, backgroundColor: CN.surfaceHigh),
                  ),
                  Text(L.t(faDigits(today), '$today'), style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(L.t('مرور امروز', '今日の復習'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  Text(
                    L.t('${faDigits(due)} کارت آماده‌ی مرور · هدف ${faDigits(goal)} · ${faDigits(s.streak())} روز پشت سر هم · ${faDigits(s.total)} کارت',
                        '復習待ち $due 枚 · 目標 $goal · 連続 ${s.streak()} 日 · 全 ${s.total} 枚'),
                    style: TextStyle(fontSize: 12, color: CN.textDim),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                key: const Key('srs-review'),
                onPressed: () => context.push(due == 0 ? '/study/review?all=1' : '/study/review'),
                icon: const Icon(Icons.style_rounded, size: 18),
                label: Text(due == 0 ? L.t('تمرین آزاد', '自由練習') : L.t('شروع مرور', '復習を始める')),
              ),
              OutlinedButton.icon(onPressed: () => context.push('/study/cards'), icon: const Icon(Icons.list_alt_rounded, size: 18), label: Text(L.t('همه‌ی کارت‌ها', 'すべてのカード'))),
            ]),
            const SizedBox(height: 4),
            SwitchListTile(
              key: const Key('srs-auto'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: SrsPrefs.autoAdd.value,
              onChanged: (v) => SrsPrefs.set(auto: v),
              title: Text(L.t('واژه‌های لمس‌شده خودکار کارت شوند', 'タップした単語を自動でカードにする'), style: const TextStyle(fontSize: 13)),
            ),
            SwitchListTile(
              key: const Key('srs-remind'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: SrsPrefs.reminders.value,
              onChanged: (v) => SrsPrefs.set(remind: v),
              title: Text(L.t('یادآوری مرور', '復習リマインダー'), style: const TextStyle(fontSize: 13)),
              subtitle: Text(
                _notify == true
                    ? L.t('اعلان‌ها از قبل مجازند؛ وقت مرور خبر می‌دهیم.', '通知は許可済みです。復習時間にお知らせします。')
                    : L.t('برنامه اجازه‌ی تازه نمی‌خواهد؛ چون اعلان‌ها مجاز نیستند، فقط شمارش داخل برنامه نشان داده می‌شود.', '新たな許可は求めません。通知が許可されていないため、アプリ内の件数表示のみです。'),
                style: TextStyle(fontSize: 11, color: CN.textFaint),
              ),
            ),
            Row(children: [
              Text(L.t('هدف روزانه', '1日の目標'), style: const TextStyle(fontSize: 13)),
              Expanded(
                child: Slider(
                  key: const Key('srs-goal'),
                  value: goal.toDouble(),
                  min: 5,
                  max: 100,
                  divisions: 19,
                  label: '$goal',
                  onChanged: (v) => SrsPrefs.set(goal: v.round()),
                ),
              ),
            ]),
          ])),
        );
      },
    );
  }
}
