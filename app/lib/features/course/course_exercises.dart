// Exercise generation for the course: made fresh from the lesson's words, sentences, spot-the-error items,
// dialogues and sensitive items each time, with a random seed, so answers cannot be memorised by position.
// Pure Dart (no Flutter), unit-tested. Every exercise names its item, skill, context and grammar pattern so the
// diagnosis (course_diagnosis.dart) can tell WHY something goes wrong, not only where.
import 'dart:math';

import 'course_model.dart';
import 'course_store.dart';

enum ExType {
  pickMeaning, // see the target word → choose its meaning
  pickWord, // see the meaning → choose the target word
  picture, // see a picture → choose the word
  listenWord, // hear a word → choose it (audio only)
  listenMeaning, // hear a sentence → choose its meaning
  translateFrom, // target sentence → choose the translation
  translateTo, // learner-language sentence → choose the target sentence
  fillBlank, // a sentence with one gap → choose the missing piece
  wordOrder, // put the pieces in order
  buildSentence, // put the pieces in order; one extra piece does not belong
  spotError, // which of two sentences is correct
  typeReading, // type the reading (kana / Latin) of a word you see
  speak, // hear, then say it (recorded, compared)
  dialogueReply, // choose the natural next line of a dialogue
  match, // match 4 words to 4 meanings
  register, // how strong / when is it OK (sensitive items, 14+)
}

class Exercise {
  Exercise({
    required this.id,
    required this.type,
    required this.skill,
    required this.ctx,
    required this.item,
    this.pattern,
    this.prompt = '',
    this.promptItem,
    this.options = const [],
    this.answer = 0,
    this.pieces = const [],
    this.answerOrder = const [],
    this.pairs = const [],
    this.expected = '',
    this.explain,
    this.lessonId,
  });
  final String id;
  final ExType type;
  final Skill skill;
  final AnsCtx ctx;
  final CItem? item;
  final String? pattern;

  /// Text shown (or spoken, for listening types) as the question.
  final String prompt;
  final CItem? promptItem;
  final List<String> options;
  final int answer;

  /// Word order: shuffled pieces and the right sequence (indexes into [pieces]).
  final List<String> pieces;
  final List<int> answerOrder;

  /// Match: (target, meaning) pairs; shown shuffled.
  final List<(String, String)> pairs;

  /// typeReading / speak: what is expected.
  final String expected;
  final String? explain;
  final String? lessonId;

  /// The item key logged for the diagnosis.
  String get logKey => item?.id ?? id;
}

/// A deterministic shuffle helper seeded per session.
class ExRandom {
  ExRandom(int seed) : r = Random(seed);
  final Random r;
  List<T> shuffled<T>(Iterable<T> xs) => xs.toList()..shuffle(r);
  T pick<T>(List<T> xs) => xs[r.nextInt(xs.length)];
}

/// Options = the right one + up to [n]-1 others from [pool] (distinct, not equal to the right one), shuffled.
(List<String>, int) optionsWith(String right, Iterable<String> pool, ExRandom rnd, {int n = 4}) {
  final others = rnd.shuffled(pool.where((p) => p.trim().isNotEmpty && p != right).toSet()).take(n - 1).toList();
  final all = rnd.shuffled([right, ...others]);
  return (all, all.indexOf(right));
}

String _blankOf(CItem s, ExRandom rnd, List<String> chunks) => chunks.isEmpty ? '' : chunks[rnd.r.nextInt(chunks.length)];

/// Builds exercises from a set of lessons (the lesson itself, or a whole level for an exam).
class ExerciseBuilder {
  ExerciseBuilder(this.pack, {required this.seed, required this.maxAge, this.mode = 'lesson'}) : rnd = ExRandom(seed);
  final CoursePack pack;
  final int seed;
  final int maxAge;
  final String mode;
  final ExRandom rnd;
  int _n = 0;

  String _id(String kind) => '$mode.$seed.${_n++}.$kind';

  List<CItem> _wordPool(CLesson l) => [for (final x in pack.lessonsFor(maxAge).where((o) => o.level.id == l.level.id)) ...x.words];
  List<CItem> _sentPool(CLesson l) => [for (final x in pack.lessonsFor(maxAge).where((o) => o.level.id == l.level.id)) ...x.sentences];

  Exercise? make(ExType t, CLesson l, {CItem? it}) {
    final words = l.words, sents = l.sentences;
    switch (t) {
      case ExType.pickMeaning:
        final w = it ?? rnd.pick<CItem>(words);
        final (o, a) = optionsWith(w.meaning, _wordPool(l).map((x) => x.meaning), rnd);
        return Exercise(id: _id('pm'), type: t, skill: Skill.vocab, ctx: AnsCtx.read, item: w, promptItem: w, options: o, answer: a, lessonId: l.id);
      case ExType.pickWord:
        final w = it ?? rnd.pick<CItem>(words);
        final (o, a) = optionsWith(w.text, _wordPool(l).map((x) => x.text), rnd);
        return Exercise(id: _id('pw'), type: t, skill: Skill.vocab, ctx: AnsCtx.read, item: w, prompt: w.meaning, options: o, answer: a, lessonId: l.id);
      case ExType.picture:
        final pics = words.where((w) => w.image != null).toList();
        if (pics.isEmpty) return null;
        final w = it != null && it.image != null ? it : rnd.pick(pics);
        final (o, a) = optionsWith(w.text, _wordPool(l).map((x) => x.text), rnd);
        return Exercise(id: _id('pic'), type: t, skill: Skill.vocab, ctx: AnsCtx.read, item: w, promptItem: w, options: o, answer: a, lessonId: l.id);
      case ExType.listenWord:
        final w = it ?? rnd.pick<CItem>(words);
        final (o, a) = optionsWith(w.text, _wordPool(l).map((x) => x.text), rnd);
        return Exercise(id: _id('lw'), type: t, skill: Skill.listening, ctx: AnsCtx.heard, item: w, promptItem: w, options: o, answer: a, lessonId: l.id);
      case ExType.listenMeaning:
        if (sents.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(sents);
        final (o, a) = optionsWith(s.meaning, _sentPool(l).map((x) => x.meaning), rnd);
        return Exercise(id: _id('lm'), type: t, skill: Skill.listening, ctx: AnsCtx.heard, item: s, promptItem: s, options: o, answer: a, pattern: l.id, lessonId: l.id);
      case ExType.translateFrom:
        if (sents.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(sents);
        final (o, a) = optionsWith(s.meaning, _sentPool(l).map((x) => x.meaning), rnd);
        return Exercise(id: _id('tf'), type: t, skill: Skill.reading, ctx: AnsCtx.read, item: s, promptItem: s, options: o, answer: a, pattern: l.id, lessonId: l.id);
      case ExType.translateTo:
        if (sents.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(sents);
        final (o, a) = optionsWith(s.text, _sentPool(l).map((x) => x.text), rnd);
        return Exercise(id: _id('tt'), type: t, skill: Skill.writing, ctx: AnsCtx.written, item: s, prompt: s.meaning, options: o, answer: a, pattern: l.id, lessonId: l.id);
      case ExType.fillBlank:
        if (sents.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(sents);
        final ch = s.chunks();
        if (ch.length < 2) return null;
        final gap = _blankOf(s, rnd, ch);
        final shown = [for (final c in ch) c == gap ? '＿＿' : c].join(pack.ja ? '' : ' ');
        final pool = <String>{for (final x in _sentPool(l)) ...x.chunks()}..remove(gap);
        final (o, a) = optionsWith(gap, pool, rnd);
        return Exercise(id: _id('fb'), type: t, skill: Skill.grammar, ctx: AnsCtx.read, item: s, prompt: shown, options: o, answer: a, pattern: l.id, lessonId: l.id, explain: s.meaning);
      case ExType.wordOrder:
      case ExType.buildSentence:
        if (sents.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(sents);
        final ch = s.chunks();
        if (ch.length < 3) return null;
        final extra = t == ExType.buildSentence ? <String>[for (final x in _sentPool(l)) ...x.chunks()].where((c) => !ch.contains(c)).toList() : <String>[];
        final pieces = rnd.shuffled([...ch, if (extra.isNotEmpty) rnd.pick(extra)]);
        final used = <int>{};
        final order = <int>[];
        for (final c in ch) {
          final i = List.generate(pieces.length, (k) => k).firstWhere((k) => pieces[k] == c && !used.contains(k));
          used.add(i);
          order.add(i);
        }
        return Exercise(id: _id(t == ExType.wordOrder ? 'wo' : 'bs'), type: t, skill: Skill.writing, ctx: AnsCtx.written, item: s, prompt: s.meaning, pieces: pieces, answerOrder: order, pattern: l.id, lessonId: l.id);
      case ExType.spotError:
        if (l.errors.isEmpty) return null;
        final e = rnd.pick(l.errors);
        final wrong = (e['wrong'] as Map)['t'] as String, right = (e['right'] as Map)['t'] as String;
        final o = rnd.shuffled([right, wrong]);
        return Exercise(id: _id('se'), type: t, skill: Skill.grammar, ctx: AnsCtx.read, item: null, options: o, answer: o.indexOf(right), explain: e['why'] as String?, pattern: l.id, lessonId: l.id);
      case ExType.typeReading:
        final cand = words.where((w) => w.text.length <= 12).toList();
        if (cand.isEmpty) return null;
        final w = it ?? rnd.pick<CItem>(cand);
        return Exercise(id: _id('tr'), type: t, skill: Skill.writing, ctx: AnsCtx.written, item: w, promptItem: w, expected: pack.ja ? (w.kana ?? w.text) : w.text, lessonId: l.id);
      case ExType.speak:
        final pool = [...words, ...sents];
        final w = it ?? rnd.pick<CItem>(pool);
        return Exercise(id: _id('sp'), type: t, skill: Skill.speaking, ctx: AnsCtx.spoken, item: w, promptItem: w, expected: pack.ja ? (w.kana ?? w.text) : w.text, lessonId: l.id);
      case ExType.dialogueReply:
        final d = l.dialogue;
        if (d.length < 2) return null;
        final i = rnd.r.nextInt(d.length - 1);
        final right = d[i + 1]['t'] as String;
        final pool = <String>{for (final x in pack.lessonsFor(maxAge)) for (final y in x.dialogue) y['t'] as String};
        final (o, a) = optionsWith(right, pool, rnd, n: 3);
        return Exercise(id: _id('dr'), type: t, skill: Skill.listening, ctx: AnsCtx.read, item: null, prompt: d[i]['t'] as String, explain: d[i]['m'] as String?, options: o, answer: a, pattern: l.id, lessonId: l.id);
      case ExType.match:
        if (words.length < 4) return null;
        final ws = rnd.shuffled(words).take(4).toList();
        return Exercise(id: _id('mt'), type: t, skill: Skill.vocab, ctx: AnsCtx.read, item: null, pairs: [for (final w in ws) (w.text, w.meaning)], lessonId: l.id);
      case ExType.register:
        final ss = l.sens.where((s) => !s.slur && l.age <= maxAge).toList();
        if (ss.isEmpty) return null;
        final s = rnd.pick(ss);
        final levels = ['1', '2', '3', '4', '5'];
        return Exercise(id: _id('rg'), type: t, skill: Skill.vocab, ctx: AnsCtx.read, item: null, prompt: s.text, options: levels, answer: s.level - 1, explain: s.s('ok'), lessonId: l.id);
    }
  }

  static const _lessonPlan = [
    ExType.picture, ExType.pickMeaning, ExType.listenWord, ExType.pickWord, ExType.match, ExType.translateFrom,
    ExType.fillBlank, ExType.wordOrder, ExType.listenMeaning, ExType.translateTo, ExType.spotError, ExType.typeReading,
    ExType.dialogueReply, ExType.buildSentence, ExType.speak, ExType.register,
  ];
  static const _quizPlan = [
    ExType.listenWord, ExType.translateTo, ExType.fillBlank, ExType.buildSentence, ExType.spotError, ExType.listenMeaning,
    ExType.pickWord, ExType.typeReading,
  ];

  /// Practice for one lesson: every type the lesson's content allows, in a varied order, each word met.
  List<Exercise> practice(CLesson l, {bool speech = true}) {
    final out = <Exercise>[];
    for (final t in _lessonPlan) {
      if (t == ExType.speak && !speech) continue;
      final e = make(t, l);
      if (e != null) out.add(e);
    }
    // words not met yet get one more question each
    final met = {for (final e in out) e.item?.id};
    for (final w in l.words.where((w) => !met.contains(w.id))) {
      final e = make(rnd.pick(const [ExType.pickMeaning, ExType.pickWord, ExType.listenWord]), l, it: w);
      if (e != null) out.add(e);
    }
    return out;
  }

  /// End-of-lesson quiz: harder types, new random items.
  List<Exercise> quiz(CLesson l) => [for (final t in _quizPlan) ?make(t, l)];

  /// A level exam (or the final exam with all levels): [n] questions spread over the lessons the age allows.
  List<Exercise> exam(List<CLesson> lessons, {int n = 30}) {
    final ls = lessons.where((l) => l.age <= maxAge).toList();
    if (ls.isEmpty) return const [];
    final out = <Exercise>[];
    var guard = 0;
    while (out.length < n && guard++ < n * 6) {
      final l = ls[rnd.r.nextInt(ls.length)];
      final e = make(rnd.pick(_quizPlan), l);
      if (e != null) out.add(e);
    }
    return out;
  }

  /// Placement: a few questions from the start, middle and end of each level, easiest level first.
  List<Exercise> placement({int perLevel = 6}) {
    final out = <Exercise>[];
    for (final lv in pack.levels) {
      final ls = lv.lessons.where((l) => l.age == 0).toList();
      if (ls.isEmpty) continue;
      for (var k = 0; k < perLevel; k++) {
        final l = ls[(k * ls.length / perLevel).floor().clamp(0, ls.length - 1)];
        final e = make(const [ExType.pickMeaning, ExType.translateFrom, ExType.fillBlank, ExType.listenWord, ExType.translateTo, ExType.spotError][k % 6], l) ?? make(ExType.pickMeaning, l);
        if (e != null) out.add(e);
      }
    }
    return out;
  }
}

/// Placement result: the level index to start at — the first level where fewer than 4 of its 6 answers were right.
int placementLevel(List<(Exercise, bool)> answers, CoursePack pack) {
  for (final lv in pack.levels) {
    final mine = answers.where((a) => a.$1.lessonId != null && pack.lesson(a.$1.lessonId!)?.level.id == lv.id).toList();
    if (mine.isEmpty) continue;
    final ok = mine.where((a) => a.$2).length;
    if (ok < (mine.length * 2 / 3).ceil()) return lv.index;
  }
  return pack.levels.length - 1;
}
