// Pieces added to the lesson page by the Academy:
//   CultureCapsule  — «کپسول فرهنگی» / 「文化《ぶんか》カプセル」 at the end of each lesson: one short topic from the app's
//                     sourced culture pack (assets/content/culture.json; Wikipedia / Bunka-chō … per topic), chosen by
//                     the lesson's own words (greetings → greeting, tea / food → table, names → address …), else in turn.
//                     Persian side reads about Japan, Japanese side about Iran; sources listed.
//   pickCultureTopic — the choice (pure, tested).
//   LessonAcademyCard — the lesson's real-task step and its open mistakes, under the stages.
import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/mode/app_side.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../learn/learn_pack.dart';
import '../course_model.dart';
import '../course_widgets.dart';
import 'academy_store.dart';
import 'error_notebook.dart';
import 'real_task.dart';

const Map<String, List<String>> _topicWords = {
  'greeting': ['سلام', 'خداحافظ', 'صبح بخیر', 'あいさつ', 'こんにちは', 'おはよう', 'さようなら', '挨拶'],
  'table': ['غذا', 'چای', 'رستوران', 'نان', '食', 'お茶', 'レストラン', 'ごはん', 'いただきます', '飲'],
  'address': ['اسم', 'آقا', 'خانم', 'さん', '名前', 'なまえ', '先生'],
  'register': ['شما', 'مؤدب', 'رسمی', '敬語', 'ていねい', 'です', 'ます'],
  'taarof': ['تعارف', 'بفرمایید', 'قابل', '遠慮', 'どうぞ'],
  'home': ['خانه', 'مهمان', 'خونه', '家', 'お邪魔', '訪'],
  'no': ['نه', 'نمی', 'いいえ', '断', 'けっこう', 'ちょっと'],
  'newyear': ['نوروز', 'سال نو', '正月', 'お年玉', '新年'],
  'bath': ['حمام', 'お風呂', '温泉', '風呂'],
};

/// The culture topic for a lesson: the topic whose words appear most in the lesson's title, goal and items, else
/// topics in turn by lesson number. [topics] = culture.json topics.
Map<String, dynamic>? pickCultureTopic(CLesson l, List<Map<String, dynamic>> topics) {
  if (topics.isEmpty) return null;
  final hay = [l.title, l.goal, for (final it in l.items) '${it.text} ${it.meaning}'].join(' ');
  String? best;
  var n = 0;
  for (final e in _topicWords.entries) {
    final c = e.value.where(hay.contains).length;
    if (c > n && topics.any((t) => t['id'] == e.key)) {
      n = c;
      best = e.key;
    }
  }
  if (best != null) return topics.firstWhere((t) => t['id'] == best);
  return topics[(l.n <= 0 ? 0 : l.n - 1) % topics.length];
}

class CultureCapsule extends StatelessWidget {
  const CultureCapsule({super.key, required this.lesson, required this.side});
  final CLesson lesson;
  final AppSide side;
  @override
  Widget build(BuildContext context) {
    final fa = side == AppSide.fa;
    return FutureBuilder<Map<String, dynamic>>(
      future: LearnPacks.load('culture'),
      builder: (context, snap) {
        final topics = [for (final t in (snap.data?['topics'] as List? ?? const [])) if (t is Map) t.cast<String, dynamic>()];
        final t = pickCultureTopic(lesson, topics);
        if (t == null) return const SizedBox.shrink();
        final title = (fa ? t['title_fa'] : t['title_ja']) as String? ?? '';
        final body = (fa ? t['japan_fa'] : t['iran_ja']) as String? ?? '';
        final compare = (fa ? t['compare_fa'] : t['compare_ja']) as String? ?? '';
        final tips = [for (final x in ((fa ? t['tips_fa'] : t['tips_ja']) as List? ?? const [])) '$x'];
        final sources = [for (final s in (t['sources'] as List? ?? snap.data?['sources'] as List? ?? const [])) if (s is Map) '${s['title']}' else '$s'];
        return Container(
          key: const Key('culture-capsule'),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: CN.card(glow: CN.accent),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.local_florist_rounded, color: CN.accent, size: 20),
              const SizedBox(width: 6),
              Expanded(child: LText(fa ? 'کپسول فرهنگی' : '文化《ぶんか》カプセル', size: 13, weight: FontWeight.w900, color: CN.accentText)),
              FeatureNewBadge(ja: !fa),
            ]),
            const SizedBox(height: 6),
            LText(title, size: 15.5, weight: FontWeight.w900),
            const SizedBox(height: 4),
            LText(body, size: 13.5),
            if (compare.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: LText(compare, size: 13, color: CN.textDim)),
            if (tips.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: LText('💡 ${tips.first}', size: 13)),
            if (sources.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Directionality(textDirection: TextDirection.ltr, child: Text(sources.take(3).join('\n'), style: TextStyle(fontSize: 10.5, color: CN.textFaint))),
              ),
          ]),
        );
      },
    );
  }
}

/// Under the lesson's stages: the real task (open after the exam is passed) and this lesson's open mistakes.
class LessonAcademyCard extends StatelessWidget {
  const LessonAcademyCard({super.key, required this.pack, required this.lesson, required this.side, required this.passed, required this.maxAge});
  final CoursePack pack;
  final CLesson lesson;
  final AppSide side;
  final bool passed;
  final int maxAge;
  @override
  Widget build(BuildContext context) {
    final fa = side == AppSide.fa;
    final st = AcademyStore.instanceOrNull;
    final done = st?.realTasksDone(side).contains(lesson.id) ?? false;
    final mistakes = st?.openMistakes(side, lesson: lesson.id) ?? 0;
    return Container(
      key: const Key('lesson-academy'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(done ? Icons.check_circle_rounded : (passed ? Icons.storefront_rounded : Icons.lock_rounded), color: done ? CN.success : (passed ? CN.accent : CN.textFaint), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LText(fa ? 'قدم آخر: کار واقعی' : '最後《さいご》のステップ：本番《ほんばん》', size: 14, weight: FontWeight.w900),
              LText(
                done
                    ? (fa ? 'انجام شد ✓ — هر وقت خواستید دوباره تمرین کنید.' : 'できました ✓ いつでももう一度《いちど》できます。')
                    : passed
                        ? (fa ? 'با جمله‌های همین درس، با هوش مصنوعی یک کار واقعی انجام دهید.' : 'このレッスンの文《ぶん》で、AIと本番《ほんばん》の練習《れんしゅう》をします。')
                        : (fa ? 'بعد از قبولی در امتحان باز می‌شود.' : 'テストに合格《ごうかく》すると開《ひら》きます。'),
                size: 12,
                color: CN.textDim,
              ),
            ]),
          ),
          FilledButton.tonal(
            key: const Key('open-real-task'),
            onPressed: passed ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RealTaskScreen(pack: pack, lesson: lesson, side: side))) : null,
            child: LText(fa ? 'شروع' : 'はじめる', size: 13, weight: FontWeight.w800),
          ),
        ]),
        if (mistakes > 0) ...[
          const Divider(height: 18),
          InkWell(
            key: const Key('lesson-mistakes-open'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ErrorNotebookScreen(pack: pack, side: side, maxAge: maxAge, lessonId: lesson.id))),
            child: Row(children: [
              Icon(Icons.menu_book_rounded, color: CN.errorText, size: 20),
              const SizedBox(width: 8),
              Expanded(child: LText(fa ? '${faDigitsAlways(mistakes)} اشتباه این درس در دفترچه منتظر مرور است' : 'このレッスンのまちがい $mistakes こが、ノートで復習《ふくしゅう》を待《ま》っています', size: 12.5, weight: FontWeight.w700)),
              Icon(forwardChevron, color: CN.textDim),
            ]),
          ),
        ],
      ]),
    );
  }
}
