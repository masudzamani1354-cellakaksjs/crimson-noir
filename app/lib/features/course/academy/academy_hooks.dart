// What happens in the Academy after every answer in the exercise player (course_practice.dart):
//   • the item's two-box memory moves (said aloud → «can use when speaking», otherwise «knows in exercises»);
//   • a wrong answer goes into the error notebook with its reason; a right one counts toward fixing it;
//   • points, only for real learning: the first right answer per item + type + day, a fixed mistake, a due review.
// Skipped questions (e.g. "I can't speak right now") and the placement test change nothing here.
import '../../../core/mode/app_side.dart';
import '../course_exercises.dart';
import '../course_model.dart';
import 'academy_rules.dart';
import 'academy_store.dart';
import 'feedback.dart';

abstract final class AcademyHooks {
  static String _day(AcademyStore s) => AcademyStore.dayKey(s.clock());

  /// Returns the points added by this answer (shown as «+n» next to the feedback).
  static int onAnswer(AppSide side, CoursePack pack, Exercise e, bool ok, {int ms = 0, String mode = 'lesson', String? picked, bool skipped = false}) {
    final st = AcademyStore.instanceOrNull;
    if (st == null || skipped || mode == 'placement') return 0;
    final it = e.item;
    final key = e.logKey;
    if (it != null) st.remember(side, it.id, lesson: it.lesson.id, correct: ok, speaking: kSpeakingTypes.contains(e.type), ms: ms);
    if (!ok) {
      final f = feedbackFor(e, ok: false, picked: picked, pack: pack);
      st.addMistake(side, item: key, lesson: e.lessonId, type: e.type.name, why: mistakeReason(e, f, fa: pack.ja), wrong: picked ?? '', right: e.rightText);
      return 0;
    }
    final day = _day(st);
    var pts = 0;
    final fixed = st.winItem(side, key);
    if (fixed > 0) pts += st.addXp(side, Xp.mistakeFixed * fixed, 'fix:$key:$day');
    pts += st.addXp(side, Xp.answer(e.type), 'ans:${e.type.name}:$key:$day');
    if (mode == 'review') pts += st.addXp(side, Xp.reviewDue, 'rev:$key:$day');
    return pts;
  }

  /// A lesson exam passed (once per lesson).
  static int lessonPassed(AppSide side, String lesson) => AcademyStore.instanceOrNull?.addXp(side, Xp.lessonPassed, 'lesson:$lesson') ?? 0;
}
