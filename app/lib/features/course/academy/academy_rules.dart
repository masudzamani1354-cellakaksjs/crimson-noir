// The Academy's plain rules, pure Dart (unit-tested):
//   • exercise type names in both side languages (the catalogue of every exercise type);
//   • the 12 weakness dimensions, which exercise types feed each, their score from the answer log, and the likely
//     cause behind a weak dimension (from the same log: never learned / forgotten / knows it but not by ear /
//     knows it but cannot say it / slow / the rule, not the words);
//   • points (XP): only for real learning, each reason pays once, never taken away.
import '../course_exercises.dart';
import '../course_store.dart';

/// Plain everyday names of each exercise type ([fa] = Persian side UI).
String exTypeName(ExType t, {required bool fa}) => switch (t) {
      ExType.pickMeaning => fa ? 'معنی واژه' : '言葉《ことば》の意味《いみ》',
      ExType.pickWord => fa ? 'واژه از روی معنی' : '意味《いみ》から言葉《ことば》',
      ExType.picture => fa ? 'تصویر و واژه' : '絵《え》と言葉《ことば》',
      ExType.listenWord => fa ? 'بشنو و واژه را پیدا کن' : '聞《き》いて言葉《ことば》をえらぶ',
      ExType.listenMeaning => fa ? 'بشنو و معنی را پیدا کن' : '聞《き》いて意味《いみ》をえらぶ',
      ExType.translateFrom => fa ? 'ترجمه به فارسی' : '日本語《にほんご》に訳《やく》す',
      ExType.translateTo => fa ? 'ترجمه به ژاپنی' : 'ペルシア語《ご》に訳《やく》す',
      ExType.fillBlank => fa ? 'جای خالی' : '穴《あな》うめ',
      ExType.wordOrder => fa ? 'مرتب کردن جمله' : '文《ぶん》のならべかえ',
      ExType.buildSentence => fa ? 'ساختن جمله (یک تکه اضافه)' : '文《ぶん》づくり（1つよけい）',
      ExType.spotError => fa ? 'کدام جمله درست است' : '正《ただ》しい文《ぶん》はどっち',
      ExType.typeReading => fa ? 'نوشتن خوانش' : '読《よ》みを書《か》く',
      ExType.speak => fa ? 'بشنو و بگو' : '聞《き》いて言《い》う',
      ExType.dialogueReply => fa ? 'جواب مناسب در گفت‌وگو' : '会話《かいわ》の返事《へんじ》',
      ExType.match => fa ? 'وصل کردن واژه و معنی' : '言葉《ことば》と意味《いみ》の組《く》み合《あ》わせ',
      ExType.register => fa ? 'شدت عبارت' : '言葉《ことば》の強《つよ》さ',
      ExType.dictation => fa ? 'دیکته (بشنو و بنویس)' : '書《か》き取《と》り（聞《き》いて書《か》く）',
      ExType.shadowing => fa ? 'سایه‌خوانی با کارائوکه' : 'シャドーイング（カラオケつき）',
      ExType.pronLab => fa ? 'تلفظ در آزمایشگاه' : '発音《はつおん》ラボ',
      ExType.typeTranslation => fa ? 'نوشتن ترجمه' : '訳《やく》を書《か》く',
      ExType.formalCasual => fa ? 'رسمی یا محاوره' : 'ていねい？くだけた？',
      ExType.idiom => fa ? 'کنایه و ضرب‌المثل' : '慣用句《かんようく》・ことわざ',
      ExType.listenOrder => fa ? 'بشنو و مرتب کن' : '聞《き》いてならべる',
      ExType.meaningCheck => fa ? 'این معنی درست است؟' : 'この意味《いみ》で合《あ》ってる？',
      ExType.spellWord => fa ? 'هجی کردن واژه' : 'つづりをならべる',
      ExType.dialogueOrder => fa ? 'مرتب کردن گفت‌وگو' : '会話《かいわ》のならべかえ',
      ExType.findError => fa ? 'پیدا کردن غلط' : 'まちがいさがし',
    };

/// The 12 weakness dimensions of the spec.
enum Dim { grammar, vocab, listening, speaking, pronunciation, reading, writing, building, conversation, idioms, speed, colloquial }

String dimName(Dim d, {required bool fa}) => switch (d) {
      Dim.grammar => fa ? 'دستور زبان' : '文法《ぶんぽう》',
      Dim.vocab => fa ? 'واژه' : '言葉《ことば》',
      Dim.listening => fa ? 'شنیدن' : '聞《き》く',
      Dim.speaking => fa ? 'گفتن' : '話《はな》す',
      Dim.pronunciation => fa ? 'تلفظ' : '発音《はつおん》',
      Dim.reading => fa ? 'خواندن' : '読《よ》む',
      Dim.writing => fa ? 'نوشتن' : '書《か》く',
      Dim.building => fa ? 'جمله‌سازی' : '文《ぶん》を作《つく》る',
      Dim.conversation => fa ? 'گفت‌وگو' : '会話《かいわ》',
      Dim.idioms => fa ? 'اصطلاح و ضرب‌المثل' : '慣用句《かんようく》・ことわざ',
      Dim.speed => fa ? 'سرعت جواب' : '答《こた》える速《はや》さ',
      Dim.colloquial => fa ? 'زبان محاوره' : '話《はな》し言葉《ことば》',
    };

/// Which exercise types feed which dimension (a type may feed two).
const Map<Dim, Set<String>> kDimTypes = {
  Dim.grammar: {'fillBlank', 'spotError', 'findError', 'buildSentence'},
  Dim.vocab: {'pickMeaning', 'pickWord', 'picture', 'match', 'spellWord'},
  Dim.listening: {'listenWord', 'listenMeaning', 'dictation', 'listenOrder'},
  Dim.speaking: {'speak', 'shadowing', 'realTask'},
  Dim.pronunciation: {'pronLab', 'shadowing', 'speak'},
  Dim.reading: {'translateFrom', 'meaningCheck'},
  Dim.writing: {'typeReading', 'typeTranslation', 'dictation', 'spellWord'},
  Dim.building: {'wordOrder', 'buildSentence', 'translateTo', 'typeTranslation'},
  Dim.conversation: {'dialogueReply', 'dialogueOrder', 'realTask'},
  Dim.idioms: {'idiom', 'register'},
  Dim.speed: <String>{}, // from response times and the exam clock
  Dim.colloquial: {'formalCasual', 'register'},
};

/// Exercise types to practise a dimension (remedial mini-course), easy → hard.
const Map<Dim, List<ExType>> kDimPractice = {
  Dim.grammar: [ExType.spotError, ExType.fillBlank, ExType.findError, ExType.buildSentence],
  Dim.vocab: [ExType.picture, ExType.pickMeaning, ExType.match, ExType.pickWord, ExType.spellWord],
  Dim.listening: [ExType.listenWord, ExType.listenMeaning, ExType.listenOrder, ExType.dictation],
  Dim.speaking: [ExType.shadowing, ExType.speak, ExType.speak],
  Dim.pronunciation: [ExType.listenWord, ExType.shadowing, ExType.pronLab],
  Dim.reading: [ExType.meaningCheck, ExType.translateFrom, ExType.translateFrom],
  Dim.writing: [ExType.spellWord, ExType.typeReading, ExType.dictation, ExType.typeTranslation],
  Dim.building: [ExType.wordOrder, ExType.translateTo, ExType.buildSentence, ExType.typeTranslation],
  Dim.conversation: [ExType.dialogueOrder, ExType.dialogueReply, ExType.listenMeaning],
  Dim.idioms: [ExType.idiom, ExType.idiom, ExType.idiom],
  Dim.speed: [ExType.pickMeaning, ExType.listenWord, ExType.pickWord, ExType.meaningCheck],
  Dim.colloquial: [ExType.formalCasual, ExType.formalCasual, ExType.dialogueReply],
};

enum DimCause { notLearned, forgotten, earOnly, mouthOnly, slow, rule, unclear }

class DimScore {
  DimScore(this.dim, this.right, this.total, {this.cause, this.items = const [], this.msAvg = 0});
  final Dim dim;
  final int right, total;
  final DimCause? cause;

  /// Items behind the weakness (wrong ones first).
  final List<String> items;
  final int msAvg;
  double get ratio => total == 0 ? 0 : right / total;

  /// Enough answers to judge (≥ 4) and under 60 % right — or, for speed, slow / much worse under the clock.
  bool get weak => cause != null;
  bool get measured => total >= 4;
}

/// Scores of the 12 dimensions from the answer log (last [window] answers per dimension), with the likely cause of
/// each weak one.
List<DimScore> dimensionScores(List<Attempt> log, {int window = 40, DateTime? now}) {
  final all = [...log]..sort((a, b) => b.at.compareTo(a.at)); // newest first
  final byItem = <String, List<Attempt>>{};
  for (final a in all) {
    byItem.putIfAbsent(a.item, () => []).add(a);
  }
  final out = <DimScore>[];
  for (final d in Dim.values) {
    if (d == Dim.speed) {
      out.add(_speed(all));
      continue;
    }
    final xs = all.where((a) => kDimTypes[d]!.contains(a.type)).take(window).toList();
    final right = xs.where((a) => a.correct).length;
    final wrongItems = <String>{for (final a in xs) if (!a.correct) a.item}.toList();
    DimCause? cause;
    if (xs.length >= 4 && right / xs.length < 0.6) cause = _causeFor(d, xs, byItem, now ?? DateTime.now());
    out.add(DimScore(d, right, xs.length, cause: cause, items: wrongItems));
  }
  return out;
}

DimCause _causeFor(Dim d, List<Attempt> xs, Map<String, List<Attempt>> byItem, DateTime now) {
  final wrong = xs.where((a) => !a.correct).toList();
  var never = 0, forgot = 0, ear = 0, mouth = 0;
  final patterns = <String, Set<String>>{};
  for (final a in wrong) {
    final hist = byItem[a.item] ?? const <Attempt>[];
    final rights = hist.where((h) => h.correct).toList();
    if (rights.isEmpty) {
      never++;
    } else {
      final readOk = rights.any((h) => h.ctx == AnsCtx.read || h.ctx == AnsCtx.written);
      if (a.ctx == AnsCtx.heard && readOk) {
        ear++;
      } else if (a.ctx == AnsCtx.spoken && readOk) {
        mouth++;
      } else if (rights.any((h) => h.at.isBefore(a.at) && a.at.difference(h.at).inDays >= 3)) {
        forgot++;
      }
    }
    if (a.pattern != null) patterns.putIfAbsent(a.pattern!, () => {}).add(a.item);
  }
  if ((d == Dim.grammar || d == Dim.building) && patterns.values.any((s) => s.length >= 3)) return DimCause.rule;
  final best = [(ear, DimCause.earOnly), (mouth, DimCause.mouthOnly), (forgot, DimCause.forgotten), (never, DimCause.notLearned)]..sort((a, b) => b.$1.compareTo(a.$1));
  return best.first.$1 == 0 ? DimCause.unclear : best.first.$2;
}

DimScore _speed(List<Attempt> all) {
  final timed = all.where((a) => a.ctx == AnsCtx.timed).take(40).toList();
  final untimed = all.where((a) => a.ctx != AnsCtx.timed && a.ctx != AnsCtx.spoken && a.ms > 0).take(80).toList();
  final total = timed.length + untimed.length;
  final right = timed.where((a) => a.correct).length + untimed.where((a) => a.correct).length;
  final ms = untimed.isEmpty ? 0 : (untimed.map((a) => a.ms).reduce((a, b) => a + b) / untimed.length).round();
  DimCause? cause;
  if (timed.length >= 5 && untimed.length >= 5) {
    final rt = timed.where((a) => a.correct).length / timed.length;
    final ru = untimed.where((a) => a.correct).length / untimed.length;
    if (ru - rt >= 0.3) cause = DimCause.slow;
  }
  // much slower than an easy pace on recognition questions (≥ 12 s on average over ≥ 10 answers)
  if (cause == null && untimed.length >= 10 && ms >= 12000) cause = DimCause.slow;
  return DimScore(Dim.speed, right, total, cause: cause, items: <String>{for (final a in timed) if (!a.correct) a.item}.toList(), msAvg: ms);
}

String causeText(DimCause c, Dim d, {required bool fa}) => switch (c) {
      DimCause.notLearned => fa ? 'این موردها هنوز حتی یک بار درست نشده‌اند؛ یعنی یاد گرفته نشده‌اند، نه فراموش.' : 'まだ一度《いちど》も正解《せいかい》していないものです。忘《わす》れたのではなく、まだ覚《おぼ》えていません。',
      DimCause.forgotten => fa ? 'قبلاً درست جواب داده بودید و بعد از چند روز اشتباه شد؛ دارند فراموش می‌شوند.' : '前《まえ》は正解《せいかい》でしたが、数日後《すうじつご》にまちがえています。忘《わす》れかけています。',
      DimCause.earOnly => fa ? 'نوشته‌اش را می‌شناسید ولی با گوش نمی‌گیرید؛ مشکل گوش است، نه واژه.' : '文字《もじ》ならわかるのに、耳《みみ》では聞《き》き取《と》れていません。言葉《ことば》ではなく耳《みみ》の問題《もんだい》です。',
      DimCause.mouthOnly => fa ? 'معنی را می‌دانید ولی وقتی می‌گویید درست شنیده نمی‌شود؛ «تو آزمون بلدم» هست، «تو حرف زدن» هنوز نه.' : '意味《いみ》はわかるのに、言《い》うと通《つう》じていません。「テストでわかる」けれど「話《はな》すとき」はまだです。',
      DimCause.slow => fa ? 'جواب را می‌دانید ولی دیر به یاد می‌آید (یا زیر زمان افت می‌کنید).' : '答《こた》えは知《し》っていますが、思《おも》い出《だ》すのに時間《じかん》がかかります。',
      DimCause.rule => fa ? 'با واژه‌های مختلفِ یک درس اشتباه تکرار شده؛ مشکل از قاعده است، نه واژه.' : '同《おな》じレッスンのちがう言葉《ことば》でまちがえています。言葉《ことば》ではなく、きまりの問題《もんだい》です。',
      DimCause.unclear => fa ? 'درصد درست کم است؛ با تمرین کوتاه از زاویه‌ی دیگر شروع می‌کنیم.' : '正解率《せいかいりつ》が低《ひく》めです。ちがう角度《かくど》から短《みじか》く練習《れんしゅう》します。',
    };

// ── points (XP): only for real learning; each reason pays once (AcademyStore.addXp), never taken away
abstract final class Xp {
  /// First right answer for an item + type on a day (recognition 1, producing / saying 2).
  static int answer(ExType t) => const {ExType.speak, ExType.shadowing, ExType.pronLab, ExType.typeTranslation, ExType.dictation, ExType.typeReading, ExType.spellWord}.contains(t) ? 2 : 1;
  static const lessonPassed = 20;
  static const realTask = 10;
  static const mistakeFixed = 3;
  static const reviewDue = 2;
  static const quest = 10;
  static const gameWin = 5;
  static const remedialPassed = 10;
}

/// Monday-free "week": the last 7 days (today included) vs the 7 days before — compete only with yourself.
(DateTime, DateTime, DateTime, DateTime) weekWindows(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final thisFrom = today.subtract(const Duration(days: 6));
  final lastTo = thisFrom.subtract(const Duration(days: 1));
  final lastFrom = lastTo.subtract(const Duration(days: 6));
  return (thisFrom, today, lastFrom, lastTo);
}

/// Optional badges (shown only when the learner keeps badges on). Each one is earned by real work.
class AcademyBadge {
  const AcademyBadge(this.id, this.fa, this.ja, this.earned);
  final String id, fa, ja;
  final bool earned;
}

List<AcademyBadge> badgesFor({required int lessonsPassed, required int realTasks, required int mistakesFixed, required int quests, required int xp, required int goalDays}) => [
      AcademyBadge('first_lesson', 'اولین درس', 'はじめてのレッスン', lessonsPassed >= 1),
      AcademyBadge('ten_lessons', 'ده درس', 'レッスン10', lessonsPassed >= 10),
      AcademyBadge('real_task', 'اولین کار واقعی', 'はじめての本番《ほんばん》', realTasks >= 1),
      AcademyBadge('fixer', 'ده اشتباه درست شد', 'まちがい10こ解決《かいけつ》', mistakesFixed >= 10),
      AcademyBadge('quest7', 'هفت مأموریت روزانه', 'デイリー7回《かい》', quests >= 7),
      AcademyBadge('xp500', '۵۰۰ امتیاز یادگیری', '学習《がくしゅう》ポイント500', xp >= 500),
      AcademyBadge('goal7', 'هفت روز با هدف روزانه', '目標《もくひょう》達成《たっせい》7日《にち》', goalDays >= 7),
    ];
