// The Academy's part of the course home (both sides, each in its own language):
//   AcademyTodayCard  — today's goal (5 / 10 / 15 / 30 minutes or your own), this week vs your own last week, the daily
//                       quest, the smart review and the error notebook. No streak to lose, no blame for days away.
//   AcademyToolsCard  — games, skills (12 weakness dimensions), notebook, review, the list of exercise types.
//   HabitsScreen, SmartReviewScreen, SkillsScreen + the dimension mini-course.
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/mode/app_side.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../course_exercises.dart';
import '../course_model.dart';
import '../course_practice.dart';
import '../course_screens.dart' show AnalysisScreen;
import '../course_store.dart';
import '../course_widgets.dart';
import 'academy_rules.dart';
import 'academy_store.dart';
import 'error_notebook.dart';
import 'games.dart';
import 'games_logic.dart' show learnedLessons;
import 'idioms.dart';

int _seed() => DateTime.now().microsecondsSinceEpoch & 0x7fffffff;
String _n(int v, bool fa) => fa ? faDigitsAlways(v) : '$v';

void _push(BuildContext c, Widget w) => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => w));

class AcademyTodayCard extends StatelessWidget {
  const AcademyTodayCard({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  Widget build(BuildContext context) {
    final fa = side == AppSide.fa;
    final cs = CourseStore.instanceOrNull;
    final st = AcademyStore.instanceOrNull;
    final now = DateTime.now();
    final goal = AcademyPrefs.goal(side);
    final mins = ((cs?.secondsOn(side, now) ?? 0) / 60).floor();
    final (tf, tt, lf, lt) = weekWindows(now);
    final xpThis = st?.xpBetween(side, tf, tt) ?? 0;
    final xpLast = st?.xpBetween(side, lf, lt) ?? 0;
    final quest = st?.questDoneToday(side) ?? false;
    final due = (st?.dueTest(side).length ?? 0) + (st?.dueUse(side).length ?? 0);
    final mistakes = st?.openMistakes(side) ?? 0;
    final ratio = goal == 0 ? 0.0 : min(1.0, mins / goal);
    Widget btn(Key k, IconData ic, String label, String sub, VoidCallback onTap, {bool done = false}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Material(
              color: CN.surfaceHigh.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: k,
                borderRadius: BorderRadius.circular(14),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                  child: Column(children: [
                    Icon(done ? Icons.check_circle_rounded : ic, color: done ? CN.success : CN.accent),
                    const SizedBox(height: 4),
                    LText(label, size: 12, weight: FontWeight.w800, align: TextAlign.center, maxLines: 2),
                    LText(sub, size: 11, color: CN.textDim, align: TextAlign.center, maxLines: 1),
                  ]),
                ),
              ),
            ),
          ),
        );
    return Container(
      key: const Key('academy-today'),
      padding: const EdgeInsets.all(14),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          key: const Key('open-habits'),
          onTap: () => _push(context, HabitsScreen(side: side)),
          child: Row(children: [
            SizedBox(
              width: 46,
              height: 46,
              child: Stack(alignment: Alignment.center, children: [
                CircularProgressIndicator(value: ratio, strokeWidth: 5, color: CN.primary, backgroundColor: CN.line),
                Text(_n(mins, fa), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: CN.text)),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                LText(fa ? 'امروز: ${_n(mins, fa)} از ${_n(goal, fa)} دقیقه' : '今日《きょう》：$mins / $goal 分《ふん》', size: 14, weight: FontWeight.w900),
                LText(
                  fa ? 'امتیاز این هفته ${_n(xpThis, fa)} · هفته‌ی قبلِ خودت ${_n(xpLast, fa)}' : '今週《こんしゅう》 $xpThis ポイント・先週《せんしゅう》の自分《じぶん》 $xpLast',
                  size: 12,
                  color: CN.textDim,
                ),
              ]),
            ),
            Icon(forwardChevron, color: CN.textDim),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          btn(const Key('today-quest'), Icons.wb_sunny_rounded, fa ? 'مأموریت ۵ دقیقه‌ای' : '5分《ふん》ミッション', quest ? (fa ? 'انجام شد' : 'できた') : (fa ? 'امروز' : '今日《きょう》'),
              () => _push(context, DailyQuestScreen(pack: pack, side: side, maxAge: maxAge)), done: quest),
          btn(const Key('today-review'), Icons.replay_rounded, fa ? 'مرور هوشمند' : 'スマート復習《ふくしゅう》', fa ? '${_n(due, fa)} مورد' : '$dueこ', () => _push(context, SmartReviewScreen(pack: pack, side: side, maxAge: maxAge))),
          btn(const Key('today-notebook'), Icons.menu_book_rounded, fa ? 'دفترچه‌ی اشتباه‌ها' : 'まちがいノート', fa ? '${_n(mistakes, fa)} باز' : '$mistakesこ', () => _push(context, ErrorNotebookScreen(pack: pack, side: side, maxAge: maxAge))),
        ]),
      ]),
    );
  }
}

class AcademyToolsCard extends StatelessWidget {
  const AcademyToolsCard({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  Widget build(BuildContext context) {
    final fa = side == AppSide.fa;
    final tiles = <(String, IconData, String, Widget Function())>[
      ('escape', Icons.meeting_room_rounded, fa ? 'اتاق فرار زبان' : '脱出《だっしゅつ》ゲーム', () => EscapeRoomScreen(pack: pack, side: side, maxAge: maxAge)),
      ('detective', Icons.search_rounded, fa ? 'کارآگاه گرامر' : '文法《ぶんぽう》たんてい', () => DetectiveScreen(pack: pack, side: side, maxAge: maxAge)),
      ('memory', Icons.grid_view_rounded, fa ? 'نبرد حافظه' : '記憶《きおく》バトル', () => MemoryBattleScreen(pack: pack, side: side, maxAge: maxAge)),
      ('story', Icons.alt_route_rounded, fa ? 'داستان شاخه‌دار' : '分《わ》かれ道《みち》ストーリー', () => StoryScreen(side: side, maxAge: maxAge)),
      ('teach', Icons.school_rounded, fa ? 'به هوش مصنوعی یاد بده' : 'AIに教《おし》える', () => TeachAiScreen(pack: pack, side: side, maxAge: maxAge)),
      ('skills', Icons.radar_rounded, fa ? '۱۲ مهارت من' : '12のスキル', () => SkillsScreen(pack: pack, side: side, maxAge: maxAge)),
      ('types', Icons.view_list_rounded, fa ? 'انواع تمرین' : '練習《れんしゅう》の種類《しゅるい》', () => ExerciseTypesScreen(side: side)),
    ];
    return Container(
      key: const Key('academy-tools'),
      padding: const EdgeInsets.all(12),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.sports_esports_rounded, color: CN.accent, size: 20),
          const SizedBox(width: 6),
          Expanded(child: LText(fa ? 'بازی و تمرین' : 'ゲームと練習《れんしゅう》', size: 14, weight: FontWeight.w900)),
          FeatureNewBadge(ja: !fa),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (id, ic, label, page) in tiles)
            ActionChip(
              key: Key('tool-$id'),
              avatar: Icon(ic, size: 18, color: CN.accent),
              label: LText(label, size: 12.5, weight: FontWeight.w700),
              onPressed: () => _push(context, page()),
            ),
        ]),
      ]),
    );
  }
}

// ───────────────────────────────────────────────────────────── habits

class HabitsScreen extends StatefulWidget {
  const HabitsScreen({super.key, required this.side});
  final AppSide side;
  @override
  State<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends State<HabitsScreen> {
  bool get fa => widget.side == AppSide.fa;

  @override
  void initState() {
    super.initState();
    AcademyPrefs.revision.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AcademyPrefs.revision.removeListener(_changed);
    super.dispose();
  }

  Future<void> _custom() async {
    final c = TextEditingController(text: '${AcademyPrefs.goal(widget.side)}');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: LText(fa ? 'هدف دلخواه (دقیقه در روز)' : '自分《じぶん》で決《き》める（1日《にち》の分《ふん》）'),
        content: TextField(key: const Key('goal-custom-field'), controller: c, keyboardType: TextInputType.number, textDirection: TextDirection.ltr),
        actions: [
          TextButton(key: const Key('goal-custom-ok'), onPressed: () => Navigator.of(ctx).pop(int.tryParse(c.text.trim().replaceAllMapped(RegExp('[۰-۹]'), (m) => '${'۰۱۲۳۴۵۶۷۸۹'.indexOf(m[0]!)}'))), child: LText(fa ? 'ذخیره' : '保存《ほぞん》')),
        ],
      ),
    );
    c.dispose();
    if (v != null && v > 0) await AcademyPrefs.setGoal(widget.side, v);
  }

  @override
  Widget build(BuildContext context) {
    final cs = CourseStore.instanceOrNull;
    final st = AcademyStore.instanceOrNull;
    final now = DateTime.now();
    final goal = AcademyPrefs.goal(widget.side);
    final days = cs?.secondsByDay(widget.side, days: 14) ?? const <String, int>{};
    final (tf, tt, lf, lt) = weekWindows(now);
    final xpThis = st?.xpBetween(widget.side, tf, tt) ?? 0, xpLast = st?.xpBetween(widget.side, lf, lt) ?? 0;
    final goalDays = (cs?.secondsByDay(widget.side, days: 365) ?? const <String, int>{}).values.where((s) => s >= goal * 60).length;
    final yesterday = days[CourseStore.dayKey(now.subtract(const Duration(days: 1)))] ?? 0;
    final today = days[CourseStore.dayKey(now)] ?? 0;
    final badgesOn = AcademyPrefs.badges(widget.side);
    final badges = badgesFor(
      lessonsPassed: cs?.lessonsDone(widget.side).length ?? 0,
      realTasks: st?.realTasksDone(widget.side).length ?? 0,
      mistakesFixed: st?.xpCount(widget.side, 'fix:') ?? 0,
      quests: st?.questsDone(widget.side) ?? 0,
      xp: st?.xpTotal(widget.side) ?? 0,
      goalDays: goalDays,
    );
    final maxSecs = max(goal * 60, days.values.fold<int>(1, max));
    return coursePage(
      context,
      title: fa ? 'هدف و عادت' : '目標《もくひょう》と習慣《しゅうかん》',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        if (today == 0 && yesterday == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GoldNote(key: const Key('welcome-back'), text: plainRuby(fa ? 'خوش برگشتی! پیشرفتت سر جایش است؛ از همان‌جا که ماندی ادامه بده.' : 'おかえりなさい！進《すす》んだところはそのまま。続《つづ》きからどうぞ。')),
          ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LText(fa ? 'هدف روزانه' : '1日《にち》の目標《もくひょう》', size: 15, weight: FontWeight.w900),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final g in AcademyPrefs.goals)
                ChoiceChip(key: Key('goal-$g'), selected: goal == g, label: LText(fa ? '${_n(g, fa)} دقیقه' : '$g分《ふん》', size: 13), onSelected: (_) => AcademyPrefs.setGoal(widget.side, g)),
              ChoiceChip(key: const Key('goal-custom'), selected: !AcademyPrefs.goals.contains(goal), label: LText(fa ? 'دلخواه${AcademyPrefs.goals.contains(goal) ? '' : ' (${_n(goal, fa)})'}' : '自由《じゆう》${AcademyPrefs.goals.contains(goal) ? '' : '（$goal）'}', size: 13), onSelected: (_) => _custom()),
            ]),
            const SizedBox(height: 8),
            LText(fa ? 'روزهایی که نرسیدید یا نیامدید سرزنشی ندارد و چیزی صفر نمی‌شود.' : '目標《もくひょう》にとどかない日《ひ》や休《やす》んだ日《ひ》があっても、責《せ》めたりリセットしたりしません。', size: 12, color: CN.textDim),
          ]),
        ),
        const SizedBox(height: 12),
        Container(
          key: const Key('habits-days'),
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LText(fa ? '۱۴ روز اخیر (دقیقه)' : 'この14日《にち》（分《ふん》）', size: 14, weight: FontWeight.w900),
            const SizedBox(height: 10),
            SizedBox(
              height: 90,
              child: Directionality(
                textDirection: TextDirection.ltr, // time runs left → right on both sides
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (var k = 13; k >= 0; k--)
                    Expanded(
                      child: Builder(builder: (_) {
                        final d = now.subtract(Duration(days: k));
                        final s = days[CourseStore.dayKey(d)] ?? 0;
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                            Container(height: max(3.0, 70.0 * s / maxSecs), decoration: BoxDecoration(color: s >= goal * 60 ? CN.success : CN.primary.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(3))),
                            const SizedBox(height: 3),
                            Text(fa ? faDigitsAlways(d.day) : '${d.day}', style: TextStyle(fontSize: 9, color: CN.textFaint)),
                          ]),
                        );
                      }),
                    ),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Container(
          key: const Key('habits-week'),
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LText(fa ? 'مسابقه با هفته‌ی قبلِ خودت' : '先週《せんしゅう》の自分《じぶん》と勝負《しょうぶ》', size: 14, weight: FontWeight.w900),
            const SizedBox(height: 6),
            LText(fa ? 'این ۷ روز: ${_n(xpThis, fa)} امتیاز · ۷ روزِ قبلش: ${_n(xpLast, fa)}' : 'この7日《にち》：$xpThis ポイント・その前《まえ》の7日《にち》：$xpLast', size: 13.5),
            LText(
              xpThis > xpLast
                  ? (fa ? 'از هفته‌ی قبلِ خودت جلوتری.' : '先週《せんしゅう》の自分《じぶん》より進《すす》んでいます。')
                  : (fa ? 'هنوز ${_n(xpLast - xpThis, fa)} امتیاز تا رکورد هفته‌ی قبل. بی‌عجله.' : '先週《せんしゅう》まであと ${xpLast - xpThis} ポイント。あせらずに。'),
              size: 12.5,
              color: CN.textDim,
            ),
            const SizedBox(height: 6),
            LText(fa ? 'امتیاز فقط برای یادگیری واقعی است: جواب درستِ تازه، رفع اشتباه، مرور به‌موقع، قبولی درس، کار واقعی. لیگ و حساب کاربری نداریم؛ همه‌چیز روی همین گوشی است.' : 'ポイントは本当《ほんとう》の学《まな》びだけ：はじめての正解《せいかい》、まちがいの解決《かいけつ》、時間《じかん》どおりの復習《ふくしゅう》、合格《ごうかく》、本番《ほんばん》。リーグもアカウントもなし。記録《きろく》はこのスマホの中《なか》だけです。', size: 11.5, color: CN.textFaint),
          ]),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
              key: const Key('badges-switch'),
              contentPadding: EdgeInsets.zero,
              value: badgesOn,
              title: LText(fa ? 'نشان‌ها (اختیاری)' : 'バッジ（自由《じゆう》）', size: 14, weight: FontWeight.w900),
              onChanged: (v) => AcademyPrefs.setBadges(widget.side, v),
            ),
            ),
            if (badgesOn)
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final b in badges)
                  Opacity(
                    opacity: b.earned ? 1 : 0.4,
                    child: Chip(key: Key('badge-${b.id}'), avatar: Icon(b.earned ? Icons.emoji_events_rounded : Icons.lock_outline_rounded, size: 16, color: b.earned ? CN.accent : CN.textFaint), label: LText(fa ? b.fa : b.ja, size: 12)),
                  ),
              ]),
          ]),
        ),
        const SizedBox(height: 60),
      ]),
    );
  }
}

// ───────────────────────────────────────────────────────────── smart review (two boxes)

class SmartReviewScreen extends StatefulWidget {
  const SmartReviewScreen({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  State<SmartReviewScreen> createState() => _SmartReviewScreenState();
}

class _SmartReviewScreenState extends State<SmartReviewScreen> {
  bool get fa => widget.side == AppSide.fa;

  @override
  void initState() {
    super.initState();
    AcademyStore.instanceOrNull?.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AcademyStore.instanceOrNull?.removeListener(_changed);
    super.dispose();
  }

  void _run(List<ItemMemory> items, {required bool speaking}) {
    final ex = reviewExercises(widget.pack, items, speaking: speaking, seed: _seed(), maxAge: widget.maxAge);
    if (ex.isEmpty) return;
    _push(context, PracticeScreen(pack: widget.pack, exercises: ex, mode: 'review', title: speaking ? (fa ? 'مرور گفتاری' : '話《はな》す復習《ふくしゅう》') : (fa ? 'مرور آزمونی' : 'テストの復習《ふくしゅう》')));
  }

  @override
  Widget build(BuildContext context) {
    final st = AcademyStore.instanceOrNull;
    final all = st?.memories(widget.side) ?? const <ItemMemory>[];
    final test = all.where((m) => m.knowsInTest).length;
    final use = all.where((m) => m.canUse).length;
    final dueT = st?.dueTest(widget.side) ?? const <ItemMemory>[];
    final dueU = st?.dueUse(widget.side) ?? const <ItemMemory>[];
    final gap = all.where((m) => m.knowsInTest && !m.canUse).length;
    Widget bar(String label, int v, Color c) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: LText(label, size: 13.5, weight: FontWeight.w800)), LText(_n(v, fa), size: 13, weight: FontWeight.w900)]),
            const SizedBox(height: 4),
            ClipRRect(borderRadius: BorderRadius.circular(4), child: CNProgress(value: all.isEmpty ? 0 : v / all.length, minHeight: 8, color: c, backgroundColor: CN.line)),
          ]),
        );
    return coursePage(
      context,
      title: fa ? 'مرور هوشمند' : 'スマート復習《ふくしゅう》',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        Container(
          key: const Key('review-boxes'),
          padding: const EdgeInsets.all(14),
          decoration: CN.card(glow: CN.primary),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: LText(fa ? 'دو جور بلد بودن' : '2つの「わかる」', size: 15, weight: FontWeight.w900)), FeatureNewBadge(ja: !fa)]),
            LText(fa ? 'از ${_n(all.length, fa)} موردی که دیده‌اید:' : '見《み》た ${all.length} こ のうち：', size: 12.5, color: CN.textDim),
            const SizedBox(height: 8),
            bar(fa ? 'تو آزمون بلدم' : 'テストでわかる', test, CN.primary),
            bar(fa ? 'تو حرف زدن بلدم' : '話《はな》すときに使《つか》える', use, CN.success),
            if (gap > 0) LText(fa ? '${_n(gap, fa)} مورد را در تمرین بلدید ولی هنوز نگفته‌اید؛ «مرور گفتاری» همین‌ها را می‌آورد.' : '$gapこは練習《れんしゅう》ではわかるのに、まだ言《い》えていません。「話《はな》す復習《ふくしゅう》」で練習《れんしゅう》します。', size: 12.5),
          ]),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('review-test'),
          onPressed: dueT.isEmpty ? null : () => _run(dueT, speaking: false),
          icon: const Icon(Icons.quiz_rounded),
          label: LText(fa ? 'مرور آزمونی (${_n(dueT.length, fa)} مورد سررسید)' : 'テストの復習《ふくしゅう》（${dueT.length}こ）', color: dueT.isEmpty ? CN.textDim : CN.onPrimary, weight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          key: const Key('review-speak'),
          onPressed: dueU.isEmpty ? null : () => _run(dueU, speaking: true),
          icon: const Icon(Icons.record_voice_over_rounded),
          label: LText(fa ? 'مرور گفتاری (${_n(dueU.length, fa)} مورد)' : '話《はな》す復習《ふくしゅう》（${dueU.length}こ）', weight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        LText(
          fa ? 'فاصله‌ها: درست ← فاصله‌ی بیشتر (۱، ۲، ۴، ۷، ۱۵، ۳۰ روز)، غلط ← ۱۰ دقیقه‌ی بعد دوباره. «تو حرف زدن» فقط با گفتن (تشخیص گفتار) یا کار واقعی بالا می‌رود.' : '正解《せいかい》→間《ま》をあける（1・2・4・7・15・30日《にち》）、まちがい→10分後《ぷんご》にもう一度《いちど》。「話《はな》すとき」は声《こえ》に出《だ》したとき（音声認識《おんせいにんしき》）か本番《ほんばん》でだけ上《あ》がります。',
          size: 11.5,
          color: CN.textFaint,
        ),
      ]),
    );
  }
}

/// Review questions: recognition types for the «test» box, saying types for the «use» box (pure, tested).
List<Exercise> reviewExercises(CoursePack pack, List<ItemMemory> items, {required bool speaking, required int seed, required int maxAge, int max = 12}) {
  final b = ExerciseBuilder(pack, seed: seed, maxAge: maxAge, mode: 'review');
  final r = Random(seed);
  final out = <Exercise>[];
  for (final m in items) {
    if (out.length >= max) break;
    final it = pack.item(m.item);
    if (it == null || it.lesson.age > maxAge) continue;
    final types = speaking
        ? [ExType.speak, ExType.shadowing]
        : (it.isWord ? [ExType.pickMeaning, ExType.listenWord, ExType.meaningCheck, ExType.pickWord] : [ExType.translateFrom, ExType.listenMeaning, ExType.fillBlank, ExType.meaningCheck]);
    types.shuffle(r);
    for (final t in types) {
      final e = b.make(t, it.lesson, it: it);
      if (e != null && e.item?.id == it.id) {
        out.add(e);
        break;
      }
    }
  }
  return out;
}

// ───────────────────────────────────────────────────────────── skills (12 dimensions)

class SkillsScreen extends StatelessWidget {
  const SkillsScreen({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  Widget build(BuildContext context) {
    final fa = side == AppSide.fa;
    final log = CourseStore.instanceOrNull?.attempts(side) ?? const <Attempt>[];
    final dims = dimensionScores(log);
    return coursePage(
      context,
      title: fa ? '۱۲ مهارت من' : '12のスキル',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: CN.card(glow: CN.primary),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: LText(fa ? 'کجا قوی هستید و کجا نه — و چرا' : 'どこが強《つよ》くて、どこが弱《よわ》いか（そしてなぜか）', size: 14.5, weight: FontWeight.w900)), FeatureNewBadge(ja: !fa)]),
            LText(fa ? 'از جواب‌های خودتان روی همین گوشی حساب می‌شود (بدون اینترنت). برای هر ضعف یک مینی‌دوره‌ی کوتاه هست.' : 'このスマホのあなたの答《こた》えから計算《けいさん》します（オフライン）。弱《よわ》いところには短《みじか》いミニコースがあります。', size: 12.5, color: CN.textDim),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('skills-analysis'),
                onPressed: () => _push(context, AnalysisScreen(pack: pack, side: side, maxAge: maxAge)),
                icon: const Icon(Icons.insights_rounded, size: 18),
                label: LText(fa ? 'تحلیل دقیق‌تر علت‌ها' : 'くわしい原因《げんいん》分析《ぶんせき》', size: 12.5),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        for (final d in dims)
          Container(
            key: Key('dim-${d.dim.name}'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: CN.card(radius: 14, glow: d.weak ? CN.error : null),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: LText(dimName(d.dim, fa: fa), size: 14, weight: FontWeight.w800)),
                LText(
                  !d.measured
                      ? (fa ? 'هنوز کم' : 'まだ少《すく》ない')
                      : d.dim == Dim.speed
                          ? (fa ? '${_n((d.msAvg / 1000).round(), fa)} ثانیه' : '${(d.msAvg / 1000).round()}秒《びょう》')
                          : (fa ? '${_n((d.ratio * 100).round(), fa)}٪' : '${(d.ratio * 100).round()}%'),
                  size: 12.5,
                  weight: FontWeight.w800,
                  color: d.weak ? CN.errorText : CN.textDim,
                ),
              ]),
              const SizedBox(height: 4),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: CNProgress(value: d.measured ? d.ratio : 0, minHeight: 6, color: d.weak ? CN.error : CN.primary, backgroundColor: CN.line)),
              if (d.weak) ...[
                Padding(padding: const EdgeInsets.only(top: 6), child: LText(causeText(d.cause!, d.dim, fa: fa), size: 12.5)),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton.tonal(
                    key: Key('dim-fix-${d.dim.name}'),
                    onPressed: () => openDimensionCourse(context, pack: pack, side: side, maxAge: maxAge, score: d),
                    child: LText(fa ? 'مینی‌دوره' : 'ミニコース', size: 12.5, weight: FontWeight.w800),
                  ),
                ),
              ],
            ]),
          ),
        const SizedBox(height: 60),
      ]),
    );
  }
}

/// A short course for one weak dimension: practice (types of that dimension, the missed items first) → re-test with
/// other items (seed) → pass ≥ 80 % = «تسلط کافی / 定着《ていちゃく》»; failing moves to the next stage, which starts
/// the types from another angle (saved as remedial `dim:<name>` in the course store).
List<Exercise> dimensionPractice(CoursePack pack, DimScore d, {required int seed, required int maxAge, required int stage, List<IdiomQ> idioms = const [], bool retest = false, List<CLesson> fallback = const []}) {
  final b = ExerciseBuilder(pack, seed: seed, maxAge: maxAge, mode: retest ? 'retest' : 'remedial', idioms: idioms);
  final types = kDimPractice[d.dim]!;
  final rotated = [for (var k = 0; k < types.length; k++) types[(k + stage) % types.length]];
  final targets = [for (final id in d.items) ?pack.item(id)].where((it) => it.lesson.age <= maxAge).toList();
  final lessons = <CLesson>{for (final t in targets) t.lesson};
  if (lessons.isEmpty) lessons.addAll(fallback.isEmpty ? pack.lessonsFor(maxAge).take(2) : fallback);
  final ls = lessons.toList();
  final out = <Exercise>[];
  final r = Random(seed);
  for (var k = 0; k < 8 && ls.isNotEmpty; k++) {
    final t = rotated[k % rotated.length];
    final it = !retest && k < targets.length ? targets[k] : null;
    final e = (it != null ? b.make(t, it.lesson, it: it) : null) ?? b.make(t, ls[r.nextInt(ls.length)]);
    if (e != null) out.add(e);
  }
  return out;
}

void openDimensionCourse(BuildContext context, {required CoursePack pack, required AppSide side, required int maxAge, required DimScore score}) async {
  final fa = side == AppSide.fa;
  final key = 'dim:${score.dim.name}';
  final stage = CourseStore.instanceOrNull?.remedial(side, key)?.stage ?? 0;
  final idioms = score.dim == Dim.idioms ? await loadIdioms(side, maxAge: maxAge) : const <IdiomQ>[];
  if (!context.mounted) return;
  final learned = learnedLessons(pack, CourseStore.instanceOrNull?.lessonsDone(side) ?? const {}, maxAge: maxAge);
  final practice = dimensionPractice(pack, score, seed: _seed(), maxAge: maxAge, stage: stage, idioms: idioms, fallback: learned);
  _push(
    context,
    PracticeScreen(
      pack: pack,
      exercises: practice,
      mode: 'remedial',
      title: '${fa ? 'مینی‌دوره' : 'ミニコース'}: ${dimName(score.dim, fa: fa)}',
      onFinish: (c, _) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: FilledButton(
          key: const Key('dim-retest'),
          onPressed: () => Navigator.of(c).pushReplacement(MaterialPageRoute<void>(
            builder: (_) => PracticeScreen(
              pack: pack,
              exercises: dimensionPractice(pack, score, seed: _seed() + 7, maxAge: maxAge, stage: stage + 1, idioms: idioms, retest: true, fallback: learned),
              mode: 'retest',
              title: fa ? 'آزمون دوباره (سؤال‌های تازه)' : '確認《かくにん》テスト（新《あたら》しい問題《もんだい》）',
              onFinish: (c2, r) {
                final ok = r.isEmpty ? 0.0 : r.where((x) => x.$2).length / r.length;
                final passed = ok >= 0.8;
                CourseStore.instanceOrNull?.setRemedial(side, key, passed ? stage : stage + 1, passed ? 'done' : 'retry');
                if (passed) AcademyStore.instanceOrNull?.addXp(side, Xp.remedialPassed, '$key:${AcademyStore.dayKey(DateTime.now())}');
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: GoldNote(
                    text: plainRuby(passed
                        ? (fa ? 'تسلط کافی! این مهارت بهتر شد.' : '定着《ていちゃく》しました！このスキルがよくなりました。')
                        : (fa ? 'هنوز نه؛ دفعه‌ی بعد از زاویه‌ی دیگری (نوع تمرین دیگر) شروع می‌کنیم.' : 'まだです。次《つぎ》はちがう角度《かくど》（ちがう練習《れんしゅう》）から始《はじ》めます。')),
                  ),
                );
              },
            ),
          )),
          child: LText(fa ? 'آزمون دوباره با سؤال‌های تازه' : '新《あたら》しい問題《もんだい》で確認《かくにん》テスト', color: CN.onPrimary, weight: FontWeight.w800),
        ),
      ),
    ),
  );
}

// ───────────────────────────────────────────────────────────── exercise types

class ExerciseTypesScreen extends StatelessWidget {
  const ExerciseTypesScreen({super.key, required this.side});
  final AppSide side;
  @override
  Widget build(BuildContext context) {
    final fa = side == AppSide.fa;
    return coursePage(
      context,
      title: fa ? 'انواع تمرین' : '練習《れんしゅう》の種類《しゅるい》',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        LText(
          fa ? '${_n(ExType.values.length, fa)} نوع تمرین؛ همه از واژه‌ها و جمله‌های خود درس ساخته می‌شوند (کنایه و ضرب‌المثل از بسته‌های منبع‌دار).' : '${ExType.values.length}種類《しゅるい》。すべてレッスンの言葉《ことば》と文《ぶん》から作《つく》ります（慣用句《かんようく》・ことわざは出典《しゅってん》つきのパックから）。',
          size: 13,
          color: CN.textDim,
        ),
        const SizedBox(height: 8),
        for (final (i, t) in ExType.values.indexed)
          ListTile(
            key: Key('extype-${t.name}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(radius: 13, backgroundColor: CN.primary.withValues(alpha: 0.15), child: Text(_n(i + 1, fa), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: CN.accentText))),
            title: LText(exTypeName(t, fa: fa), size: 14, weight: FontWeight.w700),
            trailing: i >= 16 ? FeatureNewBadge(ja: !fa) : null,
          ),
      ]),
    );
  }
}
