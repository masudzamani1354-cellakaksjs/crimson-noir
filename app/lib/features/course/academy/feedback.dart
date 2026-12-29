// Feedback that is never only right / wrong (spec): after each answer the learner sees
//   • why — what the right answer means, and what the chosen one actually means when it was wrong;
//   • a more natural version — only when the pack itself has one (the corrected sentence of a recorded mistake,
//     the written-out Japanese for an answer typed in romaji, the whole sentence for a built one);
//   • other right answers — every typed form that counts (kana / romaji / Latin), and other lesson lines with the
//     same meaning.
// Built only from the pack (no AI, works offline). Text in the side's own language: Persian on the Persian side
// (pack.ja = learning Japanese), Japanese with furigana on the Japanese side.
import '../course_exercises.dart';
import '../course_model.dart';
import 'academy_rules.dart';

class FeedbackInfo {
  const FeedbackInfo({this.why = const [], this.natural, this.accepted = const []});

  /// Lines explaining the answer.
  final List<String> why;

  /// A more natural / complete version of the answer (target-language text), when the pack has one.
  final String? natural;

  /// Other answers that also count (target-language text).
  final List<String> accepted;

  bool get isEmpty => why.isEmpty && natural == null && accepted.isEmpty;
}

const _targetOptionTypes = {ExType.pickWord, ExType.picture, ExType.listenWord, ExType.translateTo, ExType.fillBlank, ExType.dialogueReply};
const _meaningOptionTypes = {ExType.pickMeaning, ExType.translateFrom, ExType.listenMeaning};

/// Index of the pack's items by text and by meaning (built once per pack).
class PackIndex {
  PackIndex(CoursePack pack) {
    for (final l in pack.lessons) {
      for (final it in l.items) {
        byText.putIfAbsent(it.text, () => it);
        byMeaning.putIfAbsent(it.meaning, () => []).add(it);
      }
    }
  }
  final Map<String, CItem> byText = {};
  final Map<String, List<CItem>> byMeaning = {};

  static final Map<CoursePack, PackIndex> _cache = {};
  static PackIndex of(CoursePack p) => _cache[p] ??= PackIndex(p);
}

/// Quoted, without the quoted line's own final full stop (the outer sentence adds its own).
String _q(String s, bool fa) {
  final t = s.trim().replaceFirst(RegExp(r'[.。．]$'), '');
  return fa ? '«$t»' : '「$t」';
}

FeedbackInfo feedbackFor(Exercise e, {required bool ok, String? picked, required CoursePack pack}) {
  final fa = pack.ja; // Persian-speaker side
  final idx = PackIndex.of(pack);
  final it = e.item;
  final why = <String>[];
  String? natural;
  final accepted = <String>[];

  String means(String text, String meaning) => fa ? '${_q(text, true)} یعنی ${_q(meaning, true)}.' : '${_q(text, false)}は${_q(meaning, false)}という意味《いみ》です。';

  if (_targetOptionTypes.contains(e.type) && e.options.isNotEmpty) {
    final right = e.options[e.answer];
    final ri = idx.byText[right];
    if (ri != null && e.type != ExType.fillBlank) why.add(means(right, ri.meaning));
    if (!ok && picked != null && picked != right) {
      final pi = idx.byText[picked];
      if (pi != null && e.type != ExType.fillBlank) why.add(fa ? 'گزینه‌ای که زدید: ${means(picked, pi.meaning)}' : 'えらんだ答《こた》え：${means(picked, pi.meaning)}');
    }
    if (e.type == ExType.fillBlank && it != null) natural = it.text;
    if (ri != null) {
      for (final o in idx.byMeaning[ri.meaning] ?? const <CItem>[]) {
        if (o.text != right && o.isWord == ri.isWord) accepted.add(o.text);
      }
    }
  } else if (_meaningOptionTypes.contains(e.type) && it != null) {
    why.add(means(it.text, it.meaning));
    if (!ok && picked != null && picked != it.meaning) {
      final other = idx.byMeaning[picked]?.first;
      if (other != null) {
        why.add(fa ? '${_q(picked, true)} معنی ${_q(other.text, true)} است، نه این.' : '${_q(picked, false)}は${_q(other.text, false)}の意味《いみ》です。');
      }
    }
  }

  switch (e.type) {
    case ExType.spotError:
    case ExType.findError:
      if ((e.explain ?? '').isNotEmpty) why.add(e.explain!);
      if (e.type == ExType.findError) {
        natural = e.expected;
        if (!ok && picked != null) why.add(fa ? 'تکه‌ی غلط: ${_q(e.options[e.answer], true)}' : 'まちがっているところ：${_q(e.options[e.answer], false)}');
      } else {
        natural = e.options[e.answer];
      }
    case ExType.formalCasual:
    case ExType.register:
      if ((e.explain ?? '').isNotEmpty) why.add(e.explain!);
      if (it != null) why.add(means(it.text, it.meaning));
    case ExType.idiom:
      final q = e.idiom;
      if (q != null) {
        why.add(means(q.text, q.meaning));
        why.add(fa ? 'منبع: ${q.source}' : '出典《しゅってん》：${q.source}');
      }
    case ExType.meaningCheck:
      if (it != null) {
        why.add(means(it.text, it.meaning));
        if (e.prompt != it.meaning) {
          final other = idx.byMeaning[e.prompt]?.first;
          if (other != null) why.add(fa ? '${_q(e.prompt, true)} معنی ${_q(other.text, true)} است.' : '${_q(e.prompt, false)}は${_q(other.text, false)}の意味《いみ》です。');
        }
      }
    case ExType.typeReading:
    case ExType.dictation:
    case ExType.typeTranslation:
      if (it != null) {
        why.add(means(it.text, it.meaning));
        for (final a in (e.accepted.isNotEmpty ? e.accepted : acceptedForms(it))) {
          if (!accepted.contains(a)) accepted.add(a);
        }
        // romaji typed for a Japanese answer: the natural way to write it is the Japanese text itself
        if (pack.ja && picked != null && RegExp(r'^[\x00-\x7Fāīūēō\s]+$').hasMatch(picked) && picked.trim().isNotEmpty) natural = it.text;
      }
    case ExType.wordOrder:
    case ExType.buildSentence:
    case ExType.listenOrder:
    case ExType.translateTo:
      if (it != null) {
        natural ??= e.type == ExType.translateTo ? null : it.text;
        if (e.type != ExType.translateTo) why.add(means(it.text, it.meaning));
      }
    case ExType.spellWord:
      if (it != null) {
        why.add(means(it.text, it.meaning));
        natural = it.text;
      }
    case ExType.dialogueOrder:
      if (e.pieces.isNotEmpty) natural = [for (final i in e.answerOrder) e.pieces[i]].join(fa ? '\n' : '\n');
    default:
      break;
  }
  accepted.remove(natural);
  return FeedbackInfo(why: why, natural: natural, accepted: accepted.toSet().toList());
}

/// Short reason saved in the error notebook (the first "why" line, else a type-specific line).
String mistakeReason(Exercise e, FeedbackInfo f, {required bool fa}) {
  if (f.why.isNotEmpty) return f.why.first;
  final n = exTypeName(e.type, fa: fa);
  return fa ? 'در تمرین «$n» اشتباه شد.' : '「$n」の練習《れんしゅう》でまちがえました。';
}
