// Exercise generation for the course: made fresh from the lesson's words, sentences, spot-the-error items,
// dialogues and sensitive items each time, with a random seed, so answers cannot be memorised by position.
// Pure Dart (no Flutter), unit-tested. Every exercise names its item, skill, context and grammar pattern so the
// diagnosis (course_diagnosis.dart) can tell WHY something goes wrong, not only where.
import 'dart:math';

import 'academy/register_cues.dart';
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
  // ── Academy additions (academy-ux, 2026-12-29): all built from the lesson's own items, except [idiom] which takes
  // sourced entries of the side's کنایه / ضرب‌المثل packs (慣用句・ことわざ).
  dictation, // hear a line → type it
  shadowing, // listen while the words light up (karaoke), then say it at the same time / right after
  pronLab, // say a word or line in the pronunciation lab (on-device reference voice, sound/length/pitch)
  typeTranslation, // learner-language line → type it in the target language
  formalCasual, // polite / written or casual / spoken? (only lines that show it for certain: register_cues.dart)
  idiom, // a sourced idiom or proverb → its meaning
  listenOrder, // hear a line (no meaning shown) → put its pieces in order
  meaningCheck, // a line and a meaning: does it fit? yes / no
  spellWord, // put the letters (Persian) or kana (from the recorded reading) of a word in order
  dialogueOrder, // put 3–4 lines of the lesson's dialogue in order
  findError, // tap the wrong piece in a sentence (the lesson's recorded common mistakes)
}

/// Exercise types that are about SAYING / USING the language (they fill the «can use when speaking» memory box).
const Set<ExType> kSpeakingTypes = {ExType.speak, ExType.shadowing, ExType.pronLab};

/// A sourced idiom / proverb for the [ExType.idiom] exercise: text, reading (romaji / Finglish when recorded),
/// meaning in the learner's language as the pack records it, and the pack's source line.
class IdiomQ {
  const IdiomQ({required this.id, required this.text, this.latin = '', required this.meaning, required this.source});
  final String id, text, latin, meaning, source;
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
    this.accepted = const [],
    this.idiom,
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

  /// Every answer that counts as right for typed / built answers (shown after answering as «other right answers»).
  final List<String> accepted;

  /// [ExType.idiom]: the entry asked about.
  final IdiomQ? idiom;

  /// The item key logged for the diagnosis and the error notebook: the item's id, or a stable key for questions that
  /// are not about one item (so a mistake can be recognised when the same question comes back), else the session id.
  String get logKey =>
      item?.id ??
      switch (type) {
        ExType.idiom when idiom != null => 'idiom:${idiom!.id}',
        ExType.findError => 'err:$lessonId:$expected',
        ExType.spotError when options.isNotEmpty => 'err:$lessonId:${options[answer]}',
        ExType.dialogueReply => 'dlg:$lessonId:$prompt',
        ExType.dialogueOrder => 'dlgo:$lessonId:${[for (final i in answerOrder) pieces[i]].join('|')}',
        ExType.register => 'sens:$lessonId:$prompt',
        _ => id,
      };

  /// The right answer as target-language text (or the meaning, for meaning questions), for the error notebook.
  String get rightText => switch (type) {
        ExType.wordOrder || ExType.buildSentence || ExType.listenOrder || ExType.spellWord => item?.text ?? [for (final i in answerOrder) pieces[i]].join(' '),
        ExType.dialogueOrder => [for (final i in answerOrder) pieces[i]].join(' / '),
        ExType.typeReading || ExType.dictation || ExType.typeTranslation || ExType.speak || ExType.shadowing || ExType.pronLab || ExType.findError => expected.isNotEmpty ? expected : item?.text ?? '',
        ExType.match => [for (final p in pairs) '${p.$1} = ${p.$2}'].join('، '),
        _ => options.isNotEmpty ? options[answer] : item?.text ?? '',
      };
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
  ExerciseBuilder(this.pack, {required this.seed, required this.maxAge, this.mode = 'lesson', this.idioms = const []}) : rnd = ExRandom(seed);
  final CoursePack pack;

  /// Sourced idioms / proverbs of the side (see [IdiomQ]); empty = no idiom questions.
  final List<IdiomQ> idioms;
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
        final (o, a) = optionsWith(w.text, _wordPool(l).where((x) => x.meaning != w.meaning).map((x) => x.text), rnd);
        return Exercise(id: _id('pw'), type: t, skill: Skill.vocab, ctx: AnsCtx.read, item: w, prompt: w.meaning, options: o, answer: a, lessonId: l.id);
      case ExType.picture:
        final pics = words.where((w) => w.image != null).toList();
        if (pics.isEmpty) return null;
        final w = it != null && it.image != null ? it : rnd.pick(pics);
        final (o, a) = optionsWith(w.text, _wordPool(l).where((x) => x.meaning != w.meaning).map((x) => x.text), rnd);
        return Exercise(id: _id('pic'), type: t, skill: Skill.vocab, ctx: AnsCtx.read, item: w, promptItem: w, options: o, answer: a, lessonId: l.id);
      case ExType.listenWord:
        final w = it ?? rnd.pick<CItem>(words);
        final (o, a) = optionsWith(w.text, _wordPool(l).where((x) => x.meaning != w.meaning).map((x) => x.text), rnd);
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
        final (o, a) = optionsWith(s.text, _sentPool(l).where((x) => x.meaning != s.meaning).map((x) => x.text), rnd);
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
      case ExType.dictation:
        final pool = sents.isNotEmpty ? sents : words;
        if (pool.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(pool);
        return Exercise(id: _id('dc'), type: t, skill: Skill.listening, ctx: AnsCtx.heard, item: s, promptItem: s, expected: s.text, accepted: acceptedForms(s), pattern: s.isWord ? null : l.id, lessonId: l.id);
      case ExType.shadowing:
        final pool = sents.isNotEmpty ? sents : words;
        if (pool.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(pool);
        return Exercise(id: _id('sh'), type: t, skill: Skill.speaking, ctx: AnsCtx.spoken, item: s, promptItem: s, expected: pack.ja ? (s.kana ?? s.text) : s.text, lessonId: l.id);
      case ExType.pronLab:
        final pool = [...words, ...sents];
        if (pool.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(pool);
        return Exercise(id: _id('pl'), type: t, skill: Skill.speaking, ctx: AnsCtx.spoken, item: s, promptItem: s, expected: s.text, lessonId: l.id);
      case ExType.typeTranslation:
        if (sents.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(sents);
        final same = [for (final x in _sentPool(l)) if (x.id != s.id && x.meaning == s.meaning) x.text];
        return Exercise(id: _id('ty'), type: t, skill: Skill.writing, ctx: AnsCtx.written, item: s, prompt: s.meaning, promptItem: s, expected: s.text, accepted: [...acceptedForms(s), ...same], pattern: l.id, lessonId: l.id);
      case ExType.formalCasual:
        final cand = <(CItem, RegisterCue)>[for (final x in (it != null ? [it] : [...sents, ...words])) if (registerOf(x) case final c?) (x, c)];
        if (cand.isEmpty) return null;
        final (s, cue) = rnd.pick(cand);
        return Exercise(id: _id('fc'), type: t, skill: Skill.vocab, ctx: AnsCtx.read, item: s, promptItem: s, options: const ['polite', 'casual'], answer: cue.register == Register.polite ? 0 : 1,
            explain: pack.ja ? cue.basisFa : cue.basisJa, lessonId: l.id);
      case ExType.idiom:
        if (idioms.length < 4) return null;
        final mine = idioms.where((q) => words.any((w) => w.text.length >= 2 && q.text.contains(w.text))).toList();
        final q = mine.isNotEmpty ? rnd.pick(mine) : rnd.pick(idioms);
        final (o, a) = optionsWith(q.meaning, idioms.map((x) => x.meaning), rnd);
        return Exercise(id: _id('id'), type: t, skill: Skill.vocab, ctx: AnsCtx.read, item: null, idiom: q, prompt: q.text, expected: q.latin, options: o, answer: a, explain: q.source, lessonId: l.id);
      case ExType.listenOrder:
        if (sents.isEmpty) return null;
        final s = it ?? rnd.pick<CItem>(sents);
        final ch = s.chunks();
        if (ch.length < 3) return null;
        final pieces = rnd.shuffled(ch);
        return Exercise(id: _id('lo'), type: t, skill: Skill.listening, ctx: AnsCtx.heard, item: s, promptItem: s, pieces: pieces, answerOrder: _orderOf(ch, pieces), pattern: l.id, lessonId: l.id);
      case ExType.meaningCheck:
        final pool = [...words, ...sents];
        if (pool.length < 2) return null;
        final s = it ?? rnd.pick<CItem>(pool);
        final others = [for (final x in (s.isWord ? _wordPool(l) : _sentPool(l))) if (x.meaning != s.meaning && x.meaning.trim().isNotEmpty) x.meaning];
        final fits = others.isEmpty || rnd.r.nextBool();
        final shown = fits ? s.meaning : rnd.pick(others);
        return Exercise(id: _id('mc'), type: t, skill: Skill.reading, ctx: AnsCtx.read, item: s, promptItem: s, prompt: shown, options: const ['yes', 'no'], answer: fits ? 0 : 1, lessonId: l.id);
      case ExType.spellWord:
        final cand = [for (final w in words) if (_letters(w).length >= 2 && _letters(w).length <= 8) w];
        if (cand.isEmpty) return null;
        final w = it != null && cand.contains(it) ? it : rnd.pick(cand);
        final letters = _letters(w);
        final pieces = rnd.shuffled(letters);
        return Exercise(id: _id('sw'), type: t, skill: Skill.writing, ctx: AnsCtx.written, item: w, promptItem: w, prompt: w.meaning, pieces: pieces, answerOrder: _orderOf(letters, pieces), expected: letters.join(), lessonId: l.id);
      case ExType.dialogueOrder:
        final d = l.dialogue;
        if (d.length < 3) return null;
        final n = d.length >= 4 ? 4 : 3;
        final start = d.length == n ? 0 : rnd.r.nextInt(d.length - n + 1);
        final lines = [for (final x in d.sublist(start, start + n)) x['t'] as String];
        if (lines.toSet().length != lines.length) return null;
        final pieces = rnd.shuffled(lines);
        return Exercise(id: _id('do'), type: t, skill: Skill.listening, ctx: AnsCtx.read, item: null, pieces: pieces, answerOrder: _orderOf(lines, pieces), prompt: d[start]['m'] as String? ?? '', pattern: l.id, lessonId: l.id);
      case ExType.findError:
        final subs = <(List<String>, int, Map<String, dynamic>)>[];
        for (final e in l.errors) {
          final w = _tokTexts((e['wrong'] as Map)['tok']), r = _tokTexts((e['right'] as Map)['tok']);
          if (w.length != r.length || w.length < 2) continue;
          final diff = [for (var i = 0; i < w.length; i++) if (w[i] != r[i]) i];
          if (diff.length == 1 && w.where((x) => x == w[diff.single]).length == 1 && w.toSet().length == w.length) subs.add((w, diff.single, e));
        }
        if (subs.isEmpty) return null;
        final (w, bad, e) = rnd.pick(subs);
        return Exercise(id: _id('fe'), type: t, skill: Skill.grammar, ctx: AnsCtx.read, item: null, options: w, answer: bad, expected: (e['right'] as Map)['t'] as String, explain: e['why'] as String?, pattern: l.id, lessonId: l.id);
    }
  }

  List<int> _orderOf(List<String> right, List<String> pieces) {
    final used = <int>{};
    return [
      for (final c in right)
        () {
          final i = List.generate(pieces.length, (k) => k).firstWhere((k) => pieces[k] == c && !used.contains(k));
          used.add(i);
          return i;
        }(),
    ];
  }

  static List<String> _tokTexts(Object? tok) => [
        for (final t in (tok as List? ?? const []))
          if (t is List) '${t[0]}' else '$t',
      ].where((x) => !RegExp(r'^[。、！？「」…〜.,!?]+$').hasMatch(x)).toList();

  /// Pieces of a word to spell: Japanese = the kana of the recorded reading (small kana stay with the one before);
  /// Persian = its letters (no spaces / ZWNJ).
  List<String> _letters(CItem w) {
    if (pack.ja) {
      final k = w.kana;
      if (k == null || k.isEmpty || RegExp(r'[^\u3040-\u30FFー]').hasMatch(k)) return const [];
      final out = <String>[];
      for (final ch in k.split('')) {
        if (out.isNotEmpty && 'ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ'.contains(ch)) {
          out[out.length - 1] += ch;
        } else {
          out.add(ch);
        }
      }
      return out;
    }
    if (w.text.contains(' ')) return const [];
    return [for (final r in w.text.runes) if (r != 0x200C && r != 0x200D && r != 0x20) String.fromCharCode(r)];
  }

  static const _lessonPlan = [
    ExType.picture, ExType.pickMeaning, ExType.listenWord, ExType.pickWord, ExType.match, ExType.translateFrom,
    ExType.fillBlank, ExType.wordOrder, ExType.listenMeaning, ExType.translateTo, ExType.spotError, ExType.typeReading,
    ExType.dialogueReply, ExType.buildSentence, ExType.speak, ExType.register,
  ];
  static const _quizPlan = [
    ExType.listenWord, ExType.translateTo, ExType.fillBlank, ExType.buildSentence, ExType.spotError, ExType.listenMeaning,
    ExType.pickWord, ExType.typeReading, ExType.findError, ExType.dictation,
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

  /// Number of practice rounds before a lesson's exam (stage plan: learn → rounds 1..3 → exam).
  static const int practiceRounds = 3;

  /// Practice round [round] (1-based) of a lesson, every question built only from the lesson's own items:
  ///  1 «واژه‌ها / 言葉» — each word met once with a recognition type (meaning, picture, listening), plus matching;
  ///  2 «جمله‌ها / 文» — each sentence twice with two different sentence types;
  ///  3 «ساختن و گفتن / 作る・話す» — spot the mistake, type readings, dialogue, build, speak, politeness level.
  List<Exercise> practiceRound(CLesson l, int round, {bool speech = true}) {
    final out = <Exercise>[];
    final seen = <String>{};
    void add(Exercise? e) {
      if (e == null) return;
      final k = '${e.type.name}:${e.item?.id ?? e.id}';
      if (seen.add(k)) out.add(e);
    }

    switch (round) {
      case 1:
        const types = [ExType.pickMeaning, ExType.picture, ExType.listenWord, ExType.pickWord];
        for (final (i, w) in l.words.indexed) {
          final t = types[i % types.length];
          add(t == ExType.picture && w.image == null ? make(ExType.pickMeaning, l, it: w) : make(t, l, it: w));
        }
        add(make(ExType.match, l));
        // new types: spell one word from its letters / kana, check one meaning
        if (l.words.isNotEmpty) add(make(ExType.spellWord, l, it: l.words.last));
        if (l.words.length > 1) add(make(ExType.meaningCheck, l, it: l.words.first));
      case 2:
        const types = [ExType.translateFrom, ExType.fillBlank, ExType.wordOrder, ExType.listenMeaning, ExType.translateTo];
        for (final (i, sn) in l.sentences.indexed) {
          add(make(types[(2 * i) % types.length], l, it: sn));
          add(make(types[(2 * i + 1) % types.length], l, it: sn));
        }
        // new types, one sentence each: hear and order, hear and write, does the meaning fit, write the translation
        if (l.sentences.isNotEmpty) {
          add(make(ExType.listenOrder, l, it: l.sentences.first));
          add(make(ExType.dictation, l, it: l.sentences.last));
          add(make(ExType.meaningCheck, l, it: l.sentences[l.sentences.length ~/ 2]));
          add(make(ExType.typeTranslation, l, it: l.sentences.first));
        }
      default:
        add(make(ExType.spotError, l));
        final readable = l.words.take(3).toList();
        for (final w in readable) {
          add(make(ExType.typeReading, l, it: w));
        }
        add(make(ExType.dialogueReply, l));
        add(make(ExType.buildSentence, l));
        if (speech) add(make(ExType.speak, l));
        add(make(ExType.register, l));
        if (l.sentences.isNotEmpty) add(make(ExType.translateTo, l, it: l.sentences.last));
        // new types: tap the wrong piece, polite or casual, dialogue order, an idiom, listen-and-repeat, the lab
        add(make(ExType.findError, l));
        add(make(ExType.formalCasual, l));
        add(make(ExType.dialogueOrder, l));
        add(make(ExType.idiom, l));
        if (speech) {
          add(make(ExType.shadowing, l));
          add(make(ExType.pronLab, l, it: l.words.isNotEmpty ? l.words.first : null));
        }
    }
    return out;
  }

  /// A lesson's exam: the quiz types plus one question per word not asked yet, at least [min] questions where the
  /// lesson has enough content; pass mark [kPassMark].
  List<Exercise> lessonExam(CLesson l, {int min = 12}) {
    final out = <Exercise>[];
    final seen = <String>{};
    void add(Exercise? e) {
      if (e == null) return;
      if (seen.add('${e.type.name}:${e.item?.id ?? e.id}')) out.add(e);
    }

    for (final t in _quizPlan) {
      add(make(t, l));
    }
    final asked = {for (final e in out) e.item?.id};
    for (final w in l.words.where((w) => !asked.contains(w.id))) {
      add(make(rnd.pick(const [ExType.pickMeaning, ExType.pickWord, ExType.listenWord]), l, it: w));
    }
    var guard = 0;
    while (out.length < min && guard++ < 40) {
      if (guard.isEven && l.sentences.isNotEmpty) {
        add(make(rnd.pick(const [ExType.translateFrom, ExType.translateTo, ExType.fillBlank, ExType.listenMeaning, ExType.wordOrder]), l, it: rnd.pick(l.sentences)));
      } else {
        add(make(rnd.pick(const [ExType.pickMeaning, ExType.pickWord, ExType.listenWord, ExType.typeReading]), l, it: rnd.pick(l.words)));
      }
    }
    return out;
  }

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

/// Typed forms that count as right for an item: the text itself, its kana (Japanese) and its Latin reading.
List<String> acceptedForms(CItem s) => [s.text, if ((s.kana ?? '').isNotEmpty && s.kana != s.text) s.kana!, if (s.latin.isNotEmpty) s.latin];
