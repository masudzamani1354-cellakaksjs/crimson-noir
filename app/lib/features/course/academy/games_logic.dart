// Game rules, pure Dart (unit-tested). Every game uses only what the learner has met (passed lessons, or the first
// open lessons at the very start) and sourced packs; nothing is written for the games.
//   escape room        — 4 locked doors, each opened by answering its questions right (words → sentences → building →
//                        writing); a wrong answer brings a new question for that door, never a game over
//   grammar detective  — cases from the lessons' recorded common mistakes: find the wrong sentence among suspects,
//                        then the rule (the lesson's own «why») is revealed
//   memory battle      — 6 word / meaning pairs face down; beat your own fewest moves
//   branching story    — the app's dialogues (Persian side: dialogues.json; Japanese side: the Tehran phrasebook
//                        dialogues); you speak for one person; a wrong line branches into a misunderstanding with the
//                        meaning explained, then the story goes on
//   teach the AI       — explain a lesson point to the app's AI playing a learner (or compare with the lesson offline)
//   daily quest        — 5 minutes from words YOU saved in the translator / media / dictionary (flashcards with a
//                        source other than the course), topped up with lesson words when fewer than 4 are saved
import 'dart:math';

import '../course_exercises.dart';
import '../course_model.dart';

/// Lessons the games may use: the passed ones (age allowed), else the first two the learner can open.
List<CLesson> learnedLessons(CoursePack pack, Map<String, double> passed, {required int maxAge}) {
  final visible = pack.lessonsFor(maxAge);
  final done = [for (final l in visible) if (passed.containsKey(l.id)) l];
  if (done.isNotEmpty) return done;
  return visible.take(2).toList();
}

// ── escape room
const List<List<ExType>> kEscapeDoors = [
  [ExType.pickMeaning, ExType.listenWord, ExType.pickWord],
  [ExType.translateFrom, ExType.fillBlank, ExType.meaningCheck],
  [ExType.wordOrder, ExType.findError, ExType.spotError, ExType.buildSentence],
  [ExType.typeTranslation, ExType.dictation, ExType.spellWord],
];

/// Questions for door [door] (0-based): one per type that the learned lessons can make, at least 2.
List<Exercise> escapeDoor(CoursePack pack, List<CLesson> lessons, int door, {required int seed, required int maxAge}) {
  final b = ExerciseBuilder(pack, seed: seed, maxAge: maxAge, mode: 'game');
  final r = Random(seed);
  final out = <Exercise>[];
  for (final t in kEscapeDoors[door]) {
    for (var k = 0; k < 6; k++) {
      final e = b.make(t, lessons[r.nextInt(lessons.length)]);
      if (e != null) {
        out.add(e);
        break;
      }
    }
  }
  if (out.length < 2) {
    for (var k = 0; k < 8 && out.length < 2; k++) {
      final e = b.make(ExType.pickMeaning, lessons[r.nextInt(lessons.length)]);
      if (e != null) out.add(e);
    }
  }
  return out;
}

// ── grammar detective
class DetectiveCase {
  const DetectiveCase({required this.lesson, required this.suspects, required this.culprit, required this.right, required this.why, required this.clue});
  final CLesson lesson;

  /// Sentences shown (target language); one of them is wrong.
  final List<String> suspects;
  final int culprit;

  /// The corrected sentence and the lesson's reason.
  final String right, why;

  /// The lesson's grammar note title (a hint).
  final String clue;
}

List<DetectiveCase> detectiveCases(List<CLesson> lessons, {required int seed, int n = 5}) {
  final r = Random(seed);
  final all = <DetectiveCase>[];
  for (final l in lessons) {
    for (final e in l.errors) {
      final wrong = ((e['wrong'] as Map?)?['t'] as String?) ?? '';
      final right = ((e['right'] as Map?)?['t'] as String?) ?? '';
      if (wrong.isEmpty || right.isEmpty) continue;
      final others = [for (final s in l.sentences) if (s.text != right && s.text != wrong) s.text]..shuffle(r);
      final suspects = [wrong, ...others.take(2)]..shuffle(r);
      if (suspects.length < 2) continue;
      final clue = l.grammar.isEmpty ? '' : (l.grammar.first['title'] as String? ?? '');
      all.add(DetectiveCase(lesson: l, suspects: suspects, culprit: suspects.indexOf(wrong), right: right, why: e['why'] as String? ?? '', clue: clue));
    }
  }
  all.shuffle(r);
  return all.take(n).toList();
}

// ── memory battle
class MemoryCard {
  const MemoryCard(this.pair, this.text, this.isMeaning);
  final int pair;
  final String text;
  final bool isMeaning;
}

/// 2 × [pairs] cards (word and meaning), shuffled; words with the same meaning are not paired twice.
List<MemoryCard> memoryDeck(List<CLesson> lessons, {required int seed, int pairs = 6}) {
  final r = Random(seed);
  final words = [for (final l in lessons) ...l.words]..shuffle(r);
  final picked = <CItem>[];
  final meanings = <String>{}, texts = <String>{};
  for (final w in words) {
    if (picked.length >= pairs) break;
    if (w.meaning.trim().isEmpty || meanings.contains(w.meaning) || texts.contains(w.text)) continue;
    meanings.add(w.meaning);
    texts.add(w.text);
    picked.add(w);
  }
  final deck = <MemoryCard>[for (final (i, w) in picked.indexed) ...[MemoryCard(i, w.text, false), MemoryCard(i, w.meaning, true)]];
  return deck..shuffle(r);
}

// ── branching story
class StoryLine {
  const StoryLine({required this.speaker, required this.text, this.latin = '', required this.meaning, this.tokens = const [], this.clipId});
  final int speaker; // 0 or 1
  final String text, latin, meaning;
  final List<dynamic> tokens;
  final String? clipId;
}

class Story {
  const Story({required this.id, required this.title, required this.lines, this.roles = const ['', '']});
  final String id, title;
  final List<StoryLine> lines;
  final List<String> roles;
}

/// Persian side: dialogues.json (Japanese lines, Persian meaning). Categories by age: under 14 no romance / night
/// life / conflict; 14–17 no night life / conflict.
List<Story> storiesFromJa(Map<String, dynamic> j, {required int maxAge}) {
  final out = <Story>[];
  for (final d in (j['dialogues'] as List? ?? const [])) {
    final m = (d as Map).cast<String, dynamic>();
    final cat = m['cat'] as String? ?? '';
    if (maxAge < 18 && (cat == 'nightlife' || cat == 'conflict')) continue;
    if (maxAge < 14 && cat == 'romance') continue;
    final lines = <StoryLine>[
      for (final (i, x) in (m['lines'] as List? ?? const []).indexed)
        if (x is Map && (x['ja'] ?? '').toString().isNotEmpty)
          StoryLine(speaker: i.isEven ? 0 : 1, text: x['ja'] as String, latin: (x['romaji'] ?? '') as String, meaning: (x['fa'] ?? '') as String, tokens: x['tok'] as List? ?? const [], clipId: x['id'] as String?),
    ];
    if (lines.length >= 3) out.add(Story(id: m['id'] as String, title: m['title_fa'] as String? ?? '', lines: lines));
  }
  return out;
}

/// Japanese side: fa_phrases.json dialogues (Persian lines, Japanese meaning; speakers a / b with roles).
List<Story> storiesFromFa(Map<String, dynamic> j) {
  final out = <Story>[];
  for (final d in (j['dialogues'] as List? ?? const [])) {
    final m = (d as Map).cast<String, dynamic>();
    final cast = (m['cast'] as Map?)?.cast<String, dynamic>() ?? const {};
    final lines = <StoryLine>[
      for (final x in (m['lines'] as List? ?? const []))
        if (x is Map && (x['fa'] ?? '').toString().isNotEmpty) StoryLine(speaker: x['who'] == 'b' ? 1 : 0, text: x['fa'] as String, latin: (x['latin'] ?? '') as String, meaning: (x['ja'] ?? '') as String),
    ];
    if (lines.length >= 3) {
      out.add(Story(id: m['id'] as String, title: m['title'] as String? ?? '', lines: lines, roles: [((cast['a'] as Map?)?['role'] ?? '') as String, ((cast['b'] as Map?)?['role'] ?? '') as String]));
    }
  }
  return out;
}

/// The choices at line [i] (the learner's turn): the real line + up to 2 lines from OTHER stories, shuffled.
(List<StoryLine>, int) storyChoices(Story s, int i, List<Story> all, {required int seed}) {
  final r = Random(seed + i * 31);
  final pool = <StoryLine>[for (final o in all) if (o.id != s.id) ...o.lines.where((l) => l.text != s.lines[i].text)]..shuffle(r);
  final opts = [s.lines[i], ...pool.take(2)]..shuffle(r);
  return (opts, opts.indexOf(s.lines[i]));
}

// ── daily quest
class QuestWord {
  const QuestWord({required this.front, this.reading, this.latin, required this.meaning, this.cardId, this.saved = true});
  final String front, meaning;
  final String? reading, latin;

  /// Flashcard id when it is one of the learner's saved words (answers then count as its review).
  final int? cardId;
  final bool saved;
}

enum QuestKind { meaning, word, listen, reading }

class QuestQ {
  const QuestQ(this.kind, this.word, this.options, this.answer);
  final QuestKind kind;
  final QuestWord word;
  final List<String> options;
  final int answer;
}

/// About 5 minutes: up to [n] questions, saved words first (each met once, in turn: meaning → word → listen → reading
/// when a reading is recorded), lesson words only to reach 4 different words.
List<QuestQ> buildQuest(List<QuestWord> saved, List<QuestWord> lessonFill, {required int seed, int n = 10}) {
  final r = Random(seed);
  final words = <QuestWord>[];
  final seen = <String>{};
  for (final w in [...saved]..shuffle(r)) {
    if (w.meaning.trim().isEmpty || !seen.add(w.front)) continue;
    words.add(w);
  }
  for (final w in [...lessonFill]..shuffle(r)) {
    if (words.length >= 4) break;
    if (w.meaning.trim().isEmpty || !seen.add(w.front)) continue;
    words.add(w);
  }
  if (words.length < 2) return const [];
  final out = <QuestQ>[];
  var k = 0;
  while (out.length < n && k < n * 3) {
    final w = words[k % words.length];
    final kind = QuestKind.values[(k ~/ words.length + k) % QuestKind.values.length];
    k++;
    if (kind == QuestKind.reading && (w.reading ?? '').isEmpty) continue;
    final others = [for (final o in words) if (o.front != w.front) o]..shuffle(r);
    if (others.isEmpty) continue;
    final asMeaning = kind == QuestKind.meaning;
    final right = asMeaning ? w.meaning : (kind == QuestKind.reading ? w.reading! : w.front);
    final pool = [for (final o in others) asMeaning ? o.meaning : (kind == QuestKind.reading ? (o.reading ?? '') : o.front)].where((x) => x.isNotEmpty && x != right).toSet().take(3).toList();
    if (pool.isEmpty) continue;
    final opts = [right, ...pool]..shuffle(r);
    out.add(QuestQ(kind, w, opts, opts.indexOf(right)));
  }
  return out;
}
