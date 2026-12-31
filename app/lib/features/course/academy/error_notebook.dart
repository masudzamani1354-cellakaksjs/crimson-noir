// «دفترچه‌ی اشتباه‌ها» / 「まちがいノート」: every wrong answer with its reason (academy_hooks.dart). Each mistake comes
// back with fresh examples from sourced material (examples.dart) and in practice with ANOTHER exercise type than the one
// it was missed in; after two right answers later it counts as fixed (never deleted unless the learner removes it).
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/mode/app_side.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../course_exercises.dart';
import '../course_model.dart';
import '../course_practice.dart';
import '../course_progress.dart';
import '../course_widgets.dart';
import 'academy_rules.dart';
import 'academy_store.dart';
import 'examples.dart';
import 'idioms.dart';

const _wordTypes = [ExType.pickMeaning, ExType.listenWord, ExType.typeReading, ExType.spellWord, ExType.meaningCheck, ExType.pickWord];
const _sentTypes = [ExType.translateFrom, ExType.wordOrder, ExType.dictation, ExType.typeTranslation, ExType.listenMeaning, ExType.fillBlank];

/// Practice for open mistakes: each one in another type than the one it was missed in (pure, tested).
List<Exercise> notebookPractice(CoursePack pack, List<Mistake> ms, {required int seed, required int maxAge, List<IdiomQ> idioms = const [], int max = 12}) {
  final b = ExerciseBuilder(pack, seed: seed, maxAge: maxAge, mode: 'review', idioms: idioms);
  final r = Random(seed);
  final out = <Exercise>[];
  for (final m in ms) {
    if (out.length >= max) break;
    final it = pack.item(m.item);
    Exercise? e;
    if (it != null) {
      if (it.lesson.age > maxAge) continue;
      final types = [...(it.isWord ? _wordTypes : _sentTypes)]..shuffle(r);
      for (final t in types) {
        if (t.name == m.type) continue;
        e = b.make(t, it.lesson, it: it);
        if (e != null && e.item?.id == it.id) break;
        e = null;
      }
    } else {
      final lesson = m.lesson == null ? null : pack.lesson(m.lesson!);
      if (lesson == null || lesson.age > maxAge) continue;
      if (m.item.startsWith('err:')) {
        e = (m.type == 'findError' ? b.make(ExType.spotError, lesson) : b.make(ExType.findError, lesson)) ?? b.make(ExType.spotError, lesson);
      } else if (m.item.startsWith('idiom:')) {
        final q = idioms.where((x) => 'idiom:${x.id}' == m.item).toList();
        if (q.isNotEmpty) e = ExerciseBuilder(pack, seed: seed + out.length, maxAge: maxAge, mode: 'review', idioms: [q.first, ...idioms.where((x) => x.id != q.first.id).take(12)]).make(ExType.idiom, lesson);
      } else if (m.item.startsWith('dlg')) {
        e = b.make(m.type == 'dialogueOrder' ? ExType.dialogueReply : ExType.dialogueOrder, lesson) ?? b.make(ExType.dialogueReply, lesson);
      }
    }
    if (e != null) out.add(e);
  }
  return out;
}

class ErrorNotebookScreen extends StatefulWidget {
  const ErrorNotebookScreen({super.key, required this.pack, required this.side, required this.maxAge, this.lessonId});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  final String? lessonId;
  @override
  State<ErrorNotebookScreen> createState() => _ErrorNotebookScreenState();
}

class _ErrorNotebookScreenState extends State<ErrorNotebookScreen> {
  bool _showFixed = false;
  ExamplePool? _pool;
  List<IdiomQ> _idioms = const [];

  bool get fa => widget.side == AppSide.fa;

  @override
  void initState() {
    super.initState();
    AcademyStore.instanceOrNull?.addListener(_changed);
    examplePoolFor(widget.pack, widget.maxAge).then((p) {
      if (mounted) setState(() => _pool = p);
    });
    loadIdioms(widget.side, maxAge: widget.maxAge).then((v) {
      if (mounted) setState(() => _idioms = v);
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AcademyStore.instanceOrNull?.removeListener(_changed);
    super.dispose();
  }

  List<Mistake> get _list {
    final all = AcademyStore.instanceOrNull?.mistakes(widget.side, open: true, fixed: _showFixed) ?? const <Mistake>[];
    return widget.lessonId == null ? all : all.where((m) => m.lesson == widget.lessonId).toList();
  }

  void _practice(List<Mistake> ms) {
    final ex = notebookPractice(widget.pack, ms.where((m) => !m.resolved).toList(), seed: DateTime.now().microsecondsSinceEpoch & 0x7fffffff, maxAge: widget.maxAge, idioms: _idioms);
    if (ex.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PracticeScreen(pack: widget.pack, exercises: ex, mode: 'review', title: fa ? 'تمرین اشتباه‌ها' : 'まちがいの練習《れんしゅう》')));
  }

  Widget _card(Mistake m) {
    final it = widget.pack.item(m.item);
    final lesson = m.lesson == null ? null : widget.pack.lesson(m.lesson!);
    final ex = it == null || _pool == null ? const <MoreExample>[] : freshExamples(it, _pool!, ja: widget.pack.ja, turn: m.count + DateTime.now().day);
    final type = ExType.values.where((t) => t.name == m.type).firstOrNull;
    return Container(
      key: Key('mistake-${m.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: CN.card(radius: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: LText([if (type != null) exTypeName(type, fa: fa), if (lesson != null) (fa ? 'درس ${faDigitsAlways(lesson.n)}' : 'レッスン${lesson.n}')].join(' · '), size: 11.5, color: CN.textDim, weight: FontWeight.w700)),
          if (m.resolved)
            LText(fa ? 'درست شد ✓' : '解決《かいけつ》 ✓', size: 11.5, color: CN.success, weight: FontWeight.w800)
          else
            LText(fa ? '${faDigitsAlways(m.wins)}/۲ تا درست شدن' : '解決《かいけつ》まで ${m.wins}/2', size: 11.5, color: CN.accentText, weight: FontWeight.w800),
          IconButton(
            key: Key('mistake-remove-${m.id}'),
            visualDensity: VisualDensity.compact,
            tooltip: fa ? 'حذف از دفترچه' : 'ノートから消《け》す',
            onPressed: () => AcademyStore.instanceOrNull?.removeMistake(m.id),
            icon: Icon(Icons.close_rounded, size: 18, color: CN.textFaint),
          ),
        ]),
        if (m.wrong.isNotEmpty)
          Row(children: [Icon(Icons.close_rounded, color: CN.errorText, size: 18), const SizedBox(width: 6), Expanded(child: _maybeTarget(m.wrong))]),
        Row(children: [
          Icon(Icons.check_rounded, color: CN.success, size: 18),
          const SizedBox(width: 6),
          Expanded(child: _maybeTarget(m.right)),
          if (it != null) TSpeak(it.text, size: 28),
          if (it != null && !it.isWord) TDna(it.text, size: 28),
        ]),
        Padding(padding: const EdgeInsets.only(top: 4), child: LText(m.why, size: 13)),
        if (m.count > 1) LText(fa ? '${faDigitsAlways(m.count)} بار تکرار شده' : '${m.count}回《かい》くり返《かえ》し', size: 11.5, color: CN.textFaint),
        if (ex.isNotEmpty) ...[
          const SizedBox(height: 6),
          LText(fa ? 'مثال تازه (از منبع):' : '新《あたら》しい例文《れいぶん》（出典《しゅってん》あり）：', size: 12, weight: FontWeight.w800, color: CN.accentText),
          for (final e in ex)
            Padding(
              key: const Key('mistake-example'),
              padding: const EdgeInsets.only(top: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TText(text: e.text, latin: e.latin, size: 15),
                LText(e.meaning, size: 12, color: CN.textDim),
                Directionality(textDirection: TextDirection.ltr, child: Text(e.source, style: TextStyle(fontSize: 10, color: CN.textFaint))),
              ]),
            ),
        ],
      ]),
    );
  }

  /// Target-language text when it is one (the right answer of a meaning question is the meaning itself).
  Widget _maybeTarget(String s) {
    final isTarget = widget.pack.ja ? RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]').hasMatch(s) : RegExp(r'[\u0600-\u06FF]').hasMatch(s);
    return isTarget ? TText(text: s, size: 16, showLatin: false) : LText(s, size: 14);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final open = list.where((m) => !m.resolved).toList();
    return coursePage(
      context,
      title: fa ? 'دفترچه‌ی اشتباه‌ها' : 'まちがいノート',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: CN.card(glow: CN.primary),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.menu_book_rounded, color: CN.accent),
              const SizedBox(width: 8),
              Expanded(child: LText(fa ? 'هر اشتباه با دلیلش اینجاست' : 'まちがいは理由《りゆう》といっしょにここにあります', size: 14.5, weight: FontWeight.w900)),
              FeatureNewBadge(ja: !fa),
            ]),
            const SizedBox(height: 4),
            LText(
              fa ? 'هر کدام بعداً با مثال تازه و نوع تمرین دیگری برمی‌گردد. دو بار درست جواب بدهید تا «درست شد» بخورد. چیزی پاک نمی‌شود مگر خودتان بخواهید.' : 'あとで新《あたら》しい例文《れいぶん》とちがう練習《れんしゅう》でまた出《で》てきます。2回《かい》正解《せいかい》すると「解決《かいけつ》」。自分《じぶん》で消《け》さないかぎり消《き》えません。',
              size: 12.5,
              color: CN.textDim,
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  key: const Key('notebook-practice'),
                  onPressed: open.isEmpty ? null : () => _practice(open),
                  icon: const Icon(Icons.fitness_center_rounded),
                  label: LText(fa ? 'تمرین ${faDigitsAlways(min(open.length, 12))} اشتباه' : 'まちがい${min(open.length, 12)}この練習《れんしゅう》', color: open.isEmpty ? CN.textDim : CN.onPrimary, weight: FontWeight.w800, size: 13),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                key: const Key('notebook-show-fixed'),
                selected: _showFixed,
                label: LText(fa ? 'درست‌شده‌ها هم' : '解決《かいけつ》ずみも', size: 12),
                onSelected: (v) => setState(() => _showFixed = v),
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
        if (list.isEmpty)
          Padding(padding: const EdgeInsets.all(20), child: LText(fa ? 'فعلاً اشتباهی ثبت نشده. هر وقت جوابی غلط شد، اینجا می‌آید.' : 'いまはまちがいがありません。まちがえると、ここに入《はい》ります。', size: 14, color: CN.textDim, align: TextAlign.center)),
        for (final m in list) _card(m),
        const SizedBox(height: 60),
      ]),
    );
  }
}
