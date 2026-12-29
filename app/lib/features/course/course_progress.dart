// Course progress rules (both sides, same rules):
//  • lessons open IN ORDER: the first lesson the age group may see is open; each next lesson opens when the one before
//    it is passed (its exam ≥ [kPassMark]). Passed lessons stay open. A placement result opens every lesson of the
//    levels below the placed level and the first lesson of that level (nothing is marked as passed by it).
//  • each lesson has stages: learn (آموزش / 学ぶ) → practice rounds 1..[ExerciseBuilder.practiceRounds]
//    (تمرین / 練習) → exam (امتحان / テスト). The exam opens after the last practice round; it can be retried.
//  • a level exam opens when every lesson of that level (for the age group) is passed; pass mark [kPassMark].
// Progress is saved on the device only (course_store.dart, table lesson_stage + lesson_done + exam).
import 'course_exercises.dart';
import 'course_model.dart';

/// Pass mark for a lesson exam and a level exam.
const double kPassMark = 0.7;

/// Lesson stage numbers: 0 = not started, 1 = learning read, 2..(1+rounds) = practice round done, then exam.
abstract final class LessonStage {
  static const int none = 0;
  static const int learned = 1;
  static int afterRound(int round) => 1 + round;
  static int get practiced => afterRound(ExerciseBuilder.practiceRounds);

  /// Practice round [round] (1-based) may start.
  static bool roundOpen(int stage, int round) => stage >= afterRound(round - 1);

  /// The exam may start.
  static bool examOpen(int stage, {required bool passed}) => passed || stage >= practiced;
}

/// Ids of the lessons that are open (see header). [visible] = the age group's lessons in course order.
Set<String> unlockedLessons(List<CLesson> visible, Map<String, double> passed, {int? placementLevel}) {
  final open = <String>{};
  for (var i = 0; i < visible.length; i++) {
    final l = visible[i];
    final firstOfLevel = i == 0 || visible[i - 1].level.id != l.level.id;
    if (i == 0 ||
        passed.containsKey(l.id) ||
        passed.containsKey(visible[i - 1].id) ||
        (placementLevel != null && (l.level.index < placementLevel || (l.level.index == placementLevel && firstOfLevel)))) {
      open.add(l.id);
    }
  }
  return open;
}

/// The next lesson to study: the first open lesson not passed yet.
CLesson? nextLesson(List<CLesson> visible, Map<String, double> passed, {int? placementLevel}) {
  final open = unlockedLessons(visible, passed, placementLevel: placementLevel);
  for (final l in visible) {
    if (open.contains(l.id) && !passed.containsKey(l.id)) return l;
  }
  return null;
}

/// A level exam is open when every lesson of the level the age group sees is passed.
bool levelExamOpen(CLevel level, int maxAge, Map<String, double> passed) {
  final ls = level.lessons.where((l) => l.age <= maxAge).toList();
  return ls.isNotEmpty && ls.every((l) => passed.containsKey(l.id));
}

/// More examples for a lesson's words, taken from the app's other SOURCED content (never written for the course):
///  • Japanese course: reviewed example sentences of the JLPT grammar list (assets/content/grammar.json, examples with
///    rv = ok), matched when one of their tokens IS the lesson word (no substring guessing);
///  • Persian course: the Tehrani phrasebook (assets/content/fa_phrases.json, Wikivoyage/Wiktionary sourced),
///    matched when one of its words IS the lesson word.
/// Each example keeps its own reading (romaji / Latin) and meaning as recorded there; up to [perWord] per word and
/// [max] per lesson; the lesson's own sentences are not repeated.
class MoreExample {
  const MoreExample({required this.word, required this.text, required this.latin, required this.meaning, required this.source, this.tokens = const []});
  final String word, text, latin, meaning, source;
  final List<dynamic> tokens;
}

class ExamplePool {
  ExamplePool(this.entries);
  final List<MoreExample> entries;

  /// Japanese: grammar.json → examples with tokens.
  factory ExamplePool.fromGrammar(Map<String, dynamic> g) => ExamplePool([
        for (final p in (g['points'] as List? ?? const []))
          for (final e in ((p as Map)['examples'] as List? ?? const []))
            if ((e as Map)['rv'] == 'ok' && (e['ja'] ?? '').toString().isNotEmpty && (e['fa'] ?? '').toString().isNotEmpty)
              MoreExample(word: '', text: e['ja'] as String, latin: (e['romaji'] ?? '') as String, meaning: e['fa'] as String, source: 'JLPT ${p['level'] ?? ''} · ${p['pattern'] ?? ''}', tokens: e['tok'] as List? ?? const []),
      ]);

  /// Persian: fa_phrases.json → scene items (fa, latin, ja).
  factory ExamplePool.fromPhrases(Map<String, dynamic> f) => ExamplePool([
        for (final sc in (f['scenes'] as List? ?? const []))
          for (final it in ((sc as Map)['items'] as List? ?? const []))
            if ((it as Map)['fa'] != null && it['ja'] != null)
              MoreExample(word: '', text: it['fa'] as String, latin: (it['latin'] ?? '') as String, meaning: it['ja'] as String, source: 'Wikivoyage / Wiktionary（${sc['title'] ?? ''}）'),
      ]);

  /// The course's own sentences (all lessons; the lesson's own ones are skipped in [forLesson]).
  factory ExamplePool.fromCourse(CoursePack pack, {required int maxAge}) => ExamplePool([
        for (final l in pack.lessonsFor(maxAge))
          for (final s in l.sentences) MoreExample(word: '', text: s.text, latin: s.latin, meaning: s.meaning, source: pack.ja ? 'درس ${l.n}: ${l.title}' : 'レッスン ${l.n}：${l.title}', tokens: s.tokens),
      ]);

  /// Several pools in order (the first ones are preferred).
  factory ExamplePool.merge(List<ExamplePool> pools) => ExamplePool([for (final p in pools) ...p.entries]);

  static final RegExp _faPunct = RegExp(r'[.,!?؟،؛:«»()\[\]"…]');
  static String _faNorm(String s) => s.replaceAll('\u064A', '\u06CC').replaceAll('\u0643', '\u06A9').replaceAll(_faPunct, '').trim();

  static List<String> _faWords(String s) => _faNorm(s).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  static bool _hasWord(MoreExample e, String word, bool ja) {
    if (ja) {
      return e.tokens.any((t) => t is List && t.isNotEmpty && t[0] == word);
    }
    if (e.tokens.isNotEmpty && e.tokens.first is String) return e.tokens.any((t) => _faNorm('$t') == _faNorm(word));
    final w = _faNorm(word);
    if (w.contains(' ')) return _faNorm(e.text).contains(w); // a multi-word item: as a whole phrase
    return _faWords(e.text).contains(w);
  }

  List<MoreExample> forLesson(CLesson l, {required bool ja, int perWord = 2, int max = 8}) {
    final own = {for (final s in l.sentences) s.text};
    final out = <MoreExample>[];
    final used = <String>{};
    for (final w in l.words) {
      if (out.length >= max) break;
      var n = 0;
      for (final e in entries) {
        if (n >= perWord || out.length >= max) break;
        if (own.contains(e.text) || used.contains(e.text)) continue;
        if (!_hasWord(e, w.text, ja)) continue;
        used.add(e.text);
        out.add(MoreExample(word: w.text, text: e.text, latin: e.latin, meaning: e.meaning, source: e.source, tokens: e.tokens));
        n++;
      }
    }
    return out;
  }
}

/// The lesson's own sentences that use [w] (an example for each new word, from the lesson itself).
List<CItem> sentencesUsing(CLesson l, CItem w) => [
      for (final s in l.sentences)
        if (s.tokens.isNotEmpty && s.tokens.first is List ? s.tokens.any((t) => (t as List)[0] == w.text) : s.text.contains(w.text)) s,
    ];
