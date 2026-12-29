// A short personal mini-course for one diagnosed cause (course_diagnosis.dart), like a private teacher:
//   1. say what goes wrong, in plain words (the cause's own explanation + the lesson's grammar note)
//   2. simple examples
//   3. targeted practice from easy to hard, with pictures / audio / dialogue where the cause needs them
//   4. a short re-test with items and exercise types NOT used in the practice
//   5. pass (≥ 80 %) → «تسلط کافی / 定着» ; fail → the next stage explains it another way and switches the
//      exercise types (never the same questions again); after the last stage it starts over with new items.
import 'course_diagnosis.dart';
import 'course_exercises.dart';
import 'course_model.dart';

const remedialPass = 0.8;
const remedialStages = 3;

class RemedialPlan {
  RemedialPlan({required this.finding, required this.stage, required this.lessons, required this.practice, required this.retest, required this.styleNote});
  final Finding finding;
  final int stage;
  final List<CLesson> lessons;
  final List<Exercise> practice;
  final List<Exercise> retest;

  /// How this stage explains (shown to the learner: e.g. "this time: examples first, rule after").
  final String styleNote;
}

/// Practice types per cause and stage (easy → hard). Stage 1+ deliberately uses other types than stage 0.
const Map<Cause, List<List<ExType>>> _types = {
  Cause.listening: [
    [ExType.listenWord, ExType.listenWord, ExType.listenMeaning, ExType.dialogueReply],
    [ExType.match, ExType.listenWord, ExType.speak, ExType.listenMeaning],
    [ExType.typeReading, ExType.listenMeaning, ExType.listenWord],
  ],
  Cause.forgotten: [
    [ExType.picture, ExType.pickMeaning, ExType.pickWord, ExType.typeReading],
    [ExType.match, ExType.listenWord, ExType.translateFrom, ExType.speak],
    [ExType.pickWord, ExType.fillBlank, ExType.typeReading],
  ],
  Cause.notLearned: [
    [ExType.picture, ExType.pickMeaning, ExType.match, ExType.pickWord],
    [ExType.listenWord, ExType.typeReading, ExType.translateFrom],
    [ExType.match, ExType.speak, ExType.pickWord],
  ],
  Cause.grammar: [
    [ExType.spotError, ExType.fillBlank, ExType.translateFrom, ExType.buildSentence],
    [ExType.translateTo, ExType.wordOrder, ExType.dialogueReply, ExType.fillBlank],
    [ExType.listenMeaning, ExType.spotError, ExType.buildSentence],
  ],
  Cause.structure: [
    [ExType.translateFrom, ExType.wordOrder, ExType.wordOrder, ExType.buildSentence],
    [ExType.spotError, ExType.translateTo, ExType.buildSentence],
    [ExType.fillBlank, ExType.wordOrder, ExType.listenMeaning],
  ],
  Cause.pronunciation: [
    [ExType.listenWord, ExType.speak, ExType.speak],
    [ExType.match, ExType.listenWord, ExType.speak],
    [ExType.speak, ExType.listenMeaning, ExType.speak],
  ],
  Cause.speed: [
    [ExType.pickMeaning, ExType.listenWord, ExType.pickWord, ExType.pickMeaning],
    [ExType.match, ExType.translateFrom, ExType.listenWord],
    [ExType.pickWord, ExType.fillBlank, ExType.listenMeaning],
  ],
};

/// Re-test types: never the practice's first types of this stage.
const Map<Cause, List<ExType>> _retestTypes = {
  Cause.listening: [ExType.listenMeaning, ExType.listenWord, ExType.dialogueReply],
  Cause.forgotten: [ExType.typeReading, ExType.listenWord, ExType.pickWord],
  Cause.notLearned: [ExType.pickWord, ExType.listenWord, ExType.typeReading],
  Cause.grammar: [ExType.buildSentence, ExType.translateTo, ExType.fillBlank],
  Cause.structure: [ExType.buildSentence, ExType.translateTo],
  Cause.pronunciation: [ExType.speak],
  Cause.speed: [ExType.listenWord, ExType.pickMeaning, ExType.translateFrom],
};

RemedialPlan buildRemedial(Finding f, CoursePack pack, {required int stage, required int maxAge, required int seed, bool speech = true}) {
  final b = ExerciseBuilder(pack, seed: seed, maxAge: maxAge, mode: 'remedial');
  final lessons = <CLesson>{};
  final targets = <CItem>[];
  for (final id in f.targets) {
    final it = pack.item(id);
    if (it != null && it.lesson.age <= maxAge) {
      targets.add(it);
      lessons.add(it.lesson);
    }
  }
  if (f.pattern != null) {
    final l = pack.lesson(f.pattern!);
    if (l != null && l.age <= maxAge) lessons.add(l);
  }
  final ls = lessons.toList();
  final st = stage % remedialStages;
  final practice = <Exercise>[];
  final used = <String>{};
  if (ls.isNotEmpty) {
    final types = _types[f.cause]![st];
    var k = 0;
    for (final t in types) {
      if (t == ExType.speak && !speech) continue;
      // targeted items first, then the lessons' other items
      final it = k < targets.length ? targets[k] : null;
      final l = it?.lesson ?? ls[k % ls.length];
      final e = (it != null && _fits(t, it) ? b.make(t, l, it: it) : null) ?? b.make(t, l);
      if (e != null) {
        practice.add(e);
        if (e.item != null) used.add(e.item!.id);
      }
      k++;
    }
    // a second round for the targets on the hardest type of the stage
    for (final it in targets.take(4)) {
      final e = b.make(types.last, it.lesson, it: _fits(types.last, it) ? it : null);
      if (e != null) practice.add(e);
    }
  }
  // re-test: items not practised, other types
  final retest = <Exercise>[];
  final rb = ExerciseBuilder(pack, seed: seed * 7 + 3, maxAge: maxAge, mode: 'retest');
  for (final l in ls) {
    final fresh = [...l.words, ...l.sentences].where((i) => !used.contains(i.id)).toList();
    for (final t in _retestTypes[f.cause]!) {
      if (t == ExType.speak && !speech) continue;
      final cand = fresh.where((i) => _fits(t, i)).toList();
      final e = cand.isNotEmpty ? rb.make(t, l, it: cand[(retest.length + seed) % cand.length]) : rb.make(t, l);
      if (e != null) retest.add(e);
    }
  }
  return RemedialPlan(finding: f, stage: st, lessons: ls, practice: practice, retest: retest.take(6).toList(), styleNote: '');
}

bool _fits(ExType t, CItem it) => switch (t) {
      ExType.pickMeaning || ExType.pickWord || ExType.listenWord || ExType.typeReading || ExType.match => it.isWord,
      ExType.picture => it.isWord && it.image != null,
      ExType.listenMeaning || ExType.translateFrom || ExType.translateTo || ExType.fillBlank || ExType.wordOrder || ExType.buildSentence => !it.isWord,
      _ => true,
    };

/// How each stage explains, so a failed re-test never repeats the same explanation.
String stageStyle(int stage, {required bool ja}) => switch (stage % remedialStages) {
      0 => ja ? 'まず、きまりを短《みじか》く説明《せつめい》します。' : 'اول قاعده را کوتاه توضیح می‌دهیم.',
      1 => ja ? '今度《こんど》は例文《れいぶん》から始《はじ》めて、正《ただ》しい文《ぶん》とまちがった文《ぶん》をくらべます。' : 'این بار از مثال شروع می‌کنیم و جمله‌ی درست و غلط را کنار هم می‌گذاریم.',
      _ => ja ? '今度《こんど》は耳《みみ》と口《くち》を使《つか》います（聞《き》く・言《い》う）。' : 'این بار با گوش و زبان کار می‌کنیم (شنیدن و گفتن).',
    };
