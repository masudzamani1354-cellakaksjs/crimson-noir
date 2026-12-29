// Station (lesson) states on the metro map, both sides, same rules (pure, unit-tested):
//   locked       قفل / 🔒       — the lesson before it is not passed yet (course_progress.dart opens lessons in order)
//   open         باز / 開《ひら》いている — may start; nothing done yet
//   inProgress   در حال انجام / とちゅう — learning read, a practice round done, or a round stopped midway (checkpoint)
//   needsReview  نیاز به مرور / 復習《ふくしゅう》 — passed, but some of its items are due again or have open mistakes
//   done         تمام / 合格《ごうかく》 — exam passed (≥ 70 %)
//   mastered     استاد / マスター — exam ≥ 90 %, the real task done, and nothing waiting for review
enum StationState { locked, open, inProgress, needsReview, done, mastered }

StationState stationState({
  required bool open,
  required int stage,
  required bool hasCheckpoint,
  required double? best,
  int dueItems = 0,
  int openMistakes = 0,
  bool realTaskDone = false,
}) {
  if (!open) return StationState.locked;
  if (best == null) return stage > 0 || hasCheckpoint ? StationState.inProgress : StationState.open;
  if (dueItems > 0 || openMistakes > 0) return StationState.needsReview;
  if (best >= 0.9 && realTaskDone) return StationState.mastered;
  return StationState.done;
}

String stationLabel(StationState s, {required bool fa}) => switch (s) {
      StationState.locked => fa ? 'قفل' : 'まだ閉《し》まっている',
      StationState.open => fa ? 'باز' : '開《ひら》いている',
      StationState.inProgress => fa ? 'در حال انجام' : 'とちゅう',
      StationState.needsReview => fa ? 'نیاز به مرور' : '復習《ふくしゅう》しよう',
      StationState.done => fa ? 'تمام' : '合格《ごうかく》',
      StationState.mastered => fa ? 'استاد' : 'マスター',
    };

/// Two-letter / number station code: Persian side «N5-03» style (letter line + number), Japanese side «1-03»
/// (numbered lines). Codes are the app's own; no official sign or logo is copied.
String stationCode({required bool tokyoStyle, required int lineIndex, required String lineId, required int stationNo}) {
  final n = stationNo.toString().padLeft(2, '0');
  return tokyoStyle ? '$lineId-$n' : '${lineIndex + 1}-$n';
}
