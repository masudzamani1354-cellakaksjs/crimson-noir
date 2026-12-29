// Course screens. The tab «صفر تا صد» / 「ゼロから」 sits in the middle of the bottom bar next to the Academy, and a
// big card in the middle of Home opens it. Each side gets its own course (CourseTab picks the side's pack; the
// other side's course is never shown):
//   CourseHome     — age gate (first time), continue, placement test, dashboard, levels → chapters → units →
//                    lessons, level exams, final exam, optional tracks, dialects, «my lessons» from the translator
//   LessonScreen   — explanation, words (picture, audio, slow), examples, grammar, dialogue, sensitive items
//                    (meaning, intensity, when OK), practice → quiz → more practice when weak
//   AnalysisScreen — «تحلیل مهارت‌های من» / 「わたしのスキル分析」: why, not only where; «رفع این مشکل»
//   RemedialScreen — the personal mini-course for one cause, re-test with new items, other style when failed
//   DialectScreen, MyLessonsScreen
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ruby_label.dart';
import '../assistant/assistant_logic.dart' show AssistantContext;
import '../assistant/assistant_screen.dart' show AskAiButton;
import '../learn/learn_pack.dart';
import '../learn/learn_widgets.dart' show SourcesCard, LearnExample;
import '../learn/fa/fa_course_screen.dart' show FaLine;
import '../study/srs.dart';
import 'course_diagnosis.dart';
import 'course_exercises.dart';
import 'course_model.dart';
import 'course_practice.dart';
import 'course_remedial.dart';
import 'course_store.dart';
import 'course_widgets.dart';

/// Seeds: a new random order every session (answers are never in the same place twice in a row).
int _seed() => DateTime.now().microsecondsSinceEpoch & 0x7fffffff;

/// The tab: the side's own course.
class CourseTab extends StatelessWidget {
  const CourseTab({super.key});
  @override
  Widget build(BuildContext context) {
    final side = AppSide.of(context);
    return CourseHome(key: ValueKey('course-${side.name}'), side: side);
  }
}

class CourseHome extends StatefulWidget {
  const CourseHome({super.key, required this.side});
  final AppSide side;
  @override
  State<CourseHome> createState() => _CourseHomeState();
}

class _CourseHomeState extends State<CourseHome> {
  CourseStore? _store;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    CourseStore.open().then((s) {
      if (!mounted) return;
      setState(() => _store = s);
      s.addListener(_changed);
    }, onError: (_) {});
    CourseAge.load().then((_) {
      if (mounted) setState(() {});
    });
    CourseAge.revision.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store?.removeListener(_changed);
    CourseAge.revision.removeListener(_changed);
    super.dispose();
  }

  Future<void> _ensureAge() async {
    if (_asked || CourseAge.of(widget.side) != null) return;
    _asked = true;
    final g = await showAgeGate(context, widget.side);
    if (g != null) await CourseAge.set(widget.side, g);
  }

  @override
  Widget build(BuildContext context) {
    final ja = widget.side == AppSide.ja;
    return Directionality(
      textDirection: ja ? TextDirection.ltr : TextDirection.rtl,
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: ValueListenableBuilder<int>(
            valueListenable: LearnPacks.revision,
            builder: (context, _, _) => FutureBuilder<CoursePack>(
              future: loadCourse(widget.side),
              builder: (context, snap) {
                if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: LText('${snap.error}')));
                if (!snap.hasData) return const Center(child: CNLoader(size: 22));
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) unawaited(_ensureAge());
                });
                return _body(context, snap.data!, ja);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, CoursePack pack, bool ja) {
    final age = CourseAge.of(widget.side);
    final maxAge = age?.maxAge ?? 0;
    final done = _store?.lessonsDone(widget.side) ?? const {};
    final visible = pack.lessonsFor(maxAge);
    final hidden = pack.lessons.length - visible.length;
    final next = visible.where((l) => !done.containsKey(l.id)).firstOrNull;
    final rows = <Widget>[
      _Header(pack: pack, side: widget.side, age: age, done: done.length, total: visible.length),
      const SizedBox(height: 12),
      _Actions(pack: pack, side: widget.side, next: next, maxAge: maxAge, store: _store),
      const SizedBox(height: 8),
      if (hidden > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: LText(ja ? '年齢《ねんれい》の設定《せってい》で $hidden レッスンをかくしています（設定《せってい》で変《か》えられます）。' : '${faDigitsAlways(hidden)} درس به خاطر گروه سنی پنهان است (در تنظیمات قابل تغییر است).', size: 12, color: CN.textFaint),
        ),
    ];
    for (final lv in pack.levels) {
      final ls = lv.lessons.where((l) => l.age <= maxAge).toList();
      if (ls.isEmpty) continue;
      rows.add(_LevelHeader(level: lv, done: ls.where((l) => done.containsKey(l.id)).length, total: ls.length));
      for (final ch in lv.chapters) {
        final chLessons = [for (final u in ch.units) ...u.lessons.where((l) => l.age <= maxAge)];
        if (chLessons.isEmpty) continue;
        rows.add(Padding(padding: const EdgeInsets.fromLTRB(4, 14, 4, 4), child: LText(ch.title, size: 15.5, weight: FontWeight.w900, color: CN.accentText)));
        for (final u in ch.units) {
          final us = u.lessons.where((l) => l.age <= maxAge).toList();
          if (us.isEmpty) continue;
          rows.add(Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 4), child: LText(u.title, size: 13, weight: FontWeight.w800, color: CN.textDim)));
          for (final l in us) {
            rows.add(_LessonTile(lesson: l, score: done[l.id], onTap: () => _openLesson(pack, l, maxAge)));
          }
        }
      }
      rows.add(_ExamButton(
        key: Key('level-exam-${lv.id}'),
        label: ja ? '${rubyBase(lv.title)}のまとめテスト' : 'آزمون پایان سطح ${lv.id}',
        onTap: () => _exam(pack, ls, maxAge, kind: 'level', ref: lv.id, title: ja ? '${lv.id} まとめテスト' : 'آزمون سطح ${lv.id}'),
      ));
    }
    rows.add(_ExamButton(
      key: const Key('final-exam'),
      label: ja ? '総合《そうごう》テスト（コース全体《ぜんたい》）' : 'آزمون جامع پایان دوره',
      big: true,
      onTap: () => _exam(pack, visible, maxAge, kind: 'final', ref: 'all', title: ja ? '総合《そうごう》テスト' : 'آزمون جامع', n: 40),
    ));
    rows.add(_Extras(pack: pack, maxAge: maxAge, side: widget.side));
    rows.add(_TileLink(
      key: const Key('course-dialects'),
      icon: Icons.record_voice_over_rounded,
      title: ja ? '方言《ほうげん》とイランのほかの言葉《ことば》（希望者《きぼうしゃ》だけ）' : 'لهجه‌های ژاپن و زبان اوکیناوایی (اختیاری)',
      sub: ja ? 'テヘラン・ホラーサーン…、ギラキ語《ご》・クルド語《ご》などの紹介《しょうかい》' : 'کانسای، کیوتو، هاکاتا، توسا، ناگویا…',
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DialectScreen(pack: pack))),
    ));
    rows.add(_TileLink(
      key: const Key('course-my-lessons'),
      icon: Icons.bookmark_add_rounded,
      title: ja ? 'わたしのレッスン（翻訳《ほんやく》から）' : 'درس‌های من (از مترجم)',
      sub: ja ? '翻訳《ほんやく》した文《ぶん》・歌詞《かし》・字幕《じまく》で練習《れんしゅう》' : 'تمرین با جمله، ترانه یا زیرنویسی که ترجمه کرده‌اید',
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MyLessonsScreen(pack: pack, side: widget.side))),
    ));
    rows.add(SourcesCard(sources: pack.sources, ja: ja));
    rows.add(const SizedBox(height: 90));
    return ListView.builder(padding: cnPagePadding(context, top: 10), itemCount: rows.length, itemBuilder: (_, i) => rows[i]);
  }

  void _openLesson(CoursePack pack, CLesson l, int maxAge) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LessonScreen(pack: pack, lesson: l, side: widget.side, maxAge: maxAge)));

  void _exam(CoursePack pack, List<CLesson> ls, int maxAge, {required String kind, required String ref, required String title, int n = 30}) {
    final ex = ExerciseBuilder(pack, seed: _seed(), maxAge: maxAge, mode: kind == 'final' ? 'final' : 'exam').exam(ls, n: n);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PracticeScreen(
        pack: pack,
        exercises: ex,
        mode: kind == 'final' ? 'final' : 'exam',
        title: title,
        secondsPerQuestion: 45,
        onFinish: (c, r) {
          final ok = r.where((x) => x.$2).length;
          CourseStore.instanceOrNull?.addExam(widget.side, kind, ref, ok, r.length);
          return _ExamVerdict(ratio: r.isEmpty ? 0 : ok / r.length, finalExam: kind == 'final', side: widget.side);
        },
      ),
    ));
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.pack, required this.side, required this.age, required this.done, required this.total});
  final CoursePack pack;
  final AppSide side;
  final AgeGroup? age;
  final int done, total;
  @override
  Widget build(BuildContext context) {
    final ja = side == AppSide.ja;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: CN.card(glow: CN.primary),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: LText(pack.title, size: 22, weight: FontWeight.w900)),
          FeatureNewBadge(ja: ja),
        ]),
        const SizedBox(height: 6),
        LText(pack.intro, size: 13, color: CN.textDim, maxLines: 4),
        const SizedBox(height: 10),
        ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: total == 0 ? 0 : done / total, minHeight: 8, color: CN.primary, backgroundColor: CN.line)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: LText(ja ? 'レッスン $done / $total' : '${faDigitsAlways(done)} از ${faDigitsAlways(total)} درس', size: 12.5, color: CN.textDim)),
          if (age != null)
            ActionChip(
              key: const Key('course-age-chip'),
              avatar: Icon(Icons.person_rounded, size: 16, color: CN.textDim),
              label: LText(age!.label(side), size: 12),
              onPressed: () async {
                final g = await showAgeGate(context, side);
                if (g != null) await CourseAge.set(side, g);
              },
            ),
        ]),
      ]),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.pack, required this.side, required this.next, required this.maxAge, required this.store});
  final CoursePack pack;
  final AppSide side;
  final CLesson? next;
  final int maxAge;
  final CourseStore? store;
  @override
  Widget build(BuildContext context) {
    final ja = side == AppSide.ja;
    final placed = store?.placement(side);
    Widget btn(Key k, IconData ic, String label, VoidCallback onTap, {bool primary = false}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: primary
                ? FilledButton.icon(key: k, onPressed: onTap, icon: Icon(ic, size: 18), label: LText(label, size: 13, color: CN.onPrimary, weight: FontWeight.w800, maxLines: 1))
                : OutlinedButton.icon(key: k, onPressed: onTap, icon: Icon(ic, size: 18), label: LText(label, size: 13, weight: FontWeight.w700, maxLines: 1)),
          ),
        );
    return Column(children: [
      Row(children: [
        if (next != null)
          btn(const Key('course-continue'), Icons.play_arrow_rounded, ja ? '続《つづ》ける' : 'ادامه', primary: true,
              () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LessonScreen(pack: pack, lesson: next!, side: side, maxAge: maxAge)))),
        btn(const Key('course-placement'), Icons.flag_rounded, ja ? 'レベル判定《はんてい》' : 'تعیین سطح', () => _placement(context)),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        btn(const Key('course-analysis'), Icons.insights_rounded, ja ? 'スキル分析《ぶんせき》' : 'تحلیل مهارت‌ها',
            () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AnalysisScreen(pack: pack, side: side, maxAge: maxAge)))),
        btn(const Key('course-review'), Icons.style_rounded, ja ? '復習《ふくしゅう》' : 'مرور', () => context.push('/study/review')),
      ]),
      if (placed != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: LText(ja ? 'レベル判定《はんてい》の結果《けっか》：${pack.levels[placed.clamp(0, pack.levels.length - 1)].id} からがおすすめ' : 'نتیجه‌ی تعیین سطح: پیشنهاد شروع از ${pack.levels[placed.clamp(0, pack.levels.length - 1)].id}', size: 12.5, color: CN.textDim),
        ),
    ]);
  }

  void _placement(BuildContext context) {
    final ex = ExerciseBuilder(pack, seed: _seed(), maxAge: 0, mode: 'placement').placement();
    final ja = side == AppSide.ja;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PracticeScreen(
        pack: pack,
        exercises: ex,
        mode: 'placement',
        title: ja ? 'レベル判定《はんてい》' : 'آزمون تعیین سطح',
        onFinish: (c, r) {
          final lv = placementLevel(r, pack);
          CourseStore.instanceOrNull?.setPlacement(side, lv);
          final l = pack.levels[lv];
          return Padding(
            padding: const EdgeInsets.only(top: 14),
            child: GoldNote(
              text: ja
                  ? '${l.id}（${rubyBase(l.title)}）からはじめるのがおすすめです。前《まえ》のレベルも、いつでも復習《ふくしゅう》できます。'
                  : 'پیشنهاد: از ${l.id} («${l.title}») شروع کنید. درس‌های قبلی همیشه برای مرور باز هستند.',
            ),
          );
        },
      ),
    ));
  }
}

class _LevelHeader extends StatelessWidget {
  const _LevelHeader({required this.level, required this.done, required this.total});
  final CLevel level;
  final int done, total;
  @override
  Widget build(BuildContext context) => Container(
        key: Key('level-${level.id}'),
        margin: const EdgeInsets.only(top: 18),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(18), border: Border.all(color: CN.primary.withValues(alpha: 0.35))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: CN.primary, borderRadius: BorderRadius.circular(10)),
              child: Text(level.id, style: TextStyle(color: CN.onPrimary, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 10),
            Expanded(child: LText(level.title, size: 16, weight: FontWeight.w900)),
            LText(courseJa(context) ? '$done/$total' : '${faDigitsAlways(done)}/${faDigitsAlways(total)}', size: 12.5, color: CN.textDim),
          ]),
          const SizedBox(height: 6),
          LText(level.desc, size: 12.5, color: CN.textDim),
        ]),
      );
}

class _LessonTile extends StatelessWidget {
  const _LessonTile({required this.lesson, required this.score, required this.onTap});
  final CLesson lesson;
  final double? score;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final ja = courseJa(context);
    final done = score != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PressableCard(
        key: Key('lesson-${lesson.id}'),
        onTap: onTap,
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: done ? CN.success.withValues(alpha: 0.18) : CN.surfaceHigh),
            child: done ? Icon(Icons.check_rounded, color: CN.success, size: 20) : Text(ja ? '${lesson.n}' : faDigitsAlways(lesson.n), style: TextStyle(fontWeight: FontWeight.w800, color: CN.textDim)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LText(lesson.title, size: 14.5, weight: FontWeight.w800, maxLines: 2),
              LText(lesson.goal, size: 12, color: CN.textDim, maxLines: 2),
            ]),
          ),
          if (lesson.age > 0)
            Container(
              margin: const EdgeInsetsDirectional.only(start: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: lesson.age >= 18 ? CN.errorText : CN.accentText)),
              child: Text('${lesson.age}+', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: lesson.age >= 18 ? CN.errorText : CN.accentText)),
            ),
          if (lesson.isNew) FeatureNewBadge(ja: ja),
          if (done) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: LText(ja ? '${(score! * 100).round()}%' : '${faDigitsAlways((score! * 100).round())}٪', size: 12, color: CN.success)),
        ]),
      ),
    );
  }
}

class _ExamButton extends StatelessWidget {
  const _ExamButton({super.key, required this.label, required this.onTap, this.big = false});
  final String label;
  final VoidCallback onTap;
  final bool big;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: big ? 22 : 10, bottom: 4),
        child: FilledButton.tonalIcon(
          onPressed: onTap,
          icon: Icon(big ? Icons.workspace_premium_rounded : Icons.quiz_rounded),
          label: Padding(padding: EdgeInsets.symmetric(vertical: big ? 12 : 6), child: LText(label, size: big ? 15 : 13.5, weight: FontWeight.w800)),
        ),
      );
}

class _ExamVerdict extends StatelessWidget {
  const _ExamVerdict({required this.ratio, required this.finalExam, required this.side});
  final double ratio;
  final bool finalExam;
  final AppSide side;
  @override
  Widget build(BuildContext context) {
    final ja = side == AppSide.ja;
    final passed = ratio >= 0.7;
    final t = ja
        ? (passed
            ? '合格《ごうかく》ラインの70%をこえました。${finalExam ? 'コースの内容《ないよう》はよく身《み》についています。これは練習用《れんしゅうよう》のテストで、公式《こうしき》の資格《しかく》ではありません。この先《さき》は、下《した》の「もっと学《まな》ぶ」から好《す》きなコースを選《えら》べます。' : '次《つぎ》のレベルに進《すす》めます。'}'
            : 'まだ70%に届《とど》いていません。スキル分析《ぶんせき》で、どこが・なぜ弱《よわ》いかを見《み》て、そこだけ練習《れんしゅう》しましょう。')
        : (passed
            ? 'از مرز ۷۰٪ گذشتید. ${finalExam ? 'مطالب دوره را خوب یاد گرفته‌اید. این آزمون تمرینی است، نه مدرک رسمی؛ برنامه ادعای «تسلط کامل» نمی‌کند. اگر بخواهید، از «ادامه‌ی مسیر» پایین صفحه دوره‌ی تکمیلی انتخاب کنید.' : 'می‌توانید به سطح بعد بروید.'}'
            : 'هنوز به ۷۰٪ نرسیده‌اید. در «تحلیل مهارت‌ها» ببینید کجا و چرا ضعف دارید و همان را تمرین کنید.');
    return Padding(padding: const EdgeInsets.only(top: 14), child: GoldNote(text: plainRuby(t)));
  }
}

class _Extras extends StatelessWidget {
  const _Extras({required this.pack, required this.maxAge, required this.side});
  final CoursePack pack;
  final int maxAge;
  final AppSide side;
  @override
  Widget build(BuildContext context) {
    final ja = side == AppSide.ja;
    final ex = pack.extras.where((e) => (e['age'] as int? ?? 0) <= maxAge).toList();
    return Container(
      key: const Key('course-extras'),
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(14),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LText(ja ? 'もっと学《まな》ぶ（希望者《きぼうしゃ》だけ・無料《むりょう》）' : 'ادامه‌ی مسیر (اختیاری و رایگان)', size: 15.5, weight: FontWeight.w900),
        LText(ja ? 'メインコースのあと、好《す》きなコースを選《えら》んで続《つづ》けられます。' : 'بعد از دوره‌ی اصلی، هر کدام را خواستید انتخاب کنید و ادامه دهید.', size: 12.5, color: CN.textDim),
        const SizedBox(height: 6),
        for (final e in ex)
          ListTile(
            key: Key('extra-${e['id']}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.arrow_circle_right_rounded, color: CN.accent),
            title: LText(e['title'] as String, size: 14, weight: FontWeight.w800),
            subtitle: LText(e['desc'] as String, size: 12, color: CN.textDim),
            onTap: () {
              final r = e['route'] as String;
              if (r == '/translator' || r == '/dictionary') {
                context.go(r);
              } else {
                context.push(r);
              }
            },
          ),
      ]),
    );
  }
}

class _TileLink extends StatelessWidget {
  const _TileLink({super.key, required this.icon, required this.title, required this.sub, required this.onTap});
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: PressableCard(
          onTap: onTap,
          child: Row(children: [
            Icon(icon, color: CN.accent),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [LText(title, size: 14, weight: FontWeight.w800), LText(sub, size: 12, color: CN.textDim)])),
            Icon(forwardChevron, color: CN.textDim),
          ]),
        ),
      );
}

// ───────────────────────────────────────────────────────────────────── lesson

class LessonScreen extends StatefulWidget {
  const LessonScreen({super.key, required this.pack, required this.lesson, required this.side, required this.maxAge});
  final CoursePack pack;
  final CLesson lesson;
  final AppSide side;
  final int maxAge;
  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  final _sw = Stopwatch()..start();
  @override
  void dispose() {
    // after this frame: the store notifies listeners (course home), which must not rebuild while the tree is locked
    final store = CourseStore.instanceOrNull, side = widget.side, secs = _sw.elapsed.inSeconds;
    if (store != null && secs > 0) scheduleMicrotask(() => store.addTime(side, secs));
    super.dispose();
  }

  bool get ja => widget.side == AppSide.ja;

  Widget _section(String title, IconData icon, List<Widget> children, {Key? key}) => Container(
        key: key,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: CN.card(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Icon(icon, size: 18, color: CN.accent), const SizedBox(width: 6), Expanded(child: LText(title, size: 15, weight: FontWeight.w900, color: CN.accentText))]),
          const SizedBox(height: 8),
          ...children,
        ]),
      );

  Widget _word(CItem w) => Padding(
        key: Key('word-${w.id}'),
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          if (w.image != null) Padding(padding: const EdgeInsetsDirectional.only(end: 10), child: CourseImage(id: w.image!, pack: widget.pack, size: 72)),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [TText(text: w.text, latin: w.latin, size: 20), LText(w.meaning, size: 13.5, color: CN.textDim)])),
          TSpeak(w.text),
        ]),
      );

  Widget _sentence(CItem s) => widget.pack.ja
      ? LearnExample({'ja': s.text, 'fa': s.meaning, 'tok': s.tokens}, jaSize: 18)
      : FaLine(fa: s.text, latin: s.latin, ja: s.meaning);

  Widget _sens(CSens s) => Container(
        key: Key('sens-${s.id}'),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: s.slur ? CN.errorText : CN.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: TText(text: s.text, latin: s.latin, size: 20)),
            if (!s.slur) TSpeak(s.text, size: 30),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: (s.level >= 4 ? CN.error : CN.accent).withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
              child: LText(ja ? '強《つよ》さ ${s.level}/5' : 'شدت ${faDigitsAlways(s.level)}/۵', size: 11.5, weight: FontWeight.w800),
            ),
          ]),
          if (s.slur) LText(ja ? '⚠ 差別語《さべつご》：知《し》るためだけ。練習《れんしゅう》には出《で》てきません。' : '⚠ توهین قومی/تبعیض‌آمیز: فقط برای شناختن؛ در هیچ تمرینی نمی‌آید.', size: 12.5, weight: FontWeight.w800, color: CN.errorText),
          for (final (k, fa, jaL) in [
            ('tr', 'ترجمه‌ی دقیق', '正確《せいかく》な訳《やく》'),
            ('lit', 'معنی مستقیم', '文字《もじ》どおりの意味《いみ》'),
            ('imp', 'معنی ضمنی', '本当《ほんとう》の意味《いみ》'),
            ('reg', 'سطح زبان', 'ことばのレベル'),
            ('use', 'کاربرد واقعی', '実際《じっさい》の使《つか》い方《かた》'),
            ('diff', 'تفاوت با مشابه‌ها', '似《に》た言葉《ことば》とのちがい'),
            ('cult', 'نکته‌ی فرهنگی', '文化《ぶんか》のメモ'),
            ('ok', 'کِی مناسب / کِی توهین', 'いつOK／いつ失礼《しつれい》'),
          ])
            if ((s.s(k) ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: LText('${ja ? jaL : fa}: ${s.s(k)}', size: 13)),
          if (s.ex != null) Padding(padding: const EdgeInsets.only(top: 6), child: TText(text: s.ex!['t'] as String, latin: s.ex!['r'] as String?, size: 16)),
          if (s.ex != null) LText(s.ex!['m'] as String? ?? '', size: 12.5, color: CN.textDim),
          Padding(padding: const EdgeInsets.only(top: 4), child: Directionality(textDirection: TextDirection.ltr, child: Text(s.sources.join('\n'), style: TextStyle(fontSize: 10.5, color: CN.textFaint)))),
        ]),
      );

  void _practice() {
    final ex = ExerciseBuilder(widget.pack, seed: _seed(), maxAge: widget.maxAge).practice(widget.lesson);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PracticeScreen(
        pack: widget.pack,
        exercises: ex,
        mode: 'lesson',
        title: ja ? '練習《れんしゅう》' : 'تمرین',
        onFinish: (c, r) => Padding(
          padding: const EdgeInsets.only(top: 14),
          child: FilledButton(key: const Key('go-quiz'), onPressed: () => Navigator.of(c).pushReplacement(MaterialPageRoute<void>(builder: (_) => _quizScreen())), child: LText(ja ? 'まとめテストへ' : 'آزمون پایان درس', color: CN.onPrimary)),
        ),
      ),
    ));
  }

  Widget _quizScreen() {
    final ex = ExerciseBuilder(widget.pack, seed: _seed(), maxAge: widget.maxAge, mode: 'quiz').quiz(widget.lesson);
    return PracticeScreen(
      pack: widget.pack,
      exercises: ex,
      mode: 'quiz',
      title: ja ? 'まとめテスト' : 'آزمون درس',
      onFinish: (c, r) {
        final ok = r.where((x) => x.$2).length;
        final ratio = r.isEmpty ? 0.0 : ok / r.length;
        CourseStore.instanceOrNull?.addExam(widget.side, 'quiz', widget.lesson.id, ok, r.length);
        if (ratio >= 0.7) {
          CourseStore.instanceOrNull?.markLesson(widget.side, widget.lesson.id, ratio);
          unawaited(SrsStore.open().then((s) {
            for (final w in widget.lesson.words) {
              s.add(lang: widget.pack.target, front: w.text, reading: w.kana, latin: w.latin, meaning: plainRuby(w.meaning), source: 'course');
            }
          }).catchError((_) {}));
          return Padding(padding: const EdgeInsets.only(top: 14), child: GoldNote(text: plainRuby(ja ? '合格《ごうかく》！このレッスンの言葉《ことば》を復習《ふくしゅう》カードに入《い》れました。' : 'قبول! واژه‌های این درس به کارت‌های مرور فاصله‌دار اضافه شدند.')));
        }
        // weak: more practice on what went wrong, with other exercise types (not the same questions)
        final wrongItems = [for (final x in r) if (!x.$2) ?x.$1.item];
        final b = ExerciseBuilder(widget.pack, seed: _seed(), maxAge: widget.maxAge, mode: 'remedial');
        final more = <Exercise>[
          for (final it in wrongItems)
            ?b.make(it.isWord ? ExType.picture : ExType.translateFrom, widget.lesson, it: it.isWord && it.image == null ? null : it) ?? b.make(it.isWord ? ExType.match : ExType.wordOrder, widget.lesson),
          ...b.practice(widget.lesson).take(6),
        ];
        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GoldNote(text: plainRuby(ja ? 'もう少《すこ》し練習《れんしゅう》しましょう。まちがえたところを、ちがう形《かたち》の問題《もんだい》でくり返《かえ》します。' : 'کمی تمرین بیشتر لازم است. اشتباه‌ها را با نوع دیگری از سؤال دوباره تمرین می‌کنیم.')),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('more-practice'),
              onPressed: () => Navigator.of(c).pushReplacement(MaterialPageRoute<void>(builder: (_) => PracticeScreen(pack: widget.pack, exercises: more, mode: 'remedial', title: ja ? 'もう一度《いちど》' : 'تمرین بیشتر'))),
              child: LText(ja ? '弱《よわ》いところを練習《れんしゅう》' : 'تمرین نقاط ضعف', color: CN.onPrimary),
            ),
          ]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    final link = l.link;
    return coursePage(
      context,
      title: l.title,
      actions: const [SlowToggle(), SizedBox(width: 8)],
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        LText(l.goal, size: 14, weight: FontWeight.w700, color: CN.textDim),
        const SizedBox(height: 10),
        _section(ja ? '説明《せつめい》' : 'توضیح', Icons.lightbulb_rounded, [for (final x in l.explain) Padding(padding: const EdgeInsets.only(bottom: 6), child: LText(x, size: 14))], key: const Key('lesson-explain')),
        _section(ja ? '新《あたら》しい言葉《ことば》' : 'واژه‌های تازه', Icons.translate_rounded, [for (final w in l.words) _word(w), const SynthNote()], key: const Key('lesson-words')),
        _section(ja ? '例文《れいぶん》' : 'مثال‌ها', Icons.format_quote_rounded, [for (final s in l.sentences) _sentence(s)]),
        _section(ja ? '文法《ぶんぽう》' : 'دستور زبان', Icons.account_tree_rounded, [
          for (final g in l.grammar) ...[LText(g['title'] as String, size: 14.5, weight: FontWeight.w800), Padding(padding: const EdgeInsets.only(bottom: 8, top: 2), child: LText(g['text'] as String, size: 13.5))],
        ]),
        if (l.dialogue.isNotEmpty)
          _section(ja ? '会話《かいわ》' : 'گفت‌وگو', Icons.forum_rounded, [
            for (final d in l.dialogue)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(width: 30, alignment: Alignment.center, child: LText(d['who'] as String, size: 12, weight: FontWeight.w900, color: CN.accentText)),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [TText(text: d['t'] as String, latin: d['r'] as String?, size: 17), LText(d['m'] as String? ?? '', size: 12.5, color: CN.textDim)])),
                  TSpeak(d['t'] as String, size: 30),
                ]),
              ),
          ]),
        if (l.sens.isNotEmpty) _section(ja ? '本当《ほんとう》の意味《いみ》と強《つよ》さ' : 'معنی واقعی و شدت', Icons.report_rounded, [for (final s in l.sens) _sens(s)]),
        if (link != null)
          OutlinedButton.icon(
            onPressed: () {
              final r = link['route'] as String;
              r.startsWith('/academy') ? context.go(r) : context.push(r);
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: LText('${ja ? 'もっと：' : 'بیشتر: '}${link['label']}', size: 13),
          ),
        const SizedBox(height: 8),
        AskAiButton(item: AssistantContext(kind: 'other', title: rubyBase(l.title), text: '${plainRuby(l.goal)}\n${l.grammar.map((g) => plainRuby('${g['title']}: ${g['text']}')).join('\n')}')),
        const SizedBox(height: 90),
      ]),
      bottom: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: FilledButton.icon(key: const Key('start-practice'), onPressed: _practice, icon: const Icon(Icons.fitness_center_rounded), label: LText(ja ? '練習《れんしゅう》をはじめる' : 'شروع تمرین', color: CN.onPrimary, weight: FontWeight.w800)),
        ),
      ),
    );
  }
}

// ───────────────────────────────────────────────────────────────────── analysis

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  CourseStore? _s;
  int _due = 0, _cards = 0;
  @override
  void initState() {
    super.initState();
    CourseStore.open().then((s) {
      if (!mounted) return;
      setState(() => _s = s);
      s.addListener(_ch);
    }, onError: (_) {});
    SrsStore.open().then((s) {
      if (mounted) {
        setState(() {
          _due = s.dueCount(lang: widget.pack.target);
          _cards = s.all(lang: widget.pack.target).length;
        });
      }
    }, onError: (_) {});
  }

  void _ch() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _s?.removeListener(_ch);
    super.dispose();
  }

  bool get ja => widget.side == AppSide.ja;

  String _skillName(Skill k) => switch (k) {
        Skill.listening => ja ? '聞《き》く' : 'شنیدن',
        Skill.speaking => ja ? '話《はな》す' : 'گفتن',
        Skill.reading => ja ? '読《よ》む' : 'خواندن',
        Skill.writing => ja ? '書《か》く・文《ぶん》を作《つく》る' : 'نوشتن و جمله‌سازی',
        Skill.grammar => ja ? '文法《ぶんぽう》' : 'دستور زبان',
        Skill.vocab => ja ? '言葉《ことば》' : 'واژگان',
      };

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final title = ja ? 'わたしのスキル分析《ぶんせき》' : 'تحلیل مهارت‌های من';
    if (s == null) return coursePage(context, title: title, body: const Center(child: CNLoader(size: 22)));
    final log = s.attempts(widget.side);
    final d = diagnose(log, pack: widget.pack);
    final done = s.lessonsDone(widget.side);
    final lessons = widget.pack.lessonsFor(widget.maxAge);
    final level = lessons.where((l) => done.containsKey(l.id)).lastOrNull?.level ?? widget.pack.levels.first;
    final grammarLearned = [for (final l in lessons) if (done.containsKey(l.id)) ...l.grammar].length;
    final mins = (s.totalSeconds(widget.side) / 60).round();
    final exams = s.exams(widget.side);
    String n(Object v) => ja ? '$v' : faDigitsAlways(v);
    final summary = StringBuffer();
    for (final f in d.findings.take(4)) {
      summary.writeln('- ${plainRuby(causeTitle(f.cause, ja: ja))}: ${plainRuby(whyText(f, ja: ja, patternTitle: f.pattern == null ? null : rubyBase(widget.pack.lesson(f.pattern!)?.title ?? '')))}');
    }
    return coursePage(
      context,
      title: title,
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: CN.card(glow: CN.primary),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LText(ja ? 'いまのレベル：${level.id}（${rubyBase(level.title)}）' : 'سطح فعلی: ${level.id} («${level.title}»)', size: 15, weight: FontWeight.w900),
            const SizedBox(height: 6),
            LText(ja ? 'レッスン ${done.length}/${lessons.length}・覚《おぼ》えた言葉《ことば》 ${d.mastered.length}・復習《ふくしゅう》カード $_cards・学《まな》んだ文法《ぶんぽう》 $grammarLearned・学習時間《がくしゅうじかん》 $mins分《ふん》'
                : '${n(done.length)} از ${n(lessons.length)} درس · ${n(d.mastered.length)} مورد تثبیت‌شده · ${n(_cards)} کارت مرور · ${n(grammarLearned)} نکته‌ی دستوری · ${n(mins)} دقیقه مطالعه', size: 13, color: CN.textDim),
            const SizedBox(height: 4),
            LText(ja ? '※レベルは目安《めやす》です。「完全《かんぜん》にできる」とは判定《はんてい》しません。' : '※ سطح تقریبی است؛ برنامه «تسلط کامل» را تأیید نمی‌کند.', size: 11.5, color: CN.textFaint),
          ]),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LText(ja ? 'スキル' : 'مهارت‌ها', size: 15, weight: FontWeight.w900),
            for (final k in Skill.values)
              SkillBar(key: Key('skill-${k.name}'), label: _skillName(k), value: d.skills[k]!.ratio, sub: d.skills[k]!.total == 0 ? (ja ? 'まだデータなし' : 'هنوز داده‌ای نیست') : '${n(d.skills[k]!.right)}/${n(d.skills[k]!.total)}'),
            if (d.strong.isNotEmpty) LText('${ja ? '得意《とくい》：' : 'قوی: '}${d.strong.map(_skillName).join(ja ? '、' : '، ')}', size: 13, color: CN.success),
            if (d.weak.isNotEmpty) LText('${ja ? '苦手《にがて》：' : 'ضعیف: '}${d.weak.map(_skillName).join(ja ? '、' : '، ')}', size: 13, color: CN.errorText),
          ]),
        ),
        const SizedBox(height: 12),
        LText(ja ? 'なぜまちがえるのか' : 'چرا اشتباه می‌کنید', size: 16, weight: FontWeight.w900),
        const SizedBox(height: 6),
        if (d.findings.isEmpty)
          LText(ja ? 'まだ問題《もんだい》は見《み》つかっていません。練習《れんしゅう》を続《つづ》けると、ここに理由《りゆう》が表示《ひょうじ》されます。' : 'هنوز مشکلی پیدا نشده. با ادامه‌ی تمرین، دلیل ضعف‌ها اینجا نشان داده می‌شود.', size: 13, color: CN.textDim),
        for (final f in d.findings) _FindingCard(finding: f, pack: widget.pack, side: widget.side, maxAge: widget.maxAge, status: s.remedial(widget.side, f.key)),
        if (d.improved.isNotEmpty) ...[
          const SizedBox(height: 10),
          LText(ja ? '最近《さいきん》よくなったところ' : 'به‌تازگی بهتر شده', size: 15, weight: FontWeight.w900, color: CN.success),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final id in d.improved.take(12))
              if (widget.pack.item(id) != null) Chip(label: TText(text: widget.pack.item(id)!.text, size: 14, showLatin: false)),
          ]),
        ],
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LText(ja ? '復習《ふくしゅう》のおすすめ' : 'پیشنهاد مرور', size: 15, weight: FontWeight.w900),
            LText(ja ? 'いま復習《ふくしゅう》するカード：$_due枚《まい》' : 'کارت‌های آماده‌ی مرور: ${n(_due)}', size: 13, color: CN.textDim),
            const SizedBox(height: 6),
            OutlinedButton(onPressed: () => context.push('/study/review'), child: LText(ja ? '復習《ふくしゅう》する' : 'مرور کن')),
          ]),
        ),
        if (exams.isNotEmpty) ...[
          const SizedBox(height: 12),
          LText(ja ? 'テストの結果《けっか》' : 'نتیجه‌ی آزمون‌ها', size: 15, weight: FontWeight.w900),
          for (final e in exams.take(10))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: LText('${_examName(e.kind)} ${e.ref == 'all' ? '' : e.ref}', size: 13.5),
              trailing: Text(ja ? '${e.score}/${e.total}' : '${faDigitsAlways(e.score)}/${faDigitsAlways(e.total)}', style: TextStyle(fontWeight: FontWeight.w800, color: e.ratio >= 0.7 ? CN.success : CN.accentText)),
            ),
        ],
        const SizedBox(height: 12),
        // AI explains in other words (only on request; the diagnosis itself is the rules above, offline too)
        LText(ja ? 'AIに、別《べつ》の言葉《ことば》で説明《せつめい》してもらうこともできます（オンラインのとき）。' : 'می‌توانید از هوش مصنوعی بخواهید همین را با زبان دیگری توضیح دهد (فقط آنلاین).', size: 12.5, color: CN.textDim),
        const SizedBox(height: 4),
        AskAiButton(item: AssistantContext(kind: 'other', title: plainRuby(title), text: summary.isEmpty ? plainRuby(ja ? 'まだ問題《もんだい》は見《み》つかっていません。次《つぎ》に何《なに》を練習《れんしゅう》すればいい？' : 'هنوز ضعفی پیدا نشده. بعدش چه تمرین کنم؟') : summary.toString())),
        const SizedBox(height: 60),
      ]),
    );
  }

  String _examName(String k) => switch (k) {
        'quiz' => ja ? 'レッスンテスト' : 'آزمون درس',
        'level' => ja ? 'まとめテスト' : 'آزمون سطح',
        'final' => ja ? '総合《そうごう》テスト' : 'آزمون جامع',
        _ => k,
      };
}

class _FindingCard extends StatelessWidget {
  const _FindingCard({required this.finding, required this.pack, required this.side, required this.maxAge, required this.status});
  final Finding finding;
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  final ({int stage, String status})? status;
  @override
  Widget build(BuildContext context) {
    final ja = side == AppSide.ja;
    final pt = finding.pattern == null ? null : pack.lesson(finding.pattern!)?.title;
    final mastered = status?.status == 'mastered';
    return Container(
      key: Key('finding-${finding.cause.name}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: CN.card(radius: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(mastered ? Icons.verified_rounded : Icons.troubleshoot_rounded, color: mastered ? CN.success : CN.accent, size: 20),
          const SizedBox(width: 6),
          Expanded(child: LText(causeTitle(finding.cause, ja: ja), size: 14.5, weight: FontWeight.w900)),
          if (mastered) LText(ja ? '定着《ていちゃく》' : 'تسلط کافی', size: 12, color: CN.success, weight: FontWeight.w800),
        ]),
        const SizedBox(height: 4),
        LText(whyText(finding, ja: ja, patternTitle: pt == null ? null : (ja ? pt : rubyBase(pt))), size: 13),
        if (finding.targets.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final id in finding.targets.take(8))
                if (pack.item(id) != null) Chip(visualDensity: VisualDensity.compact, label: TText(text: pack.item(id)!.text, size: 13, showLatin: false)),
            ]),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: Key('fix-${finding.cause.name}'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RemedialScreen(pack: pack, side: side, finding: finding, maxAge: maxAge))),
          icon: const Icon(Icons.healing_rounded),
          label: LText(ja ? 'この問題《もんだい》をなおす' : 'رفع این مشکل', color: CN.onPrimary, weight: FontWeight.w800),
        ),
      ]),
    );
  }
}

// ───────────────────────────────────────────────────────────────────── remedial

class RemedialScreen extends StatefulWidget {
  const RemedialScreen({super.key, required this.pack, required this.side, required this.finding, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final Finding finding;
  final int maxAge;
  @override
  State<RemedialScreen> createState() => _RemedialScreenState();
}

class _RemedialScreenState extends State<RemedialScreen> {
  late int _stage = CourseStore.instanceOrNull?.remedial(widget.side, widget.finding.key)?.stage ?? 0;
  late RemedialPlan _plan = _build();
  bool get ja => widget.side == AppSide.ja;

  RemedialPlan _build() => buildRemedial(widget.finding, widget.pack, stage: _stage, maxAge: widget.maxAge, seed: _seed());

  void _retest(BuildContext c) {
    Navigator.of(c).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => PracticeScreen(
        pack: widget.pack,
        exercises: _plan.retest,
        mode: 'retest',
        title: ja ? 'たしかめテスト' : 'آزمون کوتاه',
        onFinish: (c2, r) {
          final ok = r.where((x) => x.$2).length;
          final pass = r.isNotEmpty && ok / r.length >= remedialPass;
          CourseStore.instanceOrNull?.setRemedial(widget.side, widget.finding.key, pass ? _stage : _stage + 1, pass ? 'mastered' : 'open');
          if (mounted) {
            setState(() {
              if (!pass) _stage++;
              _plan = _build();
            });
          }
          return Padding(
            padding: const EdgeInsets.only(top: 14),
            child: GoldNote(
              text: plainRuby(pass
                  ? (ja ? '合格《ごうかく》！このポイントは「定着《ていちゃく》」になりました。これからも、ときどき自然《しぜん》に復習《ふくしゅう》に出《で》てきます。' : 'قبول! این مورد به «تسلط کافی» رسید. در درس‌های بعد هم گاهی به طور طبیعی مرور می‌شود.')
                  : (ja ? 'まだ少《すこ》しむずかしいようです。次《つぎ》は説明《せつめい》のしかたと問題《もんだい》の形《かたち》を変《か》えてやってみましょう（同《おな》じ問題《もんだい》はくり返《かえ》しません）。' : 'هنوز کمی سخت است. دفعه‌ی بعد روش توضیح و نوع تمرین را عوض می‌کنیم (همان سؤال‌ها تکرار نمی‌شوند).')),
            ),
          );
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.finding;
    final p = _plan;
    final pt = f.pattern == null ? null : widget.pack.lesson(f.pattern!)?.title;
    return coursePage(
      context,
      title: ja ? 'わたし専用《せんよう》のミニレッスン' : 'درس کوتاه اختصاصی',
      actions: const [SlowToggle(), SizedBox(width: 8)],
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        LText(causeTitle(f.cause, ja: ja), size: 18, weight: FontWeight.w900),
        const SizedBox(height: 6),
        LText(whyText(f, ja: ja, patternTitle: pt == null ? null : (ja ? pt : rubyBase(pt))), size: 14),
        const SizedBox(height: 8),
        GoldNote(icon: Icons.school_rounded, text: plainRuby(stageStyle(_stage, ja: ja))),
        const SizedBox(height: 10),
        for (final l in p.lessons) ...[
          if (_stage % remedialStages != 1)
            for (final g in l.grammar) Padding(padding: const EdgeInsets.only(bottom: 6), child: LText('${g['title']}：${g['text']}', size: 13.5)),
          if (_stage % remedialStages == 1)
            for (final e in l.errors)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: CN.card(radius: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [Icon(Icons.close_rounded, color: CN.errorText, size: 18), Expanded(child: TText(text: (e['wrong'] as Map)['t'] as String, size: 16, showLatin: false))]),
                  Row(children: [Icon(Icons.check_rounded, color: CN.success, size: 18), Expanded(child: TText(text: (e['right'] as Map)['t'] as String, latin: (e['right'] as Map)['r'] as String?, size: 16))]),
                  LText(e['why'] as String? ?? '', size: 12.5, color: CN.textDim),
                ]),
              ),
          for (final s in l.sentences.take(2))
            Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [TText(text: s.text, latin: s.latin, size: 17), LText(s.meaning, size: 12.5, color: CN.textDim)])), TSpeak(s.text, size: 30)])),
        ],
        const SizedBox(height: 8),
        AskAiButton(item: AssistantContext(kind: 'other', title: plainRuby(causeTitle(f.cause, ja: ja)), text: plainRuby(whyText(f, ja: ja, patternTitle: pt == null ? null : rubyBase(pt))))),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('remedial-start'),
          onPressed: p.practice.isEmpty
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => PracticeScreen(
                      pack: widget.pack,
                      exercises: p.practice,
                      mode: 'remedial',
                      title: ja ? '練習《れんしゅう》（やさしい→むずかしい）' : 'تمرین (آسان به سخت)',
                      onFinish: (c, r) => Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: FilledButton(key: const Key('remedial-retest'), onPressed: () => _retest(c), child: LText(ja ? 'たしかめテストへ（新《あたら》しい問題《もんだい》）' : 'آزمون کوتاه (سؤال‌های تازه)', color: CN.onPrimary)),
                      ),
                    ),
                  )),
          icon: const Icon(Icons.fitness_center_rounded),
          label: LText(ja ? '練習《れんしゅう》をはじめる' : 'شروع تمرین', color: CN.onPrimary, weight: FontWeight.w800),
        ),
        const SizedBox(height: 60),
      ]),
    );
  }
}

// ───────────────────────────────────────────────────────────────────── dialects

class DialectScreen extends StatelessWidget {
  const DialectScreen({super.key, required this.pack});
  final CoursePack pack;
  @override
  Widget build(BuildContext context) {
    final ja = courseJa(context);
    final ds = pack.dialects;
    return coursePage(
      context,
      title: ja ? '方言《ほうげん》とほかの言葉《ことば》' : 'لهجه‌ها',
      body: ListView.builder(
        padding: cnPagePadding(context, top: 12),
        itemCount: ds.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: WarnNote(
                icon: Icons.volume_off_rounded,
                text: plainRuby(ja
                    ? '合成音声《ごうせいおんせい》は方言《ほうげん》のなまりを再現《さいげん》できません。音声《おんせい》は標準語《ひょうじゅんご》の文《ぶん》だけで、方言《ほうげん》は文字《もじ》で読《よ》んでください。例《れい》はすべて出典《しゅってん》に書《か》かれているものだけです。'
                    : 'صدای ساخته‌شده نمی‌تواند لهجه را درست بازسازی کند؛ صدای خوانده‌شده تقریبی و با تلفظ معیار است. همه‌ی نمونه‌ها فقط از منبع‌های ثبت‌شده آمده‌اند.'),
              ),
            );
          }
          final d = ds[i - 1];
          final items = (d['items'] as List).cast<Map>();
          return Container(
            key: Key('dialect-${d['id']}'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: CN.card(),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: LText(d['title'] as String, size: 16, weight: FontWeight.w900)),
                if (d['kind'] == 'language') TagChip(plainRuby(ja ? '別《べつ》の言語《げんご》' : 'زبان جدا')),
              ]),
              LText(d['where'] as String, size: 12.5, color: CN.textDim),
              const SizedBox(height: 6),
              LText(d['about'] as String, size: 13.5),
              for (final s in (d['sounds'] as List? ?? const [])) LText('・$s', size: 12.5, color: CN.textDim),
              if ((d['polite'] as String? ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: LText(d['polite'] as String, size: 12.5, color: CN.textDim)),
              for (final it in items)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.line)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: TText(text: (it['std'] as Map)['t'] as String, latin: (it['std'] as Map)['r'] as String?, size: 15)),
                      TSpeak((it['std'] as Map)['t'] as String, size: 28),
                    ]),
                    Row(children: [Icon(Icons.arrow_downward_rounded, size: 16, color: CN.accent), const SizedBox(width: 4), Expanded(child: TText(text: (it['dia'] as Map)['t'] as String, latin: (it['dia'] as Map)['r'] as String?, size: 18))]),
                    LText(it['m'] as String, size: 13),
                    if ((it['note'] as String? ?? '').isNotEmpty) LText(it['note'] as String, size: 12, color: CN.textDim),
                  ]),
                ),
              if (items.isEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: LText(ja ? '（例《れい》はまだありません）' : '(هنوز نمونه‌ای نیست)', size: 12, color: CN.textFaint)),
              Padding(padding: const EdgeInsets.only(top: 6), child: Directionality(textDirection: TextDirection.ltr, child: Text((d['sources'] as List).join('\n'), style: TextStyle(fontSize: 10.5, color: CN.textFaint)))),
            ]),
          );
        },
      ),
    );
  }
}

// ───────────────────────────────────────────────────────────────────── my lessons (from the translator)

/// Splits a Japanese sentence into practice pieces without a dictionary: after particles and punctuation. Only for
/// the learner's own sentences (pack sentences use their verified tokens).
List<String> roughJaChunks(String s) {
  final out = <String>[];
  final b = StringBuffer();
  final chars = s.runes.map(String.fromCharCode).toList();
  for (var i = 0; i < chars.length; i++) {
    b.write(chars[i]);
    final c = chars[i];
    final nextKanji = i + 1 < chars.length && RegExp(r'[\u3400-\u9fff\u30a0-\u30ff]').hasMatch(chars[i + 1]);
    if ('。、！？'.contains(c) || ('はがをにでともへ'.contains(c) && nextKanji)) {
      out.add(b.toString());
      b.clear();
    }
  }
  if (b.isNotEmpty) out.add(b.toString());
  return out.where((x) => x.trim().isNotEmpty).toList();
}

class MyLessonsScreen extends StatefulWidget {
  const MyLessonsScreen({super.key, required this.pack, required this.side});
  final CoursePack pack;
  final AppSide side;
  @override
  State<MyLessonsScreen> createState() => _MyLessonsScreenState();
}

class _MyLessonsScreenState extends State<MyLessonsScreen> {
  CourseStore? _s;
  @override
  void initState() {
    super.initState();
    CourseStore.open().then((s) {
      if (mounted) setState(() => _s = s);
    }, onError: (_) {});
  }

  bool get ja => widget.side == AppSide.ja;

  CoursePack _lessonPack(List<({int id, String src, String translation})> rows) {
    final sentences = [
      for (final r in rows)
        {'id': 'my.${r.id}', 't': r.src, 'k': null, 'r': '', 'm': r.translation, 'tok': widget.pack.ja ? roughJaChunks(r.src) : r.src.split(RegExp(r'\s+'))},
    ];
    return CoursePack({
      'target': widget.pack.target,
      'levels': [
        {
          'id': 'my',
          'title': '',
          'chapters': [
            {
              'id': 'my',
              'title': '',
              'units': [
                {
                  'id': 'my',
                  'title': '',
                  'lessons': [
                    {'id': 'my', 'title': ja ? 'わたしのレッスン' : 'درس‌های من', 'age': 0, 'x': <String>[], 'w': <Map>[], 's': sentences, 'g': <Map>[], 'err': <Map>[], 'd': <Map>[], 'sens': <Map>[]},
                  ],
                },
              ],
            },
          ],
        },
      ],
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final rows = s?.myLessons(widget.side) ?? const [];
    return coursePage(
      context,
      title: ja ? 'わたしのレッスン' : 'درس‌های من',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        LText(
          ja ? '翻訳《ほんやく》画面《がめん》の「レッスンにする」で、文《ぶん》・歌詞《かし》・字幕《じまく》をここに追加《ついか》できます。自分《じぶん》の文《ぶん》なので、読《よ》み方《かた》の確認《かくにん》はしていません。' : 'با دکمه‌ی «به درس تبدیل کن» در مترجم، هر جمله، ترانه یا زیرنویس را اینجا اضافه کنید. چون متن خودتان است، خوانش‌ها بررسی دستی نشده‌اند.',
          size: 13,
          color: CN.textDim,
        ),
        const SizedBox(height: 10),
        if (rows.isEmpty) EmptyState(icon: Icons.bookmark_add_outlined, title: plainRuby(ja ? 'まだありません' : 'هنوز چیزی اضافه نشده')),
        for (final r in rows)
          Card(
            child: ListTile(
              title: TText(text: r.src, size: 16, showLatin: false),
              subtitle: LText(r.translation, size: 12.5, color: CN.textDim, maxLines: 2),
              trailing: IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: () => s?.removeMyLesson(r.id)),
            ),
          ),
        if (rows.isNotEmpty)
          FilledButton.icon(
            key: const Key('my-practice'),
            onPressed: () {
              final p = _lessonPack(rows);
              final l = p.lessons.first;
              final b = ExerciseBuilder(p, seed: _seed(), maxAge: 0, mode: 'review');
              final ex = <Exercise>[
                for (final it in l.sentences) ...[?b.make(ExType.listenMeaning, l, it: it), ?b.make(ExType.wordOrder, l, it: it), if (rows.length > 1) ?b.make(ExType.translateTo, l, it: it)],
              ];
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PracticeScreen(pack: p, exercises: ex, mode: 'review', title: ja ? 'わたしのレッスン' : 'درس‌های من')));
            },
            icon: const Icon(Icons.fitness_center_rounded),
            label: LText(ja ? '練習《れんしゅう》する' : 'تمرین کن', color: CN.onPrimary),
          ),
      ]),
    );
  }
}

/// «به درس تبدیل کن» / 「レッスンにする」 under a translation: saves the sentence pair as the user's own lesson (in
/// the target language of this side's course) and adds it to the spaced-repetition cards.
class CourseFromTranslation extends StatelessWidget {
  const CourseFromTranslation({super.key, required this.japanese, required this.persian});
  final String japanese, persian;
  @override
  Widget build(BuildContext context) {
    final side = AppSide.of(context);
    final ja = side == AppSide.ja;
    if (japanese.trim().isEmpty || persian.trim().isEmpty || japanese.length > 400) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: const Key('to-course'),
        icon: const Icon(Icons.bookmark_add_rounded, size: 18),
        label: ja ? RubyLabel('レッスンにする', style: TextStyle(color: CN.accentText, fontWeight: FontWeight.w700)) : Text('به درس تبدیل کن', style: TextStyle(color: CN.accentText, fontWeight: FontWeight.w700)),
        onPressed: () async {
          final src = ja ? persian : japanese, tr0 = ja ? japanese : persian;
          try {
            (await CourseStore.open()).addMyLesson(side, src, tr0);
            (await SrsStore.open()).add(lang: ja ? 'fa' : 'ja', front: src, meaning: tr0, source: 'course-mine');
          } catch (_) {}
          if (context.mounted) {
            showCnSnack(context, ja ? '「わたしのレッスン」に追加しました' : 'به «درس‌های من» اضافه شد', icon: Icons.bookmark_added_rounded, color: CN.primary);
          }
        },
      ),
    );
  }
}

/// The big card in the middle of Home (and at the top of the Academy) that opens the side's course.
class CourseHeroCard extends StatelessWidget {
  const CourseHeroCard({super.key});
  @override
  Widget build(BuildContext context) {
    final ja = AppSide.of(context) == AppSide.ja;
    return PressableCard(
      key: const Key('course-hero'),
      border: CN.primary.withValues(alpha: 0.55),
      glow: CN.primary,
      onTap: () => context.go('/course'),
      child: Row(children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16)),
          child: Icon(Icons.school_rounded, color: CN.primaryText, size: 30),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                child: ja
                    ? RubyLabel('ゼロから学《まな》ぶペルシア語《ご》', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: CN.text))
                    : Text('آموزش صفر تا صد ژاپنی', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: CN.text)),
              ),
              FeatureNewBadge(ja: ja),
            ]),
            const SizedBox(height: 2),
            ja
                ? RubyLabel('文字《もじ》・音《おと》から上級《じょうきゅう》まで。練習《れんしゅう》・テスト・弱点《じゃくてん》の分析《ぶんせき》つき', style: TextStyle(fontSize: 12.5, color: CN.textDim))
                : Text('از حروف و صدا تا پیشرفته؛ با تمرین، آزمون و تحلیل نقاط ضعف', style: TextStyle(fontSize: 12.5, color: CN.textDim)),
          ]),
        ),
        Icon(forwardChevron, color: CN.primaryText),
      ]),
    );
  }
}

/// Settings: the course's age group for the current side (changeable any time; stored on this device only).
class CourseAgeTile extends StatefulWidget {
  const CourseAgeTile({super.key});
  @override
  State<CourseAgeTile> createState() => _CourseAgeTileState();
}

class _CourseAgeTileState extends State<CourseAgeTile> {
  @override
  void initState() {
    super.initState();
    CourseAge.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final side = AppSide.of(context);
    final ja = side == AppSide.ja;
    final g = CourseAge.of(side);
    return ListTile(
      key: const Key('settings-course-age'),
      leading: const Icon(Icons.person_outline_rounded),
      title: ja ? const RubyLabel('年齢《ねんれい》グループ') : const Text('گروه سنی'),
      subtitle: RubyLabel(g == null ? (ja ? 'まだ選《えら》んでいません' : 'هنوز انتخاب نشده') : g.label(side)),
      onTap: () async {
        final v = await showAgeGate(context, side);
        if (v != null) await CourseAge.set(side, v);
        if (mounted) setState(() {});
      },
    );
  }
}
