// Diagnosis: not only WHERE the learner is weak but WHY, from the answer log (course_store.dart), with plain
// deterministic rules (works offline; the AI helper is only asked to explain in other words, on request).
// Causes:
//   forgotten    — the item was answered right before, and is now wrong after ≥ [forgetDays] days
//   listening    — right when read, wrong when only heard (knows the word, does not catch it by ear)
//   speed        — right without a clock, wrong under the exam clock / answers much slower than usual
//   grammar      — wrong across ≥ 3 different items of the same lesson pattern (the rule, not the words)
//   notLearned   — wrong ≥ 2 times and never right yet (the word itself is not learned)
//   pronunciation— spoken attempts fail while the same item is right in reading/listening
//   structure    — word-order / sentence-building wrong ≥ 2 times while the words themselves are known
// Each cause has a remedial plan (course_remedial.dart) that explains, practises from other angles with new items,
// re-tests with items it has not shown, and changes the explanation style and exercise types if the re-test fails.
import 'course_model.dart';
import 'course_store.dart';

enum Cause { forgotten, listening, speed, grammar, notLearned, pronunciation, structure }

class Finding {
  Finding(this.cause, this.targets, {this.pattern, required this.evidence});
  final Cause cause;

  /// Item ids concerned (words / sentences).
  final List<String> targets;

  /// The lesson whose grammar is concerned (grammar / structure).
  final String? pattern;

  /// Counts behind the finding, shown to the learner ("wrong 4 times when heard, right 3 times when read").
  final Map<String, int> evidence;

  String get key => '${cause.name}:${pattern ?? targets.take(3).join(',')}';
}

class SkillScore {
  SkillScore(this.right, this.total);
  final int right, total;
  double get ratio => total == 0 ? 0 : right / total;
}

class Diagnosis {
  Diagnosis({required this.findings, required this.skills, required this.improved, required this.mastered});
  final List<Finding> findings;
  final Map<Skill, SkillScore> skills;

  /// Items that were wrong before and are right in the last 3 answers.
  final List<String> improved;

  /// Items right ≥ 3 times in a row (counted as learned).
  final Set<String> mastered;

  List<Skill> get strong => [for (final e in skills.entries) if (e.value.total >= 5 && e.value.ratio >= 0.8) e.key];
  List<Skill> get weak => [for (final e in skills.entries) if (e.value.total >= 5 && e.value.ratio < 0.6) e.key];
}

const forgetDays = 3;

Diagnosis diagnose(List<Attempt> log, {CoursePack? pack, DateTime? now}) {
  // oldest first
  final all = [...log]..sort((a, b) => a.at.compareTo(b.at));
  final byItem = <String, List<Attempt>>{};
  for (final a in all) {
    byItem.putIfAbsent(a.item, () => []).add(a);
  }
  final findings = <Finding>[];
  final skills = {for (final s in Skill.values) s: SkillScore(0, 0)};
  for (final s in Skill.values) {
    final xs = all.where((a) => a.skill == s).toList();
    skills[s] = SkillScore(xs.where((a) => a.correct).length, xs.length);
  }

  final forgotten = <String>[], listening = <String>[], notLearned = <String>[], pron = <String>[];
  var lr = 0, lw = 0, nl = 0, pr = 0;
  final mastered = <String>{}, improved = <String>[];
  for (final e in byItem.entries) {
    final xs = e.value;
    final last = xs.last;
    // forgotten: right before, wrong now after a gap
    final rightBefore = xs.lastWhere((a) => a.correct && a != last, orElse: () => last);
    if (!last.correct && rightBefore != last && last.at.difference(rightBefore.at).inDays >= forgetDays) forgotten.add(e.key);
    // listening: read right, heard wrong (more heard-wrong than heard-right)
    final readOk = xs.where((a) => a.ctx == AnsCtx.read && a.correct).length;
    final heardBad = xs.where((a) => a.ctx == AnsCtx.heard && !a.correct).length;
    final heardOk = xs.where((a) => a.ctx == AnsCtx.heard && a.correct).length;
    if (readOk >= 1 && heardBad >= 2 && heardBad > heardOk) {
      listening.add(e.key);
      lr += readOk;
      lw += heardBad;
    }
    // not learned: wrong twice, never right
    final wrong = xs.where((a) => !a.correct).length;
    if (wrong >= 2 && xs.every((a) => !a.correct)) {
      notLearned.add(e.key);
      nl += wrong;
    }
    // pronunciation
    final spokenBad = xs.where((a) => a.ctx == AnsCtx.spoken && !a.correct).length;
    final otherOk = xs.where((a) => a.ctx != AnsCtx.spoken && a.correct).length;
    if (spokenBad >= 2 && otherOk >= 1) {
      pron.add(e.key);
      pr += spokenBad;
    }
    // mastered / improved
    if (xs.length >= 3 && xs.sublist(xs.length - 3).every((a) => a.correct)) {
      mastered.add(e.key);
      if (xs.sublist(0, xs.length - 3).any((a) => !a.correct)) improved.add(e.key);
    }
  }
  if (forgotten.isNotEmpty) findings.add(Finding(Cause.forgotten, forgotten, evidence: {'items': forgotten.length, 'days': forgetDays}));
  if (listening.isNotEmpty) findings.add(Finding(Cause.listening, listening, evidence: {'read_right': lr, 'heard_wrong': lw}));
  if (pron.isNotEmpty) findings.add(Finding(Cause.pronunciation, pron, evidence: {'spoken_wrong': pr}));

  // grammar: many different items wrong within one lesson pattern
  final byPattern = <String, Set<String>>{};
  final patWrong = <String, int>{};
  for (final a in all.where((a) => !a.correct && a.pattern != null && (a.skill == Skill.grammar || a.skill == Skill.writing || a.skill == Skill.reading))) {
    byPattern.putIfAbsent(a.pattern!, () => {}).add(a.item);
    patWrong[a.pattern!] = (patWrong[a.pattern!] ?? 0) + 1;
  }
  for (final e in byPattern.entries) {
    if (e.value.length >= 3) findings.add(Finding(Cause.grammar, e.value.toList(), pattern: e.key, evidence: {'items': e.value.length, 'wrong': patWrong[e.key] ?? 0}));
  }

  // structure: word order wrong while the words are known (the lesson's word questions mostly right)
  final orderBad = <String, int>{};
  for (final a in all.where((a) => (a.type == 'wordOrder' || a.type == 'buildSentence') && !a.correct && a.pattern != null)) {
    orderBad[a.pattern!] = (orderBad[a.pattern!] ?? 0) + 1;
  }
  for (final e in orderBad.entries.where((e) => e.value >= 2)) {
    final wordsOk = all.where((a) => a.lesson == e.key && a.skill == Skill.vocab);
    final ok = wordsOk.where((a) => a.correct).length;
    if (wordsOk.isNotEmpty && ok / wordsOk.length >= 0.7 && !findings.any((f) => f.cause == Cause.grammar && f.pattern == e.key)) {
      findings.add(Finding(Cause.structure, const [], pattern: e.key, evidence: {'order_wrong': e.value, 'words_right_pct': (100 * ok / wordsOk.length).round()}));
    }
  }

  // speed: timed answers much worse than untimed ones, or answers far slower than usual
  final timed = all.where((a) => a.ctx == AnsCtx.timed).toList();
  final untimed = all.where((a) => a.ctx != AnsCtx.timed && a.ctx != AnsCtx.spoken).toList();
  if (timed.length >= 5 && untimed.length >= 5) {
    final rt = timed.where((a) => a.correct).length / timed.length;
    final ru = untimed.where((a) => a.correct).length / untimed.length;
    if (ru - rt >= 0.3) {
      findings.add(Finding(Cause.speed, [for (final a in timed.where((a) => !a.correct)) a.item].toSet().toList(), evidence: {'timed_pct': (rt * 100).round(), 'untimed_pct': (ru * 100).round()}));
    }
  }
  if (notLearned.isNotEmpty) findings.add(Finding(Cause.notLearned, notLearned, evidence: {'items': notLearned.length, 'wrong': nl}));

  // most useful first: grammar & structure (one fix helps many items), then listening, forgetting, words, speed
  const order = [Cause.grammar, Cause.structure, Cause.listening, Cause.pronunciation, Cause.forgotten, Cause.notLearned, Cause.speed];
  findings.sort((a, b) => order.indexOf(a.cause).compareTo(order.indexOf(b.cause)));
  return Diagnosis(findings: findings, skills: skills, improved: improved, mastered: mastered);
}

/// Plain-words "why" for the learner, in the side's language ([ja] = Japanese side, else Persian).
String whyText(Finding f, {required bool ja, String? patternTitle}) {
  final p = patternTitle ?? '';
  final e = f.evidence;
  switch (f.cause) {
    case Cause.forgotten:
      return ja
          ? '前《まえ》は正解《せいかい》だった言葉《ことば》を、$forgetDays日《にち》以上《いじょう》たってまちがえています。忘《わす》れかけているので、間《ま》をあけてくり返《かえ》し思《おも》い出《だ》す練習《れんしゅう》をします。（${e['items']}語《ご》）'
          : 'این‌ها را قبلاً درست جواب داده بودید ولی بعد از ${faNum(forgetDays)} روز یا بیشتر اشتباه زدید؛ یعنی دارند فراموش می‌شوند. با مرور فاصله‌دار دوباره به یادشان می‌آوریم. (${faNum(e['items'])} مورد)';
    case Cause.listening:
      return ja
          ? '文字《もじ》で見《み》るとわかるのに、音《おと》だけだと聞《き》き取《と》れていません（読《よ》んで正解《せいかい》 ${e['read_right']}回《かい》、聞《き》いてまちがい ${e['heard_wrong']}回《かい》）。言葉《ことば》は知《し》っているので、耳《みみ》の練習《れんしゅう》をします。'
          : 'این واژه‌ها را وقتی می‌بینید می‌شناسید، ولی وقتی فقط می‌شنوید نمی‌گیرید (دیدن: ${faNum(e['read_right'])} بار درست، شنیدن: ${faNum(e['heard_wrong'])} بار غلط). واژه را بلدید؛ مشکل گوش است، پس تمرین شنیداری می‌کنیم.';
    case Cause.speed:
      return ja
          ? '時間《じかん》がないときだけ正解率《せいかいりつ》が下《さ》がります（時間《じかん》なし ${e['untimed_pct']}%、時間《じかん》あり ${e['timed_pct']}%）。知識《ちしき》ではなく、速《はや》く思《おも》い出《だ》す練習《れんしゅう》が必要《ひつよう》です。'
          : 'فقط وقتی زمان محدود است درصدتان پایین می‌آید (بدون زمان ${faNum(e['untimed_pct'])}٪، با زمان ${faNum(e['timed_pct'])}٪). مشکل دانستن نیست، سرعت به یاد آوردن است؛ تمرین سریع و کوتاه می‌کنیم.';
    case Cause.grammar:
      return ja
          ? '「$p」の文《ぶん》を、ちがう言葉《ことば》で${e['items']}回《かい》以上《いじょう》まちがえています。言葉《ことば》ではなく、文法《ぶんぽう》のきまりがまだはっきりしていないようです。'
          : 'در جمله‌های درس «$p» با واژه‌های مختلف ${faNum(e['items'])} بار یا بیشتر اشتباه کرده‌اید. پس مشکل از واژه نیست؛ قاعده‌ی دستوری هنوز جا نیفتاده است.';
    case Cause.notLearned:
      return ja
          ? 'まだ一度《いちど》も正解《せいかい》していない言葉《ことば》があります（${e['items']}語《ご》）。忘《わす》れたのではなく、まだ覚《おぼ》えていない言葉《ことば》です。絵《え》と音《おと》でもう一度《いちど》学《まな》びます。'
          : 'واژه‌هایی هست که هنوز حتی یک بار درست جواب نداده‌اید (${faNum(e['items'])} واژه). فراموشی نیست؛ هنوز یاد گرفته نشده‌اند. با تصویر و صدا دوباره یادشان می‌گیریم.';
    case Cause.pronunciation:
      return ja
          ? '意味《いみ》はわかっているのに、言《い》ったときに合《あ》っていません（${e['spoken_wrong']}回《かい》）。発音《はつおん》の練習《れんしゅう》をします。（スマホの音声認識《おんせいにんしき》で調《しら》べるので、アクセントまでは判定《はんてい》できません）'
          : 'معنی را می‌دانید ولی وقتی می‌گویید درست شنیده نمی‌شود (${faNum(e['spoken_wrong'])} بار). تمرین تلفظ می‌کنیم. (سنجش با تشخیص گفتار گوشی است؛ لهجه و آهنگ را دقیق نمی‌سنجد.)';
    case Cause.structure:
      return ja
          ? '「$p」で、言葉《ことば》はわかっている（${e['words_right_pct']}%正解《せいかい》）のに、ならべ方《かた》をまちがえています（${e['order_wrong']}回《かい》）。語順《ごじゅん》の練習《れんしゅう》をします。'
          : 'در درس «$p» واژه‌ها را بلدید (${faNum(e['words_right_pct'])}٪ درست) ولی ترتیب جمله را اشتباه می‌چینید (${faNum(e['order_wrong'])} بار). تمرین ترتیب واژه‌ها می‌کنیم.';
  }
}

String faNum(Object? n) => '${n ?? 0}'.replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]);

String causeTitle(Cause c, {required bool ja}) => switch (c) {
      Cause.forgotten => ja ? '忘《わす》れかけている' : 'در حال فراموشی',
      Cause.listening => ja ? '耳《みみ》で聞《き》き取《と》れない' : 'با گوش تشخیص نمی‌دهید',
      Cause.speed => ja ? '速《はや》さ' : 'سرعت پاسخ',
      Cause.grammar => ja ? '文法《ぶんぽう》のきまり' : 'قاعده‌ی دستوری',
      Cause.notLearned => ja ? 'まだ覚《おぼ》えていない言葉《ことば》' : 'واژه‌های هنوز یادنگرفته',
      Cause.pronunciation => ja ? '発音《はつおん》' : 'تلفظ',
      Cause.structure => ja ? '語順《ごじゅん》' : 'ترتیب جمله',
    };
