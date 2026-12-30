// Entry points of the learning tools from the rest of the app: start-up init, the Academy section, and the
// sentence actions shown under a translation.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/widgets/cn_widgets.dart';
import 'learn_core.dart';
import 'study_routes.dart';
import 'review_reminder.dart';
import 'srs.dart';
import '../course/course_store.dart' show CourseAge;
import '../../core/mode/app_side.dart';
import '../../core/notify/section_notify.dart';

Future<void> initLearning() async {
  try {
    await Future.wait([LearnPrefs.load(), SrsPrefs.load(), CourseAge.load()]);
    ReviewReminder.I.install();
    // the notifications screen's «reviews» switch is the flashcards' own reminder setting
    SectionNotify.reviewsChanged = (on) => SrsPrefs.reminders.value = on;
  } catch (_) {}
}

/// Academy tab: one card that opens the tools, with the flashcards due now.
class LearnToolsSection extends StatefulWidget {
  const LearnToolsSection({super.key});
  @override
  State<LearnToolsSection> createState() => _LearnToolsSectionState();
}

class _LearnToolsSectionState extends State<LearnToolsSection> {
  int? _due;
  @override
  void initState() {
    super.initState();
    SrsStore.open().then((s) {
      if (mounted) setState(() => _due = s.dueCount());
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PressableCard(
          key: const Key('academy-learn-tools'),
          onTap: () => context.push('/study'),
          border: CN.accent.withValues(alpha: 0.4),
          child: Row(children: [
            Icon(Icons.auto_awesome_rounded, color: CN.accentText, size: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('ابزارهای یادگیری', '学習ツール'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(tr('ترجمه‌ی دوتکه، فوریگانا ساز، معنای عمیق، کارت‌های مرور، آزمایشگاه لحن، دی‌ان‌ای جمله', '二つに分けた訳・ふりがな・深い意味・復習カード・話し方ラボ・文のDNA'),
                    style: TextStyle(fontSize: 12.5, color: CN.textDim)),
              ]),
            ),
            if ((_due ?? 0) > 0) TagChip(tr('${faDigits(_due!)} مرور', '復習 ${_due!}'), color: CN.primaryText, icon: Icons.style_rounded),
          ]),
        ),
      );
}

/// Buttons under a picked sentence: deep meaning, tone lab, sentence DNA (and split translation for the whole text).
class SentenceLearnActions extends StatelessWidget {
  const SentenceLearnActions({super.key, required this.sentence, this.paragraph, this.fullText});
  final String sentence;
  final String? paragraph;
  final String? fullText;

  @override
  Widget build(BuildContext context) {
    void go(String tool, String text, {String? ctx}) => unawaited(context.push(studyPath(tool, text, context: ctx)));
    return Wrap(spacing: 8, runSpacing: 8, children: [
      ActionChip(key: const Key('act-deep'), avatar: Icon(Icons.psychology_alt_rounded, size: 18, color: CN.accentText), label: Text(L.t('معنای عمیق', '深い意味')), onPressed: () => go('deep', sentence, ctx: paragraph)),
      ActionChip(key: const Key('act-dna'), avatar: Icon(Icons.account_tree_rounded, size: 18, color: CN.accentText), label: Text(L.t('دی‌ان‌ای جمله', '文のDNA')), onPressed: () => go('dna', sentence, ctx: paragraph)),
      ActionChip(key: const Key('act-tone'), avatar: Icon(Icons.tune_rounded, size: 18, color: CN.accentText), label: Text(L.t('آزمایشگاه لحن', 'トーンラボ')), onPressed: () => go('tone', sentence)),
      if (fullText != null && fullText!.trim().isNotEmpty)
        ActionChip(key: const Key('act-split'), avatar: Icon(Icons.vertical_split_rounded, size: 18, color: CN.accentText), label: Text(L.t('ترجمه‌ی دوتکه', '対訳ビュー')), onPressed: () => go('split', fullText!.length > 2000 ? fullText!.substring(0, 2000) : fullText!)),
      ActionChip(key: const Key('act-furigana'), avatar: Icon(Icons.text_rotation_none_rounded, size: 18, color: CN.accentText), label: Text(L.t('فوریگانا', 'ふりがな')), onPressed: () => go('furigana', sentence)),
    ]);
  }
}
